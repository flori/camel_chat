describe CamelChat::ModelHandling do
  let :chat do
    CamelChat::Chat.new(argv: chat_default_config).expose
  end

  connect_to_engine

  it 'can check if model_present? false' do
    expect(chat.engine).not_to receive(:show)
    expect(chat.model_present?('nixda', engine: chat.engine)).to eq nil
  end

  it 'can check if model_present? true' do
    stub_request(:get, %r(/props\z)).
      to_return(status: 200, body: asset_json('api_props.json'))
    model_metadata = chat.model_present?('qwen4-35b-iq3', engine: chat.engine)
    expect(model_metadata.id).to eq 'qwen4-35b-iq3'
    expect(model_metadata.name).to eq 'Qwen4-35B-A3B'
    expect(model_metadata.can?('tools')).to be true
  end

  it 'can ensure_model_present' do
    metadata = CamelChat::ModelHandling::ModelMetadata.new(
      id: 'qwen3.5-4b-q4', name: 'qwen3.5-4b-q4',
      capabilities: %w[ completion ], thinking: nil,
      chat_template_caps: nil, modalities: []
    )
    expect(chat).to receive(:model_present?).
      with('qwen3.5-4b-q4', engine: chat.engine).and_return metadata
    expect(chat.ensure_model_present('qwen3.5-4b-q4', engine: chat.engine)).
      to eq metadata
  end

  it 'raises UnknownModelError when model is missing' do
    expect(chat).to receive(:model_present?).
      with('nixda', engine: chat.engine).and_return nil
    expect {
      chat.ensure_model_present('nixda', engine: chat.engine)
    }.to raise_error CamelChat::UnknownModelError
  end

  describe '#use_model think-mode clamping' do
    before do
      expect(chat).to receive(:choose_model).and_return 'target'
      expect(chat).to receive(:reconfigure_model_options)
    end

    it 'disables think mode when switching to a non-thinking model' do
      chat.session.update(think_mode: 'high')
      metadata = CamelChat::ModelHandling::ModelMetadata.new(
        id: 'target', name: 'target',
        capabilities: %w[ completion ], thinking: nil,
        chat_template_caps: nil, modalities: []
      )
      expect(chat).to receive(:model_present?).with('target', engine: chat.engine).and_return metadata
      chat.use_model('target')
      expect(chat.session.think_mode).to eq 'disabled'
    end

    it 'clamps to the model default when the current level is unavailable' do
      chat.session.update(think_mode: 'max')
      metadata = CamelChat::ModelHandling::ModelMetadata.new(
        id: 'target', name: 'target',
        capabilities: %w[ thinking ], thinking: %w[ low high ],
        chat_template_caps: nil, modalities: []
      )
      expect(chat).to receive(:model_present?).with('target', engine: chat.engine).and_return metadata
      chat.use_model('target')
      expect(chat.session.think_mode).to eq 'low'
    end

    it 'keeps the current level when it is still available' do
      chat.session.update(think_mode: 'high')
      metadata = CamelChat::ModelHandling::ModelMetadata.new(
        id: 'target', name: 'target',
        capabilities: %w[ thinking ], thinking: %w[ low high max ],
        chat_template_caps: nil, modalities: []
      )
      expect(chat).to receive(:model_present?).with('target', engine: chat.engine).and_return metadata
      chat.use_model('target')
      expect(chat.session.think_mode).to eq 'high'
    end
  end

  describe '#export_model_options' do
    before do
      chat.store_model_options('qwen3.5-4b-q4', { num_predict: 100 }, profile: 'default')
      chat.store_model_options('qwen3.5-4b-q4', { num_predict: 200 }, profile: 'coding')
      chat.store_model_options('mistral', { temperature: 0.7 }, profile: 'default')
    end

    it 'exports all models to file and returns the filename' do
      filename = asset_tmp_path('tmp/export_test.json')
      expect(chat).to receive(:determine_valid_output_filename).and_return filename
      expect(chat.export_model_options).to eq filename
      data   = JSON.parse(filename.read)
      expect(data).to be_an(Array)
      models = data.index_by { |m| m['model_name'] }
      expect(models).to have_key('qwen3.5-4b-q4')
      expect(models).to have_key('mistral')
      expect(models['qwen3.5-4b-q4']['profiles'].size).to eq 2
      expect(models['mistral']['profiles'].size).to eq 1
      llama_profiles = models['qwen3.5-4b-q4']['profiles'].index_by { |p| p['profile'] }
      expect(llama_profiles['default']['options']).to eq({ 'num_predict' => 100 })
      expect(llama_profiles['coding']['options']).to eq({ 'num_predict' => 200 })
    ensure
      filename&.delete if filename&.exist?
    end

    it 'returns nil when filename selection is cancelled' do
      expect(chat).to receive(:determine_valid_output_filename).and_return nil
      expect(chat.export_model_options).to be nil
    end
  end

  describe '#import_model_options' do
    let(:filename) { asset_tmp_path('tmp/import_test.json') }

    after do
      filename&.delete if filename&.exist?
    end

    before do
      filename.dirname.mkpath
    end

    def write_import_data(data)
      filename.write(JSON.generate(data))
    end

    it 'imports a single model with multiple profiles' do
      write_import_data([
        { model_name: 'qwen3.5-4b-q4', profiles: [
          { profile: 'default', options: { num_predict: 100 } },
          { profile: 'coding',  options: { num_predict: 200 } },
        ]},
      ])
      expect(chat.import_model_options(filename)).to eq true
      expect(chat.get_stored_model_options('qwen3.5-4b-q4', profile: 'default'))
        .to eq(num_predict: 100)
      expect(chat.get_stored_model_options('qwen3.5-4b-q4', profile: 'coding'))
        .to eq(num_predict: 200)
    end

    it 'lets user pick a model when multiple are present' do
      write_import_data([
        { model_name: 'qwen3.5-4b-q4', profiles: [
          { profile: 'default', options: { num_predict: 100 } } ]},
        { model_name: 'mistral', profiles: [
          { profile: 'default', options: { temperature: 0.7 } } ]},
      ])
      expect(chat).to receive(:choose_multi).and_return ['mistral']
      expect(chat.import_model_options(filename)).to eq true
      expect(chat.get_stored_model_options('mistral', profile: 'default'))
        .to eq(temperature: 0.7)
      expect(chat.get_stored_model_options('qwen3.5-4b-q4', profile: 'default'))
        .to be_empty
    end

    it 'imports all models when [ALL] is selected' do
      write_import_data([
        { model_name: 'qwen3.5-4b-q4', profiles: [
          { profile: 'default', options: { num_predict: 100 } } ]},
        { model_name: 'mistral', profiles: [
          { profile: 'default', options: { temperature: 0.7 } } ]},
      ])
      expect(chat).to receive(:choose_multi).and_return %w[ qwen3.5-4b-q4 mistral ]
      expect(chat.import_model_options(filename)).to eq true
      expect(chat.get_stored_model_options('qwen3.5-4b-q4', profile: 'default'))
        .to eq(num_predict: 100)
      expect(chat.get_stored_model_options('mistral', profile: 'default'))
        .to eq(temperature: 0.7)
    end

    it 'skips identical profiles without prompting' do
      chat.store_model_options('qwen3.5-4b-q4', { num_predict: 100 }, profile: 'default')
      write_import_data([
        { model_name: 'qwen3.5-4b-q4', profiles: [
          { profile: 'default', options: { num_predict: 100 } } ]},
      ])
      expect(chat).not_to receive(:confirm?)
      expect(chat.import_model_options(filename)).to eq true
    end

    it 'shows diff and skips when override is declined' do
      chat.store_model_options('qwen3.5-4b-q4', { num_predict: 99 }, profile: 'default')
      write_import_data([
        { model_name: 'qwen3.5-4b-q4', profiles: [
          { profile: 'default', options: { num_predict: 200 } } ]},
      ])
      expect(chat).to receive(:confirm?).and_return false
      expect(chat.import_model_options(filename)).to eq true
      expect(chat.get_stored_model_options('qwen3.5-4b-q4', profile: 'default'))
        .to eq(num_predict: 99)
    end

    it 'overrides when confirmed' do
      chat.store_model_options('qwen3.5-4b-q4', { num_predict: 99 }, profile: 'default')
      write_import_data([
        { model_name: 'qwen3.5-4b-q4', profiles: [
          { profile: 'default', options: { num_predict: 200 } } ]},
      ])
      expect(chat).to receive(:confirm?).and_return true
      expect(chat.import_model_options(filename)).to eq true
      expect(chat.get_stored_model_options('qwen3.5-4b-q4', profile: 'default'))
        .to eq(num_predict: 200)
    end

    it 'returns nil on invalid format' do
      filename.write(JSON.generate(model_name: 'x', options: {}))
      expect(chat.import_model_options(filename)).to be nil
    end

    it 'cancels when user selects [EXIT]' do
      write_import_data([
        { model_name: 'a', profiles: [{ profile: 'd', options: {} }] },
        { model_name: 'b', profiles: [{ profile: 'd', options: {} }] },
      ])
      expect(chat).to receive(:choose_multi).and_return nil
      expect(chat.import_model_options(filename)).to be nil
    end
  end
  describe '#fill_up_model_options' do
    it 'fills every Camel::Options attribute key' do
      result = chat.fill_up_model_options(temperature: 0.5)
      expect(result[:temperature]).to eq 0.5
      expect(result.keys).to include(:top_p, :max_tokens, :seed)
    end
  end

  describe '#edit_model_options' do
    before do
      chat.store_model_options('qwen3.5-4b-q4', { temperature: 0.5 })
    end

    it 'persists the edited options' do
      expect(chat).to receive(:edit_text)
        .and_return('{"temperature":0.9,"top_p":0.8}')
      chat.edit_model_options('qwen3.5-4b-q4')
      expect(chat.get_stored_model_options('qwen3.5-4b-q4'))
        .to eq(temperature: 0.9, top_p: 0.8)
    end

    it 'keeps the old options when the JSON is invalid' do
      expect(chat).to receive(:edit_text).and_return('{oops')
      expect { chat.edit_model_options('qwen3.5-4b-q4') }.not_to raise_error
      expect(chat.get_stored_model_options('qwen3.5-4b-q4'))
        .to eq(temperature: 0.5)
    end
  end

  describe '#edit_model_metadata' do
    before do
      allow(chat).to receive(:confirm?)
    end

    it 'warns when the model has no record and is not on the engine' do
      expect(chat.edit_model_metadata('nixda')).to be_nil
    end

    it 'seeds a live model that has no record yet' do
      expect(chat).to receive(:edit_text).and_return(nil)
      expect(chat.edit_model_metadata('qwen3-embedding-q8')).to be_nil
      expect(CamelChat::Database::Models::Model
        .where(engine_id: 'qwen3-embedding-q8').first).not_to be_nil
    end

    it 're-syncs from the engine when refresh is set' do
      chat.instance_variable_set(:@model, 'qwen4-35b-iq3')
      expect(chat).to receive(:edit_text).and_return(nil)
      chat.edit_model_metadata('qwen4-35b-iq3', refresh: true)
      record = CamelChat::Database::Models::Model
        .where(engine_id: 'qwen4-35b-iq3').first
      expect(record.context_length).to eq 32768
    end

    it 'saves edited fields and refreshes in-memory metadata' do
      chat.instance_variable_set(:@model, 'qwen4-35b-iq3')
      expect(chat).to receive(:edit_text)
        .and_return('{"name":"MyName","thinking":["low"]}')
      chat.edit_model_metadata('qwen4-35b-iq3')
      record = CamelChat::Database::Models::Model
        .where(engine_id: 'qwen4-35b-iq3').first
      expect(record.name).to eq 'MyName'
      expect(record.thinking).to eq %w[ low ]
    end

    it 'handles invalid JSON without raising' do
      expect(chat).to receive(:edit_text).and_return('{bad')
      expect { chat.edit_model_metadata('qwen4-35b-iq3') }.not_to raise_error
    end
  end

  describe '#choose_editable_model' do
    before do
      ['dommymommy-12b-q8', 'qwen3-embedding-q8'].each do |id|
        CamelChat::Database::Models::Model.find_or_create_by_engine_id(
          engine_id: id, name: id
        )
      end
    end

    it 'returns the id for an exact match' do
      expect(chat.choose_editable_model('qwen3-embedding-q8'))
        .to eq 'qwen3-embedding-q8'
    end

    it 'returns nil when no record matches' do
      expect(chat.choose_editable_model('does-not-exist')).to be_nil
    end

    it 'narrowing to a single record returns it directly' do
      expect(chat.choose_editable_model('?dommymommy')).to eq 'dommymommy-12b-q8'
    end

    it 'prompts for a choice when multiple records match' do
      wrapper = SearchUI::Wrapper.new('qwen3-embedding-q8', display: 'x')
      expect(chat).to receive(:choose_entry).and_return wrapper
      expect(chat.choose_editable_model).to eq 'qwen3-embedding-q8'
    end
  end

  describe '#show_model_metadata' do
    before do
      allow(chat).to receive(:confirm?)
      CamelChat::Database::Models::Model.find_or_create_by_engine_id(
        engine_id: 'showme', name: 'Show Me',
        capabilities: %w[ tools thinking ], modalities: %w[ text ],
        thinking: %w[ low high ]
      )
    end

    it 'displays the record via puts' do
      expect(chat).to receive(:feedback).at_least(:once)
      chat.show_model_metadata('showme')
    end

    it 'warns when the model has no record' do
      expect(chat.show_model_metadata('nope')).to be_nil
    end
  end
  describe '#upsert_model_record' do
    it 'stores the engine base URL without query params or creds' do
      model_data = chat.engine.models.data.first
      chat.upsert_model_record(model_data, engine: chat.engine)
      record = CamelChat::Database::Models::Model
        .where(engine_id: model_data.id).first
      base = chat.engine.base_url
      expect(record.engine_url_prefix)
        .to eq "#{base.scheme}://#{base.host}:#{base.port}"
    end

    it 'backfills the URL prefix on existing records' do
      model_data = chat.engine.models.data.first
      # Simulate a pre-migration row without a URL prefix
      record = CamelChat::Database::Models::Model.create(
        engine_id: model_data.id,
        name:       model_data.id,
        capabilities: [], modalities: [], thinking: [],
        context_length: nil
      )
      chat.upsert_model_record(model_data, engine: chat.engine)
      record.reload
      base = chat.engine.base_url
      expect(record.engine_url_prefix)
        .to eq "#{base.scheme}://#{base.host}:#{base.port}"
    end
  end

  describe '#edit_session_model_options' do
    it 'updates the session options from the editor' do
      expect(chat).to receive(:edit_text).and_return('{"temperature":0.5}')
      chat.edit_session_model_options
      expect(chat.get_session_model_options).to include(temperature: 0.5)
    end

    it 'logs and returns when the JSON is invalid' do
      expect(chat).to receive(:edit_text).and_return('{bad')
      expect(chat.edit_session_model_options).to be_nil
    end
  end

  describe '#copy_model_options_from_session' do
    it 'copies the session options into the stored profile' do
      chat.session.update(model_options: { temperature: 0.5 })
      chat.copy_model_options_from_session('qwen3.5-4b-q4')
      expect(chat.get_stored_model_options('qwen3.5-4b-q4'))
        .to eq(temperature: 0.5)
    end
  end

  describe '#copy_model_options_profile' do
    before do
      allow(chat).to receive(:choose_model).and_return('qwen3.5-4b-q4')
      allow(chat).to receive(:choose_profile_for_model).and_return('default')
    end

    it 'returns early when the source profile is empty' do
      expect(chat.copy_model_options_profile('mistral')).to be_nil
    end

    it 'copies when the destination profile is absent' do
      chat.store_model_options('qwen3.5-4b-q4', { temperature: 0.5 })
      chat.copy_model_options_profile('mistral')
      expect(chat.get_stored_model_options('mistral')).to eq(temperature: 0.5)
    end

    it 'denies the copy when the destination exists and user declines' do
      chat.store_model_options('qwen3.5-4b-q4', { temperature: 0.5 })
      chat.store_model_options('mistral', { temperature: 0.9 })
      expect(chat).to receive(:confirm?).and_return(false)
      chat.copy_model_options_profile('mistral')
      expect(chat.get_stored_model_options('mistral')).to eq(temperature: 0.9)
    end

    it 'overwrites when the destination exists and user confirms' do
      chat.store_model_options('qwen3.5-4b-q4', { temperature: 0.5 })
      chat.store_model_options('mistral', { temperature: 0.9 })
      expect(chat).to receive(:confirm?).and_return(true)
      chat.copy_model_options_profile('mistral')
      expect(chat.get_stored_model_options('mistral')).to eq(temperature: 0.5)
    end
  end

  describe '#delete_model_options_profile' do
    it 'returns when the profile selection is cancelled' do
      expect(chat).to receive(:choose_profile_for_model).and_return(nil)
      expect(chat.delete_model_options_profile('mistral')).to be_nil
    end

    it 'denies when the user declines' do
      expect(chat).to receive(:choose_profile_for_model).and_return('coding')
      expect(chat).to receive(:confirm?).and_return(false)
      chat.delete_model_options_profile('mistral')
    end

    it 'resets the default profile to empty options' do
      chat.store_model_options('mistral', { temperature: 0.5 }, profile: 'default')
      expect(chat).to receive(:choose_profile_for_model).and_return('default')
      expect(chat).to receive(:confirm?).and_return(true)
      chat.delete_model_options_profile('mistral')
      expect(
        chat.get_stored_model_options('mistral', profile: 'default')
      ).to be_empty
    end

    it 'destroys a non-default profile' do
      chat.store_model_options('mistral', { temperature: 0.5 }, profile: 'coding')
      expect(chat).to receive(:choose_profile_for_model).and_return('coding')
      expect(chat).to receive(:confirm?).and_return(true)
      chat.delete_model_options_profile('mistral')
      expect(
        CamelChat::Database::Models::ModelOptions
        .where(model_name: 'mistral', profile: 'coding').count
      ).to eq 0
    end
  end

  describe '#choose_profile_for_model' do
    it 'returns the only profile without prompting' do
      chat.store_model_options('qwen3.5-4b-q4', { temperature: 0.5 })
      expect(chat.choose_profile_for_model('qwen3.5-4b-q4')).to eq 'default'
    end

    it 'returns the chosen profile from the list' do
      chat.store_model_options('qwen3.5-4b-q4', { temperature: 0.5 })
      chat.store_model_options('qwen3.5-4b-q4', { top_p: 0.9 }, profile: 'coding')
      expect(chat).to receive(:choose_entry).and_return('coding')
      expect(chat.choose_profile_for_model('qwen3.5-4b-q4')).to eq 'coding'
    end

    it 'returns nil when the user exits' do
      chat.store_model_options('qwen3.5-4b-q4', { temperature: 0.5 })
      chat.store_model_options('qwen3.5-4b-q4', { top_p: 0.9 }, profile: 'coding')
      expect(chat).to receive(:choose_entry).and_return('[EXIT]')
      expect(chat.choose_profile_for_model('qwen3.5-4b-q4')).to be_nil
    end

    it 'creates a new profile name when offered' do
      chat.store_model_options('qwen3.5-4b-q4', { temperature: 0.5 })
      expect(chat).to receive(:choose_entry).and_return('[NEW]')
      expect(chat).to receive(:ask?).and_return('brand')
      expect(
        chat.choose_profile_for_model('qwen3.5-4b-q4', allow_new: true)
      ).to eq 'brand'
    end

    it 'rejects a new profile name that already exists' do
      chat.store_model_options('qwen3.5-4b-q4', { temperature: 0.5 })
      chat.store_model_options('qwen3.5-4b-q4', { top_p: 0.9 }, profile: 'taken')
      expect(chat).to receive(:choose_entry).and_return('[NEW]')
      expect(chat).to receive(:ask?).and_return('taken')
      expect(
        chat.choose_profile_for_model('qwen3.5-4b-q4', allow_new: true)
      ).to be_nil
    end
  end

  describe '#export_model_options (empty store)' do
    it 'warns when there is nothing to export' do
      CamelChat::Database::Models::ModelOptions.dataset.delete
      expect(chat.export_model_options).to be_nil
    end
  end

  describe '#model_present?' do
    it 'returns nil when the engine raises' do
      engine = instance_double(Camel::Client)
      allow(engine).to receive(:models)
        .and_raise(Camel::Errors::NotFoundError)
      expect(chat.model_present?('any', engine:)).to be_nil
    end

    it 'derives thinking levels from a rich /props response' do
      stub_request(:get, %r(/props\?model=)).to_return(
        status: 200,
        body: {
          chat_template_caps: {
            supports_reasoning_effort: true,
            reasoning_effort_levels: %w[ low medium high ],
          },
        }.to_json
      )
      metadata = chat.model_present?('qwen4-35b-iq3', engine: chat.engine)
      expect(metadata.thinking).to eq %w[ low medium high ]
      expect(metadata.can?('thinking')).to be true
    end
  end

  describe '#model_with_favourite' do
    it 'wraps model data with a favourite marker' do
      data = double(id: 'abc', name: 'ABC', url: 'http://api.example.com/api')
      wrapper = chat.model_with_favourite(data, favourited: true)
      expect(wrapper).to eq 'abc'
      expect(wrapper.value).to eq 'abc'
      expect(wrapper.to_s).to include('ABC')
      expect(wrapper.to_s).to include("\u2B50")
      expect(wrapper.to_s).to include('http://api.example.com/api')
    end
  end

  describe '#all_models' do
    it 'lists every engine model as a wrapper' do
      models = chat.all_models
      expect(models.size).to eq 6
      expect(models.map(&:value)).to include('qwen4-35b-iq3')
    end
  end

  describe '#prepare_model' do
    it 'clamps thinking and tools for a limited model' do
      allow(chat).to receive(:think?).and_return(true)
      allow(chat).to receive(:tools_support)
        .and_return(double(on?: true, set: nil))
      chat.prepare_model('qwen3.5-4b-q4')
      metadata = chat.instance_variable_get(:@model_metadata)
      expect(metadata.can?('tools')).to be false
      expect(chat.session.think_mode).to eq 'disabled'
    end
  end

  describe '#reconfigure_model_options' do
    before do
      chat.instance_variable_set(:@model, 'qwen3.5-4b-q4')
    end

    it 'populates blank session options from the stored profile' do
      chat.store_model_options('qwen3.5-4b-q4', { temperature: 0.7 })
      chat.session.update(model_options: {})
      chat.reconfigure_model_options(profile: 'default', keep_options: false)
      expect(chat.get_session_model_options).to eq(temperature: 0.7)
    end

    it 'stores and applies defaults when nothing is stored' do
      allow(chat).to receive(:get_default_model_options).and_return({})
      chat.session.update(model_options: {})
      chat.reconfigure_model_options(profile: 'default', keep_options: false)
      expect(chat.get_session_model_options).to be_empty
    end

    it 'leaves options that match a saved profile untouched' do
      chat.store_model_options('qwen3.5-4b-q4', { temperature: 0.5 })
      chat.store_model_options('qwen3.5-4b-q4', { top_p: 0.9 }, profile: 'coding')
      chat.session.update(model_options: { top_p: 0.9 })
      chat.reconfigure_model_options(profile: 'default', keep_options: false)
      expect(chat.get_session_model_options).to eq(top_p: 0.9)
    end

    it 'prompts and keeps options that match no profile when declined' do
      chat.store_model_options('qwen3.5-4b-q4', { temperature: 0.5 })
      chat.session.update(model_options: { temperature: 0.9 })
      allow(chat).to receive(:use_pager).and_yield(StringIO.new)
      expect(chat).to receive(:confirm?).and_return(false)
      chat.reconfigure_model_options(profile: 'default', keep_options: false)
      expect(chat.get_session_model_options).to eq(temperature: 0.9)
    end

    it 'switches to the chosen profile when confirmed' do
      chat.store_model_options('qwen3.5-4b-q4', { temperature: 0.5 })
      chat.store_model_options('qwen3.5-4b-q4', { top_p: 0.9 }, profile: 'coding')
      chat.session.update(model_options: { temperature: 0.9 })
      allow(chat).to receive(:use_pager).and_yield(StringIO.new)
      expect(chat).to receive(:confirm?).and_return(true)
      expect(chat).to receive(:choose_profile_for_model).and_return('coding')
      chat.reconfigure_model_options(profile: 'default', keep_options: false)
      expect(chat.get_session_model_options).to eq(top_p: 0.9)
    end
  end

  describe '#use_model interactive paths' do
    it 'prompts for a model when none is given' do
      expect(chat).to receive(:choose_model).and_return('qwen4-35b-iq3')
      expect(chat.use_model(nil).id).to eq 'qwen4-35b-iq3'
    end

    it 'offers reselection when the model is unknown' do
      expect(chat).to receive(:choose_model)
        .and_return('nixda', 'qwen4-35b-iq3')
      expect(chat).to receive(:confirm?).and_return(true)
      expect(chat.use_model('nixda').id).to eq 'qwen4-35b-iq3'
    end

    it 'keeps the current model when reselection is declined' do
      chat.use_model('qwen4-35b-iq3')
      expect(chat).to receive(:choose_model).and_return('nixda')
      expect(chat).to receive(:confirm?).and_return(false)
      expect(chat.use_model('nixda').id).to eq 'qwen4-35b-iq3'
    end

    it 'raises when no usable model remains' do
      chat.instance_variable_set(:@model, nil)
      expect(chat).to receive(:choose_model).and_return('nixda')
      expect(chat).to receive(:confirm?).and_return(false)
      expect { chat.use_model('nixda') }
        .to raise_error(CamelChat::UnknownModelError)
    end
  end

  describe '#choose_model' do
    it 'returns a regex selector match when it is unique' do
      expect(chat.choose_model('?qwen4', 'fallback')).to eq 'qwen4-35b-iq3'
    end

    it 'falls back to the cli model when it is not present' do
      expect(chat.choose_model('notarealmodel', 'fallback'))
        .to eq 'notarealmodel'
    end

    it 'prompts when no model is supplied' do
      expect(chat).to receive(:choose_entry)
        .and_return(SearchUI::Wrapper.new('tsundere-12b-q8'))
      expect(chat.choose_model('', 'fallback')).to eq 'tsundere-12b-q8'
    end
  end
end
