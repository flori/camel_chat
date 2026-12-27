describe CamelChat::Chat, protect_env: true do
  let :collection do
    :default
  end

  let :argv do
    chat_default_config
  end

  before do
    ENV['CAMEL_CHAT_MODEL'] = 'qwen3.5-4b-q4'
    const_conf_as(
      'CC::PAGER' => nil
    )
  end

  let :chat do
    CamelChat::Chat.new(argv:).expose
  end

  describe 'instantiation' do
    connect_to_engine(instantiate: false)

    it 'can be instantiated' do
      expect(chat).to be_a described_class
    end
  end

  describe CamelChat::DocumentCache do
    connect_to_engine(instantiate: false)

    context 'falls back to MemoryCache' do
      it 'falls back to MemoryCache' do
        expect_any_instance_of(CamelChat::Chat).to\
          receive(:document_cache_class).and_raise(NameError)
        expect(chat.documents.cache).to be_a Documentrix::Documents::MemoryCache
      end
    end
  end

  describe CamelChat::Information do
    connect_to_engine(instantiate: false)

    it 'has progname' do
      expect(chat.progname).to eq 'camel_chat'
    end

    it 'has user_agent' do
      expect(chat.user_agent).to match %r(\Acamel_chat/\d+\.\d+\.\d+\z)
    end

    it 'can display collection_stats' do
      chat
      expect(STDOUT).to receive(:puts).with(
        /Current Collection\n  Name: \e\[1mdefault\e\[0m\n  Status: ✅\n  Patterns: \e\[3m∅\e\[0m\n  #Embeddings: 0\n  #Tags: 0\n  Tags:/
      )
      expect(chat.collection_stats).to be_nil
    end

    it 'can display info' do
      chat
      expect(STDOUT).to receive(:puts).
        with(
          /
            Running\ camel_chat\ version|
            Connected\ to\ engine\ server|
            Current\ conversation\ model|
            Current\ embedding\ model|
            Options|
            Capabilities|
            Embedding|
            Text\ splitter|
            Documents\ database\ cache|
            output\ content|
            Streaming|
            Location|
            Document\ policy|
            Think\ mode|
            Thinking\ out\ loud|
            Voice\ output|
            Currently\ selected\ search\ engine|
            Conversation\ length|
            Tools\ support\ enabled|
            Runtime\ Information|
            languages:|
          /x
        ).at_least(1)
      expect(chat.info).to be_nil
    end

    it 'can display usage' do
      chat
      expect(chat).to receive(:feedback).with(a_string_including('Usage: camel_chat'))
      expect(chat.usage).to eq 0
    end

    it 'can display version' do
      chat
      expect(chat).to receive(:feedback).with(a_string_including('camel_chat'))
      expect(chat.version).to eq 0
    end
  end

  describe '#initial_collection' do
    connect_to_engine(instantiate: false)

    let(:session) { double('Session') }
    let(:config) { double('Config') }

    before do
      expect(chat).to receive(:session).and_return(session)
    end

    it 'returns :default for invalid collection names' do
      expect(session).to receive(:current_collection).and_return(nil)
      expect(chat.initial_collection).to eq(:default)
    end
  end

  describe '#interact_with_user context-size handling' do
    connect_to_engine(instantiate: false)

    before do
      allow(chat).to receive(:tool_call_processor).
        and_return(double('tool_call_processor', drain: false))
      allow(chat).to receive(:parse_content?).and_return(false)
      allow(chat).to receive(:prepare_model)
      allow(chat).to receive(:session_close)
      allow(chat).to receive(:feedback)
      allow(chat).to receive(:store_messages_in_session)
      allow(chat).to receive(:runtime_information_inject)
      allow(chat).to receive(:trigger_inject)
      allow(chat).to receive(:model_options).and_return({})
      allow(Reline).to receive(:readline).and_return('hi', '/quit')
    end

    it 'nudges toward /conversation compact and keeps the loop alive' do
      allow(chat).to receive(:log)
      expect(chat).to receive(:log).with(
        :warn,
        a_string_including('/conversation compact'),
        anything
      )
      expect(chat).to receive(:call_camel_chat).
        and_raise(
          Camel::Errors::ContextSizeExceededError,
          '400 "exceed_context_size_error"'
        )

      chat.interact_with_user
    end
  end
end
