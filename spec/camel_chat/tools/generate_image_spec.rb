describe CamelChat::Tools::GenerateImage do
  let :chat do
    CamelChat::Chat.new(argv: chat_default_config)
  end

  connect_to_engine

  let(:z_image_workflow) do
      JSON.parse(<<~EOT)
        {"9":{"inputs":{"filename_prefix":"z-image-turbo","images":["57:8",0]},"class_type":"SaveImage","_meta":{"title":"Save Image","cnr_id":"comfy-core","ver":"0.3.64"}},"57:30":{"inputs":{"clip_name":"qwen_3_4b.safetensors","type":"lumina2","device":"default"},"class_type":"CLIPLoader","_meta":{"title":"Load CLIP","cnr_id":"comfy-core","ver":"0.3.73"}},"57:29":{"inputs":{"vae_name":"ae.safetensors"},"class_type":"VAELoader","_meta":{"title":"Load VAE","cnr_id":"comfy-core","ver":"0.3.73"}},"57:33":{"inputs":{"conditioning":["57:27",0]},"class_type":"ConditioningZeroOut","_meta":{"title":"Conditioning Zero Out","cnr_id":"comfy-core","ver":"0.3.73"}},"57:8":{"inputs":{"samples":["57:3",0],"vae":["57:29",0]},"class_type":"VAEDecode","_meta":{"title":"VAE Decode","cnr_id":"comfy-core","ver":"0.3.64"}},"57:28":{"inputs":{"unet_name":"z_image_turbo_bf16.safetensors","weight_dtype":"default"},"class_type":"UNETLoader","_meta":{"title":"Load Diffusion Model","cnr_id":"comfy-core","ver":"0.3.73"}},"57:27":{"inputs":{"text":"TODO THE IMAGE PROMPT","clip":["57:30",0]},"class_type":"CLIPTextEncode","_meta":{"title":"Enter Prompt Text","cnr_id":"comfy-core","ver":"0.3.73"}},"57:13":{"inputs":{"width":1024,"height":1024,"batch_size":1},"class_type":"EmptySD3LatentImage","_meta":{"title":"EmptySD3LatentImage","cnr_id":"comfy-core","ver":"0.3.64"}},"57:11":{"inputs":{"shift":3,"sampling":"flow","model":["57:28",0]},"class_type":"ModelSamplingAuraFlow","_meta":{"title":"ModelSamplingAuraFlow","cnr_id":"comfy-core","ver":"0.3.64"}},"57:3":{"inputs":{"seed":5301520335022,"steps":8,"cfg":1,"sampler_name":"res_multistep","scheduler":"simple","denoise":1,"model":["57:11",0],"positive":["57:27",0],"negative":["57:33",0],"latent_image":["57:13",0]},"class_type":"KSampler","_meta":{"title":"KSampler","cnr_id":"comfy-core","ver":"0.3.64"}}}
    EOT
  end

  before do
    const_conf_as(
      'CC::CAMEL::CHAT::TOOLS::IMAGE_GENERATOR::WORKFLOW'   => z_image_workflow,
      'CC::CAMEL::CHAT::TOOLS::IMAGE_GENERATOR::PROMPT_KEY' => 'text'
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
      filename_prefix: 'fluffy-cyber',
      seed: 42
    )
  end

  let :tool_call do
    double(
      'ToolCall',
      function: double(
        name: 'generate_image',
        arguments:
      )
    )
  end

  context 'when executing' do
    let(:instance) { described_class.new(chat) }

    it 'injects prompt, filename_prefix, and seed into workflow' do
      arguments.seed = 42
      expect(CC::CAMEL::CHAT::TOOLS::IMAGE_GENERATOR).to receive(:URL?).
        and_return(service_url)
      expect(instance).to receive(:post_url) do |_url, payload|
        prompt = payload[:prompt]

        expect(prompt.dig('57:27', 'inputs', 'text')).to \
          eq 'A fluffy white kitten in a cyberpunk city'
        # sibling clip ref untouched
        expect(prompt.dig('57:27', 'inputs', 'clip')).to \
          eq ['57:30', 0]

        expect(prompt.dig('9', 'inputs', 'filename_prefix')).to \
          eq 'fluffy-cyber'
        # sibling images ref untouched
        expect(prompt.dig('9', 'inputs', 'images')).to \
          eq ['57:8', 0]

        expect(prompt.dig('57:3', 'inputs', 'seed')).to eq 42
        # sibling KSampler inputs untouched
        expect(prompt.dig('57:3', 'inputs', 'steps')).to eq 8
        expect(prompt.dig('57:3', 'inputs', 'cfg')).to eq 1
        expect(prompt.dig('57:3', 'inputs', 'sampler_name')).to \
          eq 'res_multistep'

        # unrelated nodes untouched
        expect(prompt.dig('57:28', 'inputs', 'unet_name')).to \
          eq 'z_image_turbo_bf16.safetensors'
        expect(prompt.dig('57:11', 'inputs', 'shift')).to eq 3
        OpenStruct.new(prompt_id: '12345')
      end
      expect(instance).to receive(:poll_for_image)
        .and_return({ filename: 'kitten.png', refined_prompt: nil })

      result = instance.execute(tool_call)
      json = json_object(result)
      expect(json.status).to eq 'success'
      expect(json.seed).to eq 42
    end

    it 'generates a random seed when none is provided' do
      arguments.seed = nil
      expect(CC::CAMEL::CHAT::TOOLS::IMAGE_GENERATOR).to receive(:URL?).
        and_return(service_url)
      expect(instance).to receive(:post_url) do |_url, payload|
        seed = payload[:prompt].dig('57:3', 'inputs', 'seed')
        expect(seed).to be_a(Integer)
        expect(seed).to be >= 0
        expect(seed).to be < (1 << 53)
        OpenStruct.new(prompt_id: '12345')
      end
      expect(instance).to receive(:poll_for_image)
        .and_return({ filename: 'kitten.png', refined_prompt: nil })

      result = instance.execute(tool_call)
      json = json_object(result)
      expect(json.status).to eq 'success'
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
      expect(CC::CAMEL::CHAT::TOOLS::IMAGE_GENERATOR).
        to receive(:URL?).and_return(nil)

      result = instance.execute(tool_call)
      json = json_object(result)
      expect(json.error).to eq 'CamelChat::ConfigMissingError'
      expect(json.message).
        to include('Require env var')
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
      expect(json.message).
        to include('Failed to generate image: failed to trigger ComfyUI')
      expect(described_class.summary_template(result:)).to\
        include('Failed to generate image:')
    end

    it 'rescues generic exceptions' do
      expect(CC::CAMEL::CHAT::TOOLS::IMAGE_GENERATOR).to receive(:URL?).
        and_return(service_url)
      expect(instance).to receive(:post_url).
        and_raise(StandardError, 'Network crash')

      result = instance.execute(tool_call)
      json = json_object(result)
      expect(json.error).to eq 'StandardError'
      expect(json.message).to include('Network crash')
      expect(described_class.summary_template(result:)).to\
        include('Failed to generate image:')
    end
  end

  it 'can be converted to hash' do
    expect(described_class.new(chat).to_hash).to be_a Hash
  end
end
