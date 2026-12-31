describe CamelChat::Tools::GenerateImage do
  let :chat do
    CamelChat::Chat.new(argv: chat_default_config)
  end

  connect_to_engine

  before do
    const_conf_as(
      'CC::CAMEL::CHAT::TOOLS::IMAGE_GENERATOR::WORKFLOW' => { '1.2' => { 'inputs' => { 'text' => 'before ' } } },
      'CC::CAMEL::CHAT::TOOLS::IMAGE_GENERATOR::PROMPT_NODE_ID' => '1.2',
    )
  end

  let :service_url do
    URI.parse('http://localhost:8081')
  end

  it 'can have name' do
    expect(described_class.new(chat).name).to eq 'generate_image'
  end

  it 'can have tool' do
    expect(described_class.new(chat).tool).to be_a Camel::Tool
  end

  let :arguments do
    OpenStruct.new(
      prompt: 'A fluffy white kitten in a cyberpunk city',
      filename_prefix: 'fluffy-cyber'
    )
  end

  let :tool_call do
    double(
      'ToolCall',
      function: double(
        name:      'generate_image',
        arguments:
      )
    )
  end

  context 'when executing' do
    let(:instance) { described_class.new(chat) }

    it 'can be executed successfully' do
      expect(CC::CAMEL::CHAT::TOOLS::IMAGE_GENERATOR).to receive(:URL?).
        and_return(service_url)
      # Mock the API sequence: prompt -> poll -> success
      expect(instance).to receive(:post_url).and_return(
        OpenStruct.new(prompt_id: '12345')
      )
      expect(instance).to receive(:poll_for_image).and_return('kitten_output.png')

      result = instance.execute(tool_call)

      expect(chat.links).to include(%r{/api/view.*filename=kitten_output.png})

      expect(result).to be_a(String)
      json = json_object(result)
      expect(json.status).to eq 'success'
      expect(json.url).to include('/api/view')
      expect(json.url).to include('filename=kitten_output.png')
      expect(described_class.summary_template(result:)).to\
        match(/Image successfully generated!/)
    end

    it 'returns an error when prompt is missing' do
      arguments.prompt = nil

      result = instance.execute(tool_call)

      json = json_object(result)
      expect(json.error).to eq 'CamelChat::ToolFunctionArgumentError'
      expect(json.message).to include('require prompt argument')
      expect(described_class.summary_template(result:)).to\
        include('require prompt argument')
    end

    it 'returns an error when ComfyUI configuration is missing' do
      # Force a config error by simulating the CamelChat::CamelChatError
      expect(CC::CAMEL::CHAT::TOOLS::IMAGE_GENERATOR).to receive(:URL?).and_return(nil)

      result = instance.execute(tool_call)

      json = json_object(result)
      expect(json.error).to eq 'CamelChat::ConfigMissingError'
      expect(json.message).to include('Require env var CAMEL_CHAT_TOOLS_IMAGE_GENERATOR_URL configuration')
      expect(described_class.summary_template(result:)).to\
        include('Failed to generate image:')
    end

    it 'returns a timeout error when polling fails' do
      expect(CC::CAMEL::CHAT::TOOLS::IMAGE_GENERATOR).to receive(:URL?).
        and_return(service_url)
      expect(instance).to receive(:post_url).and_return(
        OpenStruct.new(prompt_id: '12345')
      )
      expect(instance).to receive(:poll_for_image).and_return(nil)

      result = instance.execute(tool_call)

      json = json_object(result)
      expect(json.error).to eq 'CamelChat::CamelChatError'
      expect(json.message).to include('took too long or failed')
      expect(described_class.summary_template(result:)).to\
        include('took too long or failed')
    end

    it 'handles API failures gracefully' do
      expect(CC::CAMEL::CHAT::TOOLS::IMAGE_GENERATOR).to receive(:URL?).
        and_return(service_url)
      expect(instance).to receive(:post_url).and_return(
        OpenStruct.new(prompt_id: nil)
      )

      result = instance.execute(tool_call)

      json = json_object(result)
      expect(json.error).to eq 'CamelChat::CamelChatError'
      expect(json.message).to include('Failed to generate image: failed to trigger ComfyUI')
      expect(described_class.summary_template(result:)).to\
        include('Failed to generate image:')
    end

    it 'rescues generic exceptions' do
      expect(CC::CAMEL::CHAT::TOOLS::IMAGE_GENERATOR).to receive(:URL?).
        and_return(service_url)
      expect(instance).to receive(:post_url).and_raise(StandardError, 'Network crash')

      result = instance.execute(tool_call)

      json = json_object(result)
      expect(json.error).to eq 'StandardError'
      expect(json.message).to include('Network crash')
      expect(described_class.summary_template(result:)).to\
        include('Failed to generate image:')
    end

    it 'sets the seed in the workflow payload' do
      const_conf_as(
        'CC::CAMEL::CHAT::TOOLS::IMAGE_GENERATOR::WORKFLOW' => {
          '1.2'  => { 'inputs' => { 'text'  => 'before ' } },
          '57:3' => { 'inputs' => { 'seed'  => 0, 'steps' => 8 } }
        },
        'CC::CAMEL::CHAT::TOOLS::IMAGE_GENERATOR::PROMPT_NODE_ID' => '1.2'
      )
      arguments.seed = 23

      expect(CC::CAMEL::CHAT::TOOLS::IMAGE_GENERATOR).to receive(:URL?).
        and_return(service_url)
      expect(instance).to receive(:post_url) do |_url, payload|
        expect(payload[:prompt]['57:3']['inputs']['seed']).to eq 23
        expect(payload[:prompt]['57:3']['inputs']['steps']).to eq 8
        OpenStruct.new(prompt_id: '12345')
      end
      expect(instance).to receive(:poll_for_image).and_return('seeded.png')

      result = instance.execute(tool_call)
      json = json_object(result)
      expect(json.status).to eq 'success'
    end
  end

  it 'can be converted to hash' do
    expect(described_class.new(chat).to_hash).to be_a Hash
  end
end
