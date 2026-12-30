describe CamelChat::Information do
  let :chat do
    CamelChat::Chat.new(argv: chat_default_config).expose
  end

  connect_to_engine

  before do
    const_conf_as(
      'CC::PAGER' => nil
    )
  end

  describe ::CamelChat::Information::UserAgent do
    it 'has progname' do
      expect(chat.progname).to eq 'camel_chat'
    end

    it 'has user_agent' do
      expect(chat.user_agent).to match %r(\Acamel_chat/\d+\.\d+\.\d+\z)
    end
  end

  it 'can show collection_stats' do
    expect(STDOUT).to receive(:puts).with(/Current Collection/)
    expect(chat.collection_stats).to be_nil
  end

  it 'can show info' do
    expect { |b| chat.use_pager(&b) }.to yield_with_args(StringIO)
    expect(chat).to receive(:feedback).
      with(a_string_including('Running camel_chat version'), output: STDOUT)
    expect(STDOUT).to receive(:puts).with(/Documents database cache/)
    expect(STDOUT).to receive(:puts).with(/Currently selected search engine/)
    expect(STDOUT).to receive(:puts).with(/Current chat model is/)
    expect(STDOUT).to receive(:puts).with(/Session:/)
    expect(STDOUT).to receive(:puts).with(/Current System Prompt/)
    expect(STDOUT).to receive(:puts).with(/💃 Persona:/)
    expect(STDOUT).to receive(:puts).with(/Tools support enabled/)
    expect(STDOUT).to receive(:puts).with(/Runtime Information enabled/)
    expect(chat.info).to be_nil
  end

  it 'reports no persona selected in the dashboard' do
    allow(chat).to receive(:default_persona_name).and_return(nil)
    out = StringIO.new
    chat.info(output: out)
    expect(out.string).to include('No persona selected.')
  end

  it 'can display display_config' do
    expect(chat.config).to receive(:to_s).and_return('test configuration')
    expect { chat.expose(:display_config) }.not_to raise_error
  end

  it 'can show display_chat_help' do
    expect(chat).to receive(:help_message)
    expect(chat.display_chat_help).to be_nil
  end

  it 'can show usage' do
    expect(chat).to receive(:feedback).with(a_string_including('Usage: camel_chat'))
    expect(chat.usage).to eq 0
  end

  it 'can show  version' do
    expect(chat).to receive(:feedback).with(a_string_including('camel_chat'))
    expect(chat.version).to eq 0
  end

  it 'can show server version' do
    expect(chat.server_version).to eq 'v279'
  end

  it 'can show server URL' do
    expect(chat.server_url).to be_a URI::HTTP
  end

  describe '#client' do
    it 'returns progname and version separated by a space' do
      expect(chat.client).to eq("camel_chat #{CamelChat::VERSION}")
    end
  end

  describe '#collection_descriptions' do
    it 'returns a hash of collection name to description' do
      chat::models::Collection.insert(
        name: 'zz_test', description: 'A test collection'
      )
      descs = chat.collection_descriptions
      expect(descs).to be_a(Hash)
      expect(descs['zz_test']).to eq('A test collection')
    end

    it 'returns an empty hash when no collections exist' do
      chat::models::Collection.dataset.delete
      expect(chat.collection_descriptions).to eq({})
    end
  end

  describe '#user' do
    it 'falls back to n/a when user is not set' do
      const_conf_as('CC::CAMEL::CHAT::USER' => nil)
      expect(chat.user).to eq('n/a')
    end
  end

  describe '#infobar_message' do
    it 'returns a hash from the config' do
      expect(chat.infobar_message).to be_a(Hash)
    end
  end

  describe '#redact_password' do
    it 'redacts the password from a URI with credentials' do
      uri = URI.parse('http://flori:s3cret@host:9292')
      expect(chat.redact_password(uri)).to eq('http://flori:***@host:9292')
    end

    it 'leaves the original URI untouched' do
      uri = URI.parse('http://flori:s3cret@host:9292')
      chat.redact_password(uri)
      expect(uri.password).to eq('s3cret')
    end

    it 'parses a String argument' do
      expect(chat.redact_password('http://flori:s3cret@host:9292')).
        to eq('http://flori:***@host:9292')
    end

    it 'returns URLs without a password unchanged' do
      expect(chat.redact_password(URI.parse('http://host:9292'))).
        to eq('http://host:9292')
    end
  end

  describe '#info_model' do
    def use_model_with(metadata)
      allow(chat).to receive(:reconfigure_model_options)
      expect(chat).to receive(:choose_model).and_return('target')
      expect(chat).to receive(:model_present?).
        with('target', engine: chat.engine).and_return(metadata)
      chat.use_model('target')
    end

    def metadata_with(**overrides)
      CamelChat::ModelHandling::ModelMetadata.new(**{
        id: 'target', name: 'target', capabilities: %w[ completion ],
        thinking: nil, chat_template_caps: nil, modalities: []
      }.merge(overrides))
    end

    it 'prints capabilities and modalities without thinking' do
      use_model_with(metadata_with(modalities: %w[ vision ]))
      out = StringIO.new
      chat.info_model(output: out)
      expect(out.string).to include('Current chat model is')
      expect(out.string).to include('Capabilities: completion')
      expect(out.string).to include('Modalities: vision')
      expect(out.string).to include('Thinking: Unavailable')
    end

    it 'prints thinking levels and default' do
      use_model_with(metadata_with(
        capabilities: %w[ thinking ], thinking: %w[ low high ]
      ))
      out = StringIO.new
      chat.info_model(output: out)
      expect(out.string).to include('Thinking Levels:')
      expect(out.string).to include('low')
      expect(out.string).to include('default:')
    end

    it 'prints stored profile options when present' do
      chat.store_model_options(
        'target', { num_predict: 100 }, profile: 'default'
      )
      use_model_with(metadata_with)
      out = StringIO.new
      chat.info_model(output: out)
      expect(out.string).to include('Stored Profile Options:')
      expect(out.string).to include('default')
      expect(out.string).to include('num_predict')
    end

    it 'prints session options when present' do
      allow(chat).to receive(:model_options).
        and_return({ 'num_predict' => 42 })
      use_model_with(metadata_with)
      out = StringIO.new
      chat.info_model(output: out)
      expect(out.string).to include('Session Options:')
      expect(out.string).to include('num_predict')
    end
  end

  describe '#info_session' do
    before do
      allow(chat).to receive(:info_session).and_call_original
    end


    it 'prints session state with a persona' do
      out = StringIO.new
      chat.info_session(output: out)
      expect(out.string).to include('Current session')
      expect(out.string).to include('Current Session Working Directory')
      expect(out.string).to include('Current System Prompt')
      expect(out.string).to include('Persona')
      expect(out.string).to include('Current chat model is')
      expect(out.string).to include('Context Usage')
      expect(out.string).to include('Conversation Length')
      expect(out.string).to include('Think mode')
      expect(out.string).to include('Tools support')
      expect(out.string).to include('Streaming')
      expect(out.string).to include('Voice output')
      expect(out.string).to include('Location')
      expect(out.string).to include('Context format')
      expect(out.string).to include('Context manifest')
    end

    it 'prints the voices selector when voice is on' do
      chat.session.update(voice_enabled: true)
      out = StringIO.new
      chat.info_session(output: out)
      expect(out.string).to include('Voice')
    end

    it 'reports no persona when none is selected' do
      allow(chat).to receive(:default_persona_name).and_return(nil)
      out = StringIO.new
      chat.info_session(output: out)
      expect(out.string).to include('No persona selected.')
    end
  end

  describe '#info_runtime' do
    it 'prints static and dynamic values' do
      const_conf_as('CC::FASTFETCH' => nil)
      out = StringIO.new
      chat.info_runtime(output: out)
      expect(out.string).to include('Runtime Information')
      expect(out.string).to include('Static:')
      expect(out.string).to include('Dynamic:')
      expect(out.string).to include('client:')
      expect(out.string).to include('machine: n/a')
      expect(out.string).to include('session_name:')
      expect(out.string).to include('git_sha:')
    end
  end

  describe '#info_rag' do
    it 'prints the RAG model, splitter and collection stats' do
      out = StringIO.new
      chat.info_rag(output: out)
      expect(out.string).to include('Current RAG model is')
      expect(out.string).to include('Text splitter is')
      expect(out.string).to include('Current Collection')
      expect(out.string).to include('Embedding')
      expect(out.string).to include('Document policy')
    end

    it 'prints triggers when configured' do
      chat.session.update(trigger: {
        'my_collection' => {
          'enabled' => true, 'prompt_name' => 'my_rerank',
          'text_count' => 5
        },
        'other' => {
          'enabled' => false, 'prompt_name' => 'other_prompt'
        }
      })
      out = StringIO.new
      chat.info_rag(output: out)
      expect(out.string).to include('Trigger')
      expect(out.string).to include('my_collection')
      expect(out.string).to include('my_rerank')
      expect(out.string).to include('Text count: 5')
      expect(out.string).to include('Text count: unlimited')
    end

    it 'prints the embedding engine URL when configured' do
      const_conf_as(
        'CC::CAMEL::EMBEDDING_URL' =>
          URI.parse('http://user:s3cret@embed:9292')
      )
      out = StringIO.new
      chat.info_rag(output: out)
      expect(out.string).to include('Connected to embedding engine server')
      expect(out.string).to include('user:***@embed:9292')
    end

    it 'prints embedding model options when present' do
      exposed = chat.expose
      exposed.instance_variable_set(:@embedding_model_options, { 'dimensions' => 1024 })
      out = StringIO.new
      exposed.info_rag(output: out)
      expect(out.string).to include('Options:')
      expect(out.string).to include('dimensions')
    end

    it 'only prints switch and policy when embedding is off' do
      chat.session.update(embedding_enabled: false)
      out = StringIO.new
      chat.info_rag(output: out)
      expect(out.string).not_to include('Current RAG model')
      expect(out.string).to include('Embedding is currently not performed.')
      expect(out.string).to include('Document policy')
    end
  end

  describe '#print_welcome' do
    it 'prints version and server info' do
      out = StringIO.new
      chat.print_welcome(output: out)
      expect(out.string).to include('Running camel_chat version')
      expect(out.string).to include('Connected to engine server version')
      expect(out.string).to include('v279')
    end
  end

  describe '#static_runtime_information' do
    it 'interpolates the static prompt template' do
      const_conf_as('CC::FASTFETCH' => nil)
      result = chat.static_runtime_information
      expect(result).to include('Name of the chat user')
      expect(result).to include('Machine: n/a')
      expect(result).to include('Client is camel_chat')
    end
  end

  describe '#dynamic_runtime_information' do
    it 'interpolates the dynamic prompt template' do
      result = chat.dynamic_runtime_information
      expect(result).to include('Current directory is')
      expect(result).to include('Current time is')
      expect(result).to include('Session')
      expect(result).to include('Context usage is')
    end
  end

  describe '#conversation_length' do
    it 'formats tokens and bytes for stored messages' do
      chat.messages << CamelChat::Message.new(
        role: 'user', sender_name: 'Florian',
        content: 'hello world', group_uuid: 'test-group'
      )
      expect(chat.conversation_length).to match(/\A.+ \(.+\)\z/)
    end
  end

  describe '#runtime_information_inject' do
    it 'appends a runtime_information tool message' do
      before = chat.messages.size
      chat.runtime_information_inject(group_uuid: 'test-group')
      expect(chat.messages.size).to eq(before + 1)
      message = chat.messages.last
      expect(message.role).to eq('tool')
      expect(message.tool_name).to eq('runtime_information')
      expect(message.group_uuid).to eq('test-group')
      expect(message.content).to include('Current directory is')
    end

    it 'is a no-op when runtime_info is off' do
      chat.session.update(runtime_info_enabled: false)
      before = chat.messages.size
      chat.runtime_information_inject(group_uuid: 'test-group')
      expect(chat.messages.size).to eq(before)
    end
  end

  describe '#context helpers' do
    it 'reads the context length from the session' do
      expect(chat.current_context_length).
        to eq(chat.session.context_length)
    end

    it 'delegates filled and plain usage' do
      expect(chat.context_filled).to be_a(Float)
      expect(chat.context_filled).to be_between(0.0, 1.0)
      expect(chat.context_usage_plain).to be_a(String)
      expect(chat.context_usage_plain).to include('%')
    end

    it 'delegates colored usage' do
      expect(chat.context_usage_colored).to be_a(String)
      expect(chat.context_usage_colored).to include('%')
    end
  end

  describe '#machine_profile' do
    it 'returns nil when fastfetch is missing' do
      const_conf_as('CC::FASTFETCH' => nil)
      expect(chat.expose(:machine_profile)).to be_nil
      expect(chat.expose(:machine_profile)).to be_nil
    end

    it 'parses fastfetch JSON output' do
      script = asset_tmp_path('tmp/fake_fastfetch')
      File.write(script, <<~SH)
        #!/bin/sh
        echo '[
          {"type":"OS","result":{"name":"Omarchy","versionID":"4.6.1","idLike":"arch"}},
          {"type":"Title","result":{"hostName":"dev","userName":"flori"}},
          {"type":"Kernel","result":{"release":"7.3.8-2-omarchy","architecture":"x86_64"}},
          {"type":"CPU","result":{"cpu":"AMD Ryzen 7 9700X (16)"}},
          {"type":"GPU","result":[
            {"type":"Integrated","name":"Radeon Graphics"},
            {"type":"Discrete","name":"AMD Radeon RX 9070 XT"}
          ]},
          {"type":"WM","result":{"processName":"Hyprland","protocolName":"Wayland"}},
          {"type":"DE","error":"No DE found"},
          {"type":"Memory","result":{"total":67047337984}},
          {"type":"Editor","result":{"exe":"vim","version":"9.2"}},
          {"type":"Packages","result":{"all":1970}},
          {"type":"Chassis","result":{"type":"ITX"}},
          {"type":"Board","result":{"name":"ROG STRIX B650E-I"}},
          {"type":"BIOS","result":{"type":"UEFI","version":"3842"}}
        ]'
      SH
      File.chmod(0o755, script)
      const_conf_as('CC::FASTFETCH' => script.to_path)
      result = chat.expose(:machine_profile)
      expect(result).to include('Omarchy 4.6.1 (arch)')
      expect(result).to include('host: dev')
      expect(result).to include('7.3.8-2-omarchy x86_64')
      expect(result).to include('AMD Ryzen 7 9700X (16)')
      expect(result).to include('AMD Radeon RX 9070 XT')
      expect(result).to include('Hyprland/Wayland (no DE)')
      expect(result).to include(chat.expose(:format_bytes, 67_047_337_984))
      expect(result).to include('vim 9.2')
      expect(result).to include('1970 pkgs')
      expect(result).to include('ITX')
      expect(result).to include('ROG STRIX B650E-I')
      expect(result).to include('UEFI 3842')
    ensure
      script&.delete if defined?(script) && script&.exist?
    end
  end
end
