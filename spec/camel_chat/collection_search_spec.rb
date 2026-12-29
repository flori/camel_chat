describe CamelChat::CollectionSearch do
  let :argv do
    chat_default_config
  end

  let :chat do
    CamelChat::Chat.new(argv:).expose
  end

  connect_to_engine

  # A minimal Documentrix::Utils::TagResult stand-in. `tags_set` answers
  # `to_s(link: false)` and, where needed, `map`.
  def record(text:, similarity: 0.5, tags: '#t')
    double('Record', text:, similarity:, tags_set: double('TagsSet', to_s: tags))
  end

  describe '#guard_query_length' do
    let(:ctx) { 50 }

    before do
      allow(chat).to receive(:log)
    end

    it 'returns the query unchanged when the context window is unknown' do
      allow(chat).to receive(:embedding_context_length).and_return(nil)
      expect(CamelChat::TokenEstimator).not_to receive(:estimate)
      expect(chat.guard_query_length('hello')).to eq 'hello'
    end

    it 'returns the query unchanged when tokens fit the 90% budget' do
      allow(chat).to receive(:embedding_context_length).and_return(ctx)
      allow(CamelChat::TokenEstimator).to receive(:estimate)
        .and_return(double('Estimate', tokens: 45))
      expect(chat.guard_query_length('hello there')).to eq 'hello there'
      expect(chat).not_to have_received(:log)
    end

    it 'truncates proportionally to 90% of the window and warns' do
      allow(chat).to receive(:embedding_context_length).and_return(ctx)
      allow(CamelChat::TokenEstimator).to receive(:estimate)
        .and_return(double('Estimate', tokens: 100))
      query = 'x' * 100
      expect(chat.guard_query_length(query)).to eq 'x' * 45
      expect(chat).to have_received(:log).with(
        :warn, 'Query exceeds embedding context, truncating',
        data: hash_including(query_tokens: 100, budget: 45, max_chars: 45)
      )
    end
  end

  describe '#embedding_context_length' do
    let(:db_model) { CamelChat::Database::Models::Model }

    def embedding_config(ctx)
      double('Config', embedding: double(
        'Emb', model: double('Model', id: 'emb-model', context_length: ctx)
      ))
    end

    it 'prefers the context_length seeded into the models table' do
      allow(chat).to receive(:config).and_return(embedding_config(8192))
      allow(db_model).to receive(:where).with(engine_id: 'emb-model')
        .and_return(double('Rel', first: double('Rec', context_length: 32_768)))
      expect(chat.embedding_context_length).to eq 32_768
    end

    it 'falls back to config when no model record exists' do
      allow(chat).to receive(:config).and_return(embedding_config(8192))
      allow(db_model).to receive(:where).with(engine_id: 'emb-model')
        .and_return(double('Rel', first: nil))
      expect(chat.embedding_context_length).to eq 8192
    end

    it 'falls back to config when the record context_length is nil' do
      allow(chat).to receive(:config).and_return(embedding_config(8192))
      allow(db_model).to receive(:where).with(engine_id: 'emb-model')
        .and_return(double('Rel', first: double('Rec', context_length: nil)))
      expect(chat.embedding_context_length).to eq 8192
    end
  end

  describe '#find_document_records (context-overflow retry)' do
    let(:docs) { double('Documents') }
    let(:records) { [record(text: 'hit')] }

    before do
      allow(chat).to receive(:log)
      allow(chat).to receive(:redact_password).and_return('http://emb')
      allow(chat).to receive(:collection).and_return('memory-miyu')
      allow(chat).to receive(:guard_query_length).and_return('q')
      allow(chat).to receive(:context_margin).and_return(0.9)
      allow(chat).to receive(:embedding_engine)
        .and_return(double('Eng', base_url: 'http://emb'))
      allow(chat).to receive(:config).and_return(
        double('Config', embedding: double(
          'Emb', model: double('Model', to_h: {}, prompt?: nil)
        ))
      )
      chat.instance_variable_set(:@documents, docs)
    end

    it 'retries once with a smaller query after ContextSizeExceededError' do
      query = 'x' * 100
      allow(chat).to receive(:guard_query_length).and_return(query)
      err = Camel::Errors::ContextSizeExceededError.new(
        '400 exceed_context_size_error',
        n_ctx: 4096, n_prompt_tokens: 5000
      )
      queries = []
      expect(docs).to receive(:find_where).exactly(2).times do |q, *|
        queries << q
        raise err if queries.length == 1
        records
      end
      expect(chat.find_document_records(query)).to eq records
      expect(queries[0]).to eq query
      # 100 chars * (4096*0.9) / 5000 = 73
      expect(queries[1].length).to eq 73
    end

    it 'propagates when the retry also exceeds the context' do
      err = Camel::Errors::ContextSizeExceededError.new(
        '400 exceed_context_size_error', n_ctx: 4096
      )
      expect(docs).to receive(:find_where).and_raise(err).twice
      expect { chat.find_document_records('q') }
        .to raise_error(Camel::Errors::ContextSizeExceededError)
    end

    it 'propagates when n_ctx is absent from the error' do
      err = Camel::Errors::ContextSizeExceededError.new('400 no window size')
      expect(docs).to receive(:find_where).and_raise(err).once
      expect { chat.find_document_records('q') }
        .to raise_error(Camel::Errors::ContextSizeExceededError)
    end
  end

  describe '#trigger_inject' do
    before do
      allow(chat).to receive(:log)
    end

    it 'returns nil and does not inject when no trigger is configured' do
      expect(chat).to receive(:session)
        .and_return(double('Session', trigger: nil))
      expect(chat.messages).not_to receive(:<<)
      expect(chat.trigger_inject('hello', group_uuid: 'g')).to be_nil
    end

    it 'returns nil and does not inject when the trigger is disabled' do
      trigger = { 'memory-miyu' => { 'enabled' => false, 'prompt_name' => 'memory_rerank' } }
      expect(chat).to receive(:session)
        .and_return(double('Session', trigger:))
      expect(chat).not_to receive(:database_collection?)
      expect(chat.messages).not_to receive(:<<)
      expect(chat.trigger_inject('hello', group_uuid: 'g')).to be_nil
    end

    it 'returns nil and does not inject for an unknown collection' do
      trigger = { 'ghost' => { 'enabled' => true, 'prompt_name' => 'memory_rerank' } }
      expect(chat).to receive(:session)
        .and_return(double('Session', trigger:))
      expect(chat).to receive(:database_collection?).with('ghost').and_return(nil)
      expect(chat.messages).not_to receive(:<<)
      expect(chat.trigger_inject('hello', group_uuid: 'g')).to be_nil
    end

    it 'returns nil and does not inject when the rerank prompt is missing' do
      trigger = { 'memory-miyu' => { 'enabled' => true, 'prompt_name' => 'missing_rerank' } }
      expect(chat).to receive(:session)
        .and_return(double('Session', trigger:))
      expect(chat).to receive(:database_collection?).with('memory-miyu')
        .and_return(double('Collection', description: 'desc'))
      expect(chat).to receive(:prompt).with('missing_rerank', context: 'rerank')
        .and_return(nil)
      expect(chat.messages).not_to receive(:<<)
      expect(chat.trigger_inject('hello', group_uuid: 'g')).to be_nil
    end

    it 'returns nil and does not inject when the search finds no records' do
      trigger = { 'memory-miyu' => { 'enabled' => true, 'prompt_name' => 'memory_rerank' } }
      expect(chat).to receive(:session)
        .and_return(double('Session', trigger:))
      expect(chat).to receive(:database_collection?).with('memory-miyu')
        .and_return(double('Collection', description: 'desc'))
      expect(chat).to receive(:prompt).with('memory_rerank', context: 'rerank')
        .and_return('template')
      expect(chat).to receive(:switch_collection).with('memory-miyu').and_yield
      expect(chat).to receive(:find_document_records)
        .with('hello', text_count: nil).and_return([])
      expect(chat.messages).not_to receive(:<<)
      expect(chat.trigger_inject('hello', group_uuid: 'g')).to be_nil
    end

    it 'returns nil and does not inject when rerank filters out every record' do
      trigger = { 'memory-miyu' => { 'enabled' => true, 'prompt_name' => 'memory_rerank' } }
      candidates = [record(text: 'a'), record(text: 'b')]
      expect(chat).to receive(:session)
        .and_return(double('Session', trigger:))
      expect(chat).to receive(:database_collection?).with('memory-miyu')
        .and_return(double('Collection', description: 'desc'))
      expect(chat).to receive(:prompt).with('memory_rerank', context: 'rerank')
        .and_return('template')
      expect(chat).to receive(:switch_collection).with('memory-miyu').and_yield
      expect(chat).to receive(:find_document_records)
        .with('hello', text_count: nil).and_return(candidates)
      expect(chat).to receive(:rerank_records)
        .with('hello', candidates, prompt_name: 'memory_rerank').and_return([])
      expect(chat.messages).not_to receive(:<<)
      expect(chat.trigger_inject('hello', group_uuid: 'g')).to be_nil
    end

    it 'injects a trigger_inject tool message when records survive rerank' do
      trigger = {
        'memory-miyu' => {
          'enabled' => true, 'prompt_name' => 'memory_rerank', 'text_count' => 5,
        },
      }
      survivors = [record(text: 'snippet body', similarity: 0.31, tags: '#2026-10-01')]
      expect(chat).to receive(:session)
        .and_return(double('Session', trigger:))
      expect(chat).to receive(:database_collection?).with('memory-miyu')
        .and_return(double('Collection', description: 'Memory for miyu'))
      expect(chat).to receive(:prompt).with('memory_rerank', context: 'rerank')
        .and_return('template')
      expect(chat).to receive(:prompt).with('snippets_trigger', context: 'internal')
        .and_return('injected because trigger fired')
      expect(chat).to receive(:switch_collection).with('memory-miyu').and_yield
      expect(chat).to receive(:find_document_records)
        .with('hello', text_count: 5).and_return([record(text: 'x')])
      expect(chat).to receive(:rerank_records).and_return(survivors)

      before_count = chat.messages.messages.size
      result = chat.trigger_inject('hello', group_uuid: 'abc')

      expect(result).to be chat
      msgs = chat.messages.messages
      expect(msgs.size).to eq before_count + 1

      last = msgs.last
      expect(last.role).to eq 'tool'
      expect(last.tool_name).to eq 'trigger_inject'
      expect(last.group_uuid).to eq 'abc'

      json = json_object(last.content)
      expect(json.prompt).to eq 'injected because trigger fired'
      expect(json.collection.name).to eq 'memory-miyu'
      expect(json.collection.description).to eq 'Memory for miyu'
      expect(json.snippets.size).to eq 1
      expect(json.snippets.first.text).to eq 'snippet body'
      expect(json.snippets.first.similarity).to eq 0.31
    end
  end
end
