# Provides functionality to generate an image using a locally hosted ComfyUI server.
# The class registers itself as a tool and implements the asynchronous
# prompt-to-image pipeline: /prompt -> /history -> /view.
class CamelChat::Tools::GenerateImage
  include CamelChat::Tools::Concern

  # Register the tool name for the tool-calling system.
  #
  # @return [String] the unique identifier for this tool
  def self.register_name = 'generate_image'

  # The tool method creates and returns a tool definition for generating an image.
  #
  # @return [Camel::Tool] a tool definition for image generation
  def tool
    Tool.new(
      type: 'function',
      function: Tool::Function.new(
        name:,
        description: <<~EOT,
          Image generator – Generates an image using a local ComfyUI server
          based on a text prompt. Returns a URL to the generated image.
        EOT
        parameters: Tool::Function::Parameters.new(
          type: 'object',
          properties: {
            prompt: {
              type: 'string',
              description: 'The descriptive text prompt for the image generation'
            },
            filename_prefix: {
              type: 'string',
              description: 'Optional prefix for the generated image filename'
            },
            seed: {
              type: 'integer',
              description: 'Optional seed value for the generated image (defaults to random)'
            },
            refine: {
              type: 'boolean',
              description: 'Enable LLM prompt refinement, if available (default false)'
            }
          },
          required: ['prompt']
        )
      )
    )
  end

  # Executes the image generation process.
  #
  # @param tool_call [Object] the tool call object containing the prompt
  # @param opts [Hash] additional options
  #
  # @return [String] a JSON string containing either the success URL or an error message
  def execute(tool_call, **opts)
    args   = tool_call.function.arguments
    prompt = args.prompt.full? or raise CamelChat::ToolFunctionArgumentError,
      'require prompt argument for image generation'
    prefix = args.filename_prefix.full? || 'comfy-ui-image'
    seed   = args.seed.full?
    refine = args.refine == true

    refined_status = refine ? 'requested' : 'disabled'

    # 1. Prepare the workflow
    #
    service_url = CC::CAMEL::CHAT::TOOLS::IMAGE_GENERATOR::URL? or
      raise CamelChat::ConfigMissingError,
        'Require env var %s configuration for ComfyUI' %
          CC::CAMEL::CHAT::TOOLS::IMAGE_GENERATOR::URL!.env_var_name
    workflow = CC::CAMEL::CHAT::TOOLS::IMAGE_GENERATOR::WORKFLOW.dup
    workflow.full? or raise CamelChat::CamelChatError, 'ComfyUI workflow is missing'

    set_prompt_text = -> key, idx, par {
      key == '_meta' and par.dig(key, 'title') == 'Enter Prompt Text' and
        par['inputs']&.[]=(CC::CAMEL::CHAT::TOOLS::IMAGE_GENERATOR::PROMPT_KEY, prompt)
    }
    workflow.deep_transform value: set_prompt_text

    set_filename_prefix = -> key, idx, par {
      key == '_meta' and par.dig(key, 'title') == 'Save Image' and
        par['inputs']&.[]=('filename_prefix', prefix)
    }
    workflow.deep_transform value: set_filename_prefix

    seed ||= rand(1 << 53)
    set_seed_value = -> key, idx, par { key == 'seed' and par[key] = seed }
    workflow.deep_transform value: set_seed_value

    set_refine_value = ->(key, _idx, par) {
      if key == '_meta' && par.dig(key, 'title') == 'Boolean (Refine Prompt?)'
        par['inputs']&.[]=('value', refine)
        refined_status = 'performed' if refine
      end
    }
    workflow.deep_transform value: set_refine_value

    # 2. Trigger generation
    url       = URI(service_url.to_s + '/api/prompt')
    payload   = { prompt: workflow }
    started   = Time.now
    prompt_id = post_url(url, payload).prompt_id

    prompt_id.nil? and raise CamelChat::CamelChatError,
      "failed to trigger ComfyUI with #{prompt_id}"

    # 3. Poll for completion
    result = poll_for_image(service_url, prompt_id)

    result.nil? and raise CamelChat::CamelChatError,
       'Image generation took too long or failed'

    filename, refined_prompt = result.values_at(:filename, :refined_prompt)

    # 4. Construct the final view URL
    # Example: http://host:port/api/view?filename=...&subfolder=&type=output&rand=...
    view_url       = URI(service_url.to_s + '/api/view')
    view_url.query = URI.encode_www_form(
      filename:, subfolder: '', type: 'output', rand:
    )

    chat.links << view_url.to_s

    message = "Image successfully generated! The user can view it here,"\
      " give this URL to the user: #{view_url}"
    {
      status:         'success',
      message:        ,
      url:            view_url,
      prompt:         ,
      refined_prompt: ,
      refined_status: ,
      seed:           ,
      duration:       Tins::Duration.new(Time.now - started).to_human(style: :abbrev),
    }.compact.to_json
  rescue => e
    chat.log(:error, e, data: { tool: name, prompt: })
    {
      error:    e.class,
      message: "Failed to generate image: #{e.message}",
      prompt:   ,
    }.to_json
  end

  private

  # Sends a POST request to the specified URL with a JSON payload.
  #
  # @param url [URI] the target URL
  # @param payload [Hash] the data to be sent as JSON
  # @param chat [CamelChat::Chat] the chat instance (for HTTP middleware)
  # @return [JSON::GenericObject] the parsed JSON response
  def post_url(url, payload)
    response = chat.request_url_response(:post, url,
      body:    JSON.dump(payload),
      headers: { 'Content-Type' => 'application/json' },
      expects: 200
    )
    JSON.parse(response.body, object_class: JSON::GenericObject)
  end

  # Sends a GET request to the specified URL.
  #
  # @param url [URI] the target URL
  # @param chat [CamelChat::Chat] the chat instance (for HTTP middleware)
  # @return [JSON::GenericObject] the parsed JSON response
  def get_url(url)
    response = chat.request_url_response(:get, url,
      headers: { 'Accept' => 'application/json' },
      expects: 200
    )
    JSON.parse(response.body, object_class: JSON::GenericObject)
  end

  # Polls the ComfyUI history endpoint until the image is generated
  # or timeout is reached.
  #
  # @param service_url [URI] the base URL of the ComfyUI server
  # @param prompt_id [String] the ID of the prompt to track
  # @return [Hash, nil] `{:filename, :refined_prompt}` or nil if it
  #   timed out. `refined_prompt` is nil when the workflow has no
  #   text-preview node.
  def poll_for_image(service_url, prompt_id)
    history_url    = URI(service_url.to_s + '/api/history/%s' % prompt_id)
    filename       = nil
    refined_prompt = nil

    attempts = tool_config.timeout_attempts? || 20
    sleep    = -(tool_config.timeout_duration? || 60)

    attempt attempts:, sleep:, exception_class: nil do
      response       = get_url(history_url)
      output_data    = response[prompt_id]
      outputs        = output_data&.outputs
      filename       = outputs&.each_pair&.find { |_k, v| v.images }&.last&.images&.first&.filename
      refined_prompt = outputs&.each_pair&.find { |_k, v| v.text }&.last&.text&.first
      filename ? true : false
    end

    filename.full? { { filename:, refined_prompt: } }
  end

  self
end.register
