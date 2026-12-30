# A module that provides functionality for managing models, including
# checking model availability and verifying model presence.
#
# This module encapsulates the logic for interacting with the model
# registry, ensuring that required models are available before attempting
# to use them in chat sessions. Models must be pre-staged in the server's
# model list (e.g. llama-swap.yml); there is no pull or download step.
#
# @example Checking if a model is present
#   chat.model_present?('qwen3.5-4b-q4', engine:)
#
# @example Ensuring a model is available
#   chat.ensure_model_present('phi3', engine:)
module CamelChat::ModelHandling

  # A simple data structure representing metadata about a model.
  #
  # @attr_reader id [String] the wire identifier used to configure the model
  #   and interact with the engine API
  # @attr_reader name [String] the human-readable display name of the model
  # @attr_reader capabilities [Array<String>] the capabilities supported by the model
  # @attr_reader thinking [Array<String>] the reasoning-effort levels
  #   the model supports (e.g. `["low", "medium", "xhigh"]`), derived from
  #   `/props` `reasoning_effort_levels`, or `[]` when unavailable
  # @attr_reader chat_template_caps [Object, nil] the llama.cpp chat template
  #   capabilities from `/props` (`supports_tools`,
  #   `supports_reasoning_effort`, etc.)
  # @attr_reader modalities [Array<String>] the input modalities the model
  #   accepts, derived from `/props` `modalities` flags
  #   (e.g. `["vision", "video"]`), or `[]` when none
  # @attr_reader context_length [Integer, nil] the model's context window
  #   in tokens, sniffed from the `/v1/models` element on first sight
  class ModelMetadata < Struct.new(
    :id, :name, :capabilities, :thinking, :chat_template_caps,
    :modalities, :context_length
  )
    # Checks if the given capability is included in the object's capabilities.
    #
    # @param capability [String] the capability to check for
    # @return [true, false] true if the capability is present, false otherwise
    def can?(capability)
      Array(capabilities).member?(capability.to_s) ||
        Array(modalities).member?(capability.to_s)
    end
  end

  # Retrieves the stored model options from the database for a given model name.
  #
  # @param model_name [String] the name of the model to look up
  # @return [Hash] the model options as a hash with symbolized keys
  def get_stored_model_options(model_name, profile: nil)
    profile ||= 'default'
    models::ModelOptions.where(model_name:, profile:).first&.options.
      to_h.symbolize_keys_recursive
  end

  private

  # Checks if model options exist in the database for the given model name.
  #
  # @param model_name [String] the name of the model to check
  # @return [CamelChat::Database::Models::ModelOptions, nil] the model options record or nil
  def stored_model_options_exist?(model_name, profile: nil)
    profile ||= 'default'
    models::ModelOptions.where(model_name:, profile:).first
  end

  # Retrieves the model options currently associated with the active session.
  #
  # @return [Hash] the session model options as a hash with symbolized keys
  def get_session_model_options
    session.model_options.to_h.symbolize_keys_recursive
  end

  # Retrieves the default model options from the application configuration.
  #
  # @return [Hash] the default model options as a hash
  def get_default_model_options
    config.model.options.to_h
  end

  # Computes the current model options as an `Camel::Options` object.
  #
  # @return [Camel::Options] the current model options object
  def model_options
    Camel::Options[session.model_options.to_h.symbolize_keys_recursive]
  end

  # Fills in missing keys in a model options hash using the attributes of `Camel::Options`.
  #
  # @param model_options [Hash] the hash containing the available model options
  # @return [Camel::Options] an `Camel::Options` object containing all required keys
  def fill_up_model_options(model_options)
    Camel::Options.attributes.each_with_object(model_options) do |name, mo|
      mo[name] = model_options[name]
    end
    model_options
  end

  # Stores or updates model options in the database for a specific model.
  #
  # @param model_name [String] the name of the model to target
  # @param model_options [Hash, Camel::Options] the options to persist
  # @return [Hash] the updated model options hash
  def store_model_options(model_name, model_options, profile: nil)
    profile ||= 'default'
    options   = model_options.to_h.symbolize_keys_recursive.compact
    mo        = nil
    if mo = stored_model_options_exist?(model_name, profile:)
      mo.update(options:)
    else
      mo = models::ModelOptions.create(model_name:, options:, profile:)
    end
    mo.options
  end

  # The edit_model_options method retrieves the current options for the
  # specified model, presents them to the user for editing, and returns a new
  # Camel::Options instance based on the edited configuration.
  #
  # @param model_name [String] the name of the model whose options are to be
  #   edited, defaults to @model.
  def edit_model_options(model_name = nil, profile: nil)
    model_name         ||= @model
    profile            ||= 'default'
    model_options        = get_stored_model_options(model_name, profile:)
    model_options        = fill_up_model_options(model_options)
    model_options_json   = edit_text(JSON.pretty_generate(model_options))
    model_options        = JSON.load(model_options_json)
    store_model_options(model_name, model_options, profile:)
  rescue JSON::ParserError => e
    log(
      :error,
      "Model handling error",
      data: { method: __method__, error_class: e.class, error_message: e.message },
      warn: true
    )
  end

  # Opens the model metadata record for the given model in $EDITOR.
  # The user can adjust capabilities, modalities, thinking levels,
  # display name, and context length. The record is loaded from the
  # database, so non-active models (e.g. embedding models) can be edited
  # even when they are not loaded on the live engine. With `-r`, the
  # record is re-synced from the live engine before editing.
  #
  # @param model_name [String, nil] the model to edit (default: @model)
  # @param refresh [Boolean] re-query the server before editing
  def edit_model_metadata(model_name = nil, refresh: false)
    model_name ||= @model
    return unless model_name

    record   = models::Model.where(engine_id: model_name).first
    model_data = engine&.models&.data&.find { _1.id == model_name }

    # Seed from the engine if we know this model but have no record yet.
    record = upsert_model_record(model_data, engine:) if model_data

    unless record
      feedback("Model #{model_name.inspect} has no known record.",
               type: :warn, timeout: 3)
      return
    end

    if refresh && model_data && engine
      capabilities, thinking, modalities =
        engine_model_capabilities(model_data, engine:)
      record.update(
        capabilities:, thinking:, modalities:,
        context_length: CamelChat::ContextWindowSniffer.sniff(model_data)
      )
      feedback(
        "Re-synced #{record.engine_id} from engine.", type: :info, timeout: 3
      )
    end

    payload = {
      name:           record.name,
      capabilities:   record.capabilities,
      modalities:     record.modalities,
      thinking:       record.thinking,
      context_length: record.context_length
    }

    edited = edit_text(JSON.pretty_generate(payload))
    return unless edited

    begin
      data   = JSON.load(edited, symbolize_names: true)
      record.name = data[:name] if data.key?(:name)
      record.capabilities = data[:capabilities] if data.key?(:capabilities)
      record.modalities   = data[:modalities] if data.key?(:modalities)
      record.thinking     = data[:thinking] if data.key?(:thinking)
      record.context_length = data[:context_length] if data.key?(:context_length)
      record.save
    rescue JSON::ParserError => e
      log(:error, 'Model metadata edit: invalid JSON',
          data: { error_message: e.message })
      feedback("Invalid JSON: #{e.message}", type: :warn, timeout: 3)
      return
    end

    # Refresh in-memory metadata if this is the active model
    model_name == @model and @model_metadata = record.to_metadata
    log(:info, "Model metadata edited", data: { model: model_name })
    nil
  end

  # Chooses a model to edit from the database records. Every model ever seen
  # is persisted there, so embedding and other non-active models are
  # selectable even when they are not loaded on the live engine.
  #
  # @param cli_model [String] a model id, a `?regex` selector, or empty
  # @return [String, nil] the chosen engine_id, or nil on cancel
  def choose_editable_model(cli_model = '')
    records = models::Model.order(:engine_id).all
    if cli_model =~ /\A\?(.*)\z/
      pattern = Regexp.new($1)
      records = records.select { _1.engine_id =~ pattern }
    elsif cli_model != ''
      records = records.select { _1.engine_id == cli_model }
    end
    return if records.empty?
    return records.first.engine_id if records.size == 1
    entries = records.map { |r|
      struct = Struct.new(:id, :name, :url).new(r.engine_id, r.name, r.engine_url_prefix)
      model_with_favourite(struct, favourited: false)
    }
    choose_entry(entries, prompt: 'Which model record shall we edit? %s')&.value
  end

  # Displays the stored metadata record for the given model.
  # Reads from the database, so non-active models are inspectable.
  #
  # @param model_name [String, nil] the model to inspect (default: @model)
  def show_model_metadata(model_name = nil)
    model_name ||= @model
    return unless model_name

    record = models::Model.where(engine_id: model_name).first
    unless record
      feedback("Model #{model_name.inspect} has no known record.",
               type: :warn, timeout: 3)
      return
    end

    payload = {
      engine_id:      record.engine_id,
      name:           record.name || record.engine_id,
      engine_url:     record.engine_url_prefix,
      capabilities:   record.capabilities,
      modalities:     record.modalities,
      thinking:       record.thinking,
      context_length: record.context_length.full? { format_tokens(_1) } || 'n/a',
      created_at:     record.created_at&.iso8601,
      updated_at:     record.updated_at&.iso8601
    }

    feedback magenta { "🧠 Model record: #{payload[:name]}" }
    feedback kramdown_ansi_parse('---')
    payload.each do |key, value|
      next if value.nil? || value == []
      label = key.to_s.tr('_', ' ').upcase.ljust(16)
      feedback "  #{yellow { label }} #{value}"
    end
    feedback kramdown_ansi_parse('---')
    nil
  end

  # Presents the current session's model options to the user for editing.
  #
  # @return [self] the instance of the module
  def edit_session_model_options
    model_options        = get_session_model_options
    model_options        = fill_up_model_options(model_options)
    model_options_json   = edit_text(JSON.pretty_generate(model_options))
    model_options        = (JSON.load(model_options_json).full? || {}).compact
    session.update(model_options:)
    self
  rescue JSON::ParserError => e
    log(
      :error,
      "Model handling error",
      data: { method: __method__, error_class: e.class, error_message: e.message },
      warn: true
    )
  end

  # This method retrieves the options stored for the current session and
  # updates the active model options to match, ensuring the model behavior
  # aligns with the session's specific configuration.
  #
  # @param model_name [String, nil] the model to use; defaults to @model
  # @param profile [String, nil] the profile context for model options
  def copy_model_options_from_session(model_name = nil, profile: nil)
    profile       ||= 'default'
    model_name      ||= @model
    model_options   = get_session_model_options
    store_model_options(model_name, model_options, profile:)
    feedback(
      "Model options #{italic{profile}} for #{bold{model_name}} "\
      "were copied from session model options.",
      type: :info
    )
  end

  # Resets the session's model options to match the stored defaults for the
  # specified model.
  #
  # @param model_name [String, nil] the model to use; defaults to @model
  # @param profile [String, nil] the profile context for model options
  def copy_model_options_to_session(model_name = nil, profile: nil)
    profile              ||= 'default'
    model_name             ||= @model
    stored_model_options   = get_stored_model_options(model_name, profile:)
    session.update(model_options: stored_model_options)
    feedback(
      "Model options #{italic{profile}} of #{bold{model_name}} "\
      "were copied to session model options.",
      type: :info
    )
  end

  # Interactively copies model options from a source model/profile to the
  # current model/profile. Displays a side-by-side comparison if the
  # destination profile already exists and prompts for override confirmation.
  #
  # @param model [String] the destination model for the copied options
  def copy_model_options_profile(model)
    src_model   = choose_model('', model)
    src_profile = choose_profile_for_model(src_model) || 'default'
    dst_model   = model
    dst_profile = choose_profile_for_model(dst_model, allow_new: true, suggest: src_profile)

    src_opts = get_stored_model_options(src_model, profile: src_profile).full? or return

    dst_opts = get_stored_model_options(dst_model, profile: dst_profile)
    if dst_opts.present?
      feedback(<<~EOT, type: :info)
        Profile #{italic{dst_profile}} already exists for #{bold{dst_model}}.

        📥 Source (#{src_model}/#{src_profile}):
        #{JSON.pretty_generate(src_opts)}

        📤 Destination (#{dst_model}/#{dst_profile}):
        #{JSON.pretty_generate(dst_opts)}

      EOT

      unless confirm?(prompt: "Override existing profile? (y/n) ", yes: /\Ay/i)
        feedback("Denied.", type: :denied)
        return
      end
    end

    store_model_options(dst_model, src_opts, profile: dst_profile)
    feedback("Copied options from #{italic{src_model}}/#{italic{src_profile}} " \
      "to #{bold{dst_model}}/#{italic{dst_profile}}.", type: :success)
  end

  # Interactively deletes a stored model options profile.
  #
  # If the deleted profile is the default one, it is replaced with an empty
  # options hash `{}` to ensure the model always has a valid default profile.
  #
  # @param model [String] the model whose profile should be deleted
  def delete_model_options_profile(model)
    profile = choose_profile_for_model(model) or return

    if confirm?(prompt: "🔔 Really delete profile #{bold{profile}} for #{bold{model}}? (y/n) ", yes: /\Ay/i)
      if profile == 'default'
        store_model_options(model, {}, profile:)
        feedback("Default profile #{italic{profile}} for #{bold{model}} has been reset to empty options.", type: :info)
      else
        models::ModelOptions.where(model_name: model, profile:).destroy
        feedback("Profile #{italic{profile}} for #{bold{model}} deleted.", type: :info)
      end
      log(:info, "Model options profile deleted", data: { model:, profile: })
    else
      feedback("Denied.", type: :denied)
    end
  end

  # Presents an interactive list of stored configuration profiles for the
  # specified model and prompts the user to select one.
  #
  # If only one profile exists for the model, it is returned immediately without
  # prompting. If the user cancels the selection or chooses `[EXIT]`, `nil` is
  # returned.
  #
  # @param model_name [String] the name of the model whose profiles are to be listed
  # @return [String, nil] the selected profile name, or `nil` if none was chosen
  def choose_profile_for_model(model_name, allow_new: false, suggest: nil)
    profiles = models::ModelOptions.where(model_name:).order(:profile).map(&:profile)

    if allow_new
      profiles.unshift(suggest) if suggest && !profiles.member?(suggest)
      profiles = [ '[EXIT]', '[NEW]' ] + profiles
    else
      profiles.unshift(suggest) if suggest && !profiles.member?(suggest)
      profiles.size < 2 and return profiles.first
      profiles = [ '[EXIT]' ] + profiles
    end

    case chosen = choose_entry(profiles, prompt: "Choose profile for #{bold{model_name}}: %s")
    when '[EXIT]', nil
      feedback("Cancelled.", type: :cancel)
      return
    when '[NEW]'
      name = switch_history(:profile_name) do
        ask?(prompt: 'Enter new profile name: ')
      end or return
      if models::ModelOptions.where(model_name:, profile: name).present?
        feedback("Profile #{name.inspect} already exists!", type: :warn)
        return
      end
      name
    else
      chosen
    end
  end

  # Exports all stored model options for every model to a JSON file.
  #
  # The resulting JSON structure is:
  #   [
  #     { "model_name": "…", "profiles": [ { "profile": "…", "options": {…} } ] },
  #     …
  #   ]
  #
  # @return [Pathname, nil] the path of the written file, or nil if cancelled
  def export_model_options
    model_names = models::ModelOptions.distinct.map(&:model_name).sort
    unless model_names.any?
      feedback("No model options stored yet!", type: :warn)
      return
    end

    payload = model_names.map do |name|
      { model_name: name,
        profiles: models::ModelOptions.where(model_name: name)
          .order(:profile).map { |m|
            { profile: m.profile, options: m.options.to_h }
          } }
    end

    filename = determine_valid_output_filename('to export model options to') or return
    filename.write(JSON.pretty_generate(payload))
    total = model_names.sum { |n|
      models::ModelOptions.where(model_name: n).count
    }
    log(:info, "Model options exported",
        data: { models: model_names, dest: filename.to_s })
    feedback("#{model_names.size} model(s), #{total} profile(s) " \
      "exported to #{filename.to_path.inspect}.", type: :success)
    filename
  end

  # Imports model options from a JSON file into the database.
  #
  # The JSON file must be an array of entries:
  #   [ { "model_name": "…", "profiles": [ … ] }, … ]
  #
  # If multiple models are present, the user selects which to import.
  # For each profile, if an existing record has different options, both
  # are displayed side-by-side and the user decides per-profile.
  #
  # @param filename [String, Pathname] the path to the JSON file to import
  # @return [Boolean, nil] true on success, nil if cancelled
  def import_model_options(filename)
    filename = Pathname.new(filename)
    data     = JSON.parse(filename.read)
    unless data.is_a?(Array) && data.all? { |d| d['model_name'] }
      feedback("Invalid format: expected array of { 'model_name', 'profiles' }!", type: :warn)
      return
    end

    # Let user pick models if more than one
    if data.size > 1
      names  = data.map { |d| d['model_name'] }
      chosen = choose_multi(
        %w[ [ALL] [NONE] ] + names,
        all:    '[ALL]',
        none:   '[NONE]',
        prompt: 'Which model(s) to import? %s [Tab=toggle, Enter=apply, C-c=abort]'
      ) or return feedback('Cancelled.', type: :cancel)
      return feedback('Cancelled.', type: :cancel) if chosen.empty?
      selected = data.select { |d| chosen.include?(d['model_name']) }
    else
      selected = data
    end

    imported = 0
    selected.each do |entry|
      model_name = entry['model_name']
      profiles   = Array(entry['profiles'])
      feedback "\n📦 #{bold{model_name}} (#{profiles.size} profile(s))"

      profiles.each do |profile_data|
        profile = profile_data['profile'] || 'default'
        options = profile_data['options'] || {}

        existing = stored_model_options_exist?(model_name, profile:)
        if existing
          current  = existing.options.to_h.symbolize_keys_recursive
          incoming = options.to_h.symbolize_keys_recursive
          if current == incoming
            feedback "   • #{italic{profile}}: identical, skipping."
            next
          end
          cur = JSON.pretty_generate(current).gsub(/^/m, '     ')
          inc = JSON.pretty_generate(incoming).gsub(/^/m, '     ')
          feedback <<~EOT
             • #{italic{profile}}: differs!

               📤 Current:
             #{cur}

               📥 Incoming:
             #{inc}

          EOT
          unless confirm?(prompt: "\u26A0 Overwrite? (y/n) ", yes: /\Ay/i)
            feedback "  Skipped."
            next
          end
        end

        store_model_options(model_name, options, profile:)
        imported += 1
        feedback "   • #{italic{profile}}: ✅"
      end
    end

    log(:info, "Model options imported",
        data: { models: selected.map { |e| e['model_name'] },
                imported:, source: filename.to_s })
    feedback("\nImported #{imported} profile(s) " \
      "from #{filename.to_path.inspect}.", type: :success)
    true
  end


  # The model_present? method checks if the specified model is
  # available.
  #
  # @param model [ String ] the name of the model
  # @param engine [Camel::Client] the client to query for model presence
  #
  # @return [ ModelMetadata, NilClass ] if the model is present,
  #   nil otherwise
  def model_present?(model, engine:)
    id         = model.full? or return
    models     = engine&.models&.data.full? or return
    model_data = models.find { _1.id == id } or return
    record     = upsert_model_record(model_data, engine:)
    record.to_metadata
  rescue Camel::Errors::NotFoundError, Camel::Errors::BadRequestError
    nil
  end

  # Returns the persisted metadata record for the model, creating and
  # seeding it on first sight. An existing record is returned as-is so that
  # manual edits via `/model edit` survive across turns and restarts — only
  # a blank display name is backfilled if the endpoint now provides one.
  #
  # @param model_data [Object] the `/v1/models` element (has `#id`, `#name`,
  #   `#capabilities`, `#context_length`)
  # @param engine [Camel::Client] the client to enrich from `/props`
  # @return [CamelChat::Database::Models::Model] the saved record
  def upsert_model_record(model_data, engine:)
    engine_url_prefix = engine_url_prefix(engine.base_url)
    if record = models::Model.where(engine_id: model_data.id).first
      record.update(name: model_data.name) if model_data.name && !record.name
      record.update(engine_url_prefix:) if engine_url_prefix && !record.engine_url_prefix
      return record
    end

    capabilities, thinking, modalities =
      engine_model_capabilities(model_data, engine:)
    record = models::Model.create(
      engine_id:         model_data.id,
      name:              model_data.name || model_data.id,
      engine_url_prefix: engine_url_prefix,
      capabilities:      ,
      modalities:        ,
      thinking:          ,
      context_length:    CamelChat::ContextWindowSniffer.sniff(model_data)
    )
    log(:info, "Model record seeded for #{record.engine_id}",
        data: { capabilities:, modalities:, thinking: })
    record
  end

  # Reduces an engine base URL to a stable, credential-free origin hint:
  # query params (e.g. `ssl_verify_peer`) and userinfo (basic-auth
  # `user:pass@`) are stripped, leaving e.g. `http://host:9292/v1`.
  # Operates on a dup so the client's own URI is never mutated.
  #
  # @param base_url [URI] the engine client's base URL
  # @return [String] the sanitized URL prefix
  def engine_url_prefix(base_url)
    base_url.dup.tap do |u|
      u.query    = nil
      u.user     = nil
      u.password = nil
    end.to_s
  end

  # Derives +[capabilities, thinking, modalities]+ for a model from the live
  # engine. The `/v1/models` element supplies the OpenAI capability flags;
  # `/props` (llama.cpp / llama-swap only) enriches thinking levels and
  # modalities. A vanilla OpenAI endpoint whose `/props` 404s still yields
  # tools + vision from the element alone.
  #
  # Thinking support is detected from two sources, first one wins:
  #   1. `/props` `reasoning_effort_levels` (runtime, loaded model).
  #   2. `capabilities.thinking.supported` from the `/v1/models` element
  #      (catalog, works for unloaded models). Effort tiers are read from
  #      `capabilities.effort.<tier>.supported`; when absent, a binary
  #      `[enabled, disabled]` pair is seeded.
  #
  # @param model_data [Object] the `/v1/models` element
  # @param engine [Camel::Client] the client
  # @return [Array<Array<String>>] +[capabilities, thinking, modalities]+
  def engine_model_capabilities(model_data, engine:)
    caps_hash = model_data.capabilities
    capabilities = ['completion']

    props = engine.show(model: model_data.id)
    caps = props.chat_template_caps

    if caps_hash&.function_calling || caps&.supports_tools
      capabilities << 'tools'
    end

    thinking = []
    if caps&.supports_reasoning_effort
      thinking = Array(caps.reasoning_effort_levels)
      capabilities << 'thinking'
    elsif caps_hash&.thinking&.supported
      thinking = caps_hash.effort&.supported ?
        %w[ low medium high xhigh max ].select {
          caps_hash.effort.public_send(_1)&.supported
        } :
        %w[ enabled disabled ]
      capabilities << 'thinking'
    end

    modalities =
      props.modalities&.each_pair&.select(&:last)&.map(&:first)&.map(&:to_s) || []

    [capabilities, thinking, modalities]
  end

  # The ensure_model_present method verifies that a specified model is
  # available on the server by checking its metadata.
  #
  # Models must be pre-staged in the server's model list (e.g.
  # llama-swap.yml). There is no pull or download step; if the model is not
  # present, an UnknownModelError is raised.
  #
  # @param model [String] the name of the model to ensure is present
  # @param engine [Camel::Client] the client to query
  #
  # @return [ModelMetadata] the metadata for the available model
  # @raise [CamelChat::UnknownModelError] if the model cannot be found
  def ensure_model_present(model, engine:)
    model_metadata = model_present?(model, engine:)
    unless model_metadata
      raise CamelChat::UnknownModelError,
            "unknown model #{model.inspect} — add it to the server config"
    end
    model_metadata
  end

  # Wraps a model's data with its favourite status for display in the UI.
  #
  # Resolves the display name from the model's `name` (falling back to its
  # `id`), decorates it via `prefix_favourite`, and returns a
  # `SearchUI::Wrapper` keyed on the model's `id`.
  #
  # @param model_data [Object] the model data object (responds to `#id` and
  #   `#name`)
  # @option :favourited [Boolean] whether the model is marked as a favourite
  #   (default: false)
  # @return [SearchUI::Wrapper] a wrapper keyed on the model's `id` with the
  #   decorated display string
  def model_with_favourite(model_data, favourited: false)
    id   = model_data.id
    name = model_data.name || id
    url  = model_data.url.full? { ' @' + _1 }
    if id != name
      display = prefix_favourite("#{name} (#{id})#{url}", favourited)
    else
      display = prefix_favourite("#{name}#{url}", favourited)
    end
    SearchUI::Wrapper.new(model_data.id, display:)
  end

  # Ensures the specified model is available locally and synchronizes the
  # session's capability settings with the model's actual supported features.
  #
  # This method performs a lazy-load check: it verifies the model is present
  # and then immediately validates and updates 'thinking' and 'tools' support
  # to prevent invalid API requests.
  #
  # @param model [String] the name of the model to prepare for use
  # @return [CamelChat::ModelHandling::ModelMetadata] the metadata for the
  #   prepared model
  def prepare_model(model)
    @model_metadata = ensure_model_present(model, engine:)
    if think? && !@model_metadata.can?('thinking')
      think_mode.selected = 'disabled'
      log(:warn, "Thinking disabled for #{model}: model does not support it.")
    end

    if tools_support.on? && !@model_metadata.can?('tools')
      tools_support.set false
      log(:warn, "Tools disabled for #{model}: model does not support it.")
    end

    # Bump the session context to the model's actual window when the
    # session still carries the config seed (i.e. the user never set
    # it manually).
    md_ctx = @model_metadata&.context_length
    if md_ctx && md_ctx > session.context_length &&
       session.context_length == config.model.context_length
      log(:info, "Context length bumped #{session.context_length} -> #{md_ctx} for #{model}.")
      session.update(context_length: md_ctx)
    end
  end

  # Reconfigures model options for the current model and profile.
  #
  # Ensures that the session has the appropriate model options by:
  # - Storing default options if none exist for the model/profile combination
  # - Populating blank session options with stored or default values
  # - Prompting to overwrite session options if they diverge from stored defaults
  #   (only when +keep_options+ is false)
  #
  # @param profile [String, nil] The profile context for model options storage
  def reconfigure_model_options(profile:, keep_options:)
    default_model_options = get_default_model_options
    session_model_options = get_session_model_options
    unless stored_model_options_exist?(@model, profile:)
      store_model_options(@model, default_model_options, profile:)
    end
    stored_model_options = get_stored_model_options(@model, profile:)
    if session_model_options.blank?
      if stored_model_options.present?
        session.update(model_options: stored_model_options)
      else
        store_model_options(@model, default_model_options)
        session.update(model_options: default_model_options)
      end
    elsif !keep_options && session_model_options != stored_model_options
      all_profiles = models::ModelOptions.where(model_name: @model).
        order(:profile).all

      matching = all_profiles.any? do |mo|
        mo.options.to_h == session_model_options
      end

      unless matching
        use_pager do |output|
          dump = all_profiles.map do |mo|
            <<~EOT

              📄 #{italic{mo.profile}}:
              #{JSON.pretty_generate(mo.options.to_h)}
            EOT
          end.join
          feedback <<~EOT, output:, type: :warn
            Session model options differ from current profile
            (#{italic{profile}}) and don't match any saved profile!

            📋 Available profiles for #{bold{@model}}:
            #{dump}
          EOT
        end

        if confirm?(prompt: "\n❓ Switch to an existing profile? (y/n) ", yes: /\Ay/i)
          chosen = choose_profile_for_model(@model)
          if chosen
            new_opts = get_stored_model_options(@model, profile: chosen)
            session.update(model_options: new_opts)
            feedback("Switched to profile #{italic{chosen}}.", type: :info)
          end
        end
      end
    end
  end

  # The use_model method selects and sets the model to be used for the chat
  # session.
  #
  # It allows specifying a particular model or defaults to the current model.
  # After selecting, it verifies the model metadata is present. If think? is
  # true and the chosen model does not support thinking, the think mode
  # selector is set to 'disabled'. If tools_support.on? is true and the chosen
  # model does not support tools, tool support is disabled. Returns the
  # metadata for the selected model.
  #
  # @param model [ String, nil ] the model name to use; if omitted, the current
  #   model can be selected
  # @param keep_options [Boolean] if true, session-specific model options are
  #   retained instead of reverting to model defaults.
  #
  # @return [ ModelMetadata ] the metadata for the selected model.
  def use_model(model = nil, keep_options: false, profile: nil)
    profile   ||= 'default'
    old_model   = @model

    if model.blank?
      new_model = choose_model('', old_model)
    else
      new_model = choose_model(model, config.model.id)
    end

    unless model_metadata = model_present?(new_model, engine:)
      feedback(
        "Model #{bold{new_model}} not in server config.",
        type: :warn
      )
      if confirm?(prompt: "🎯[c]hoose another / ⛔️[n]o? %s", yes: /\Ac/i)
        new_model      = choose_model('', old_model)
        model_metadata = model_present?(new_model, engine:)
      end
      unless model_metadata
        feedback("Cancelled.", type: :cancel)
        old_model.full? && model_present?(old_model, engine:) or
          raise CamelChat::UnknownModelError, "no usable model"
        return @model_metadata
      end
    end

    @model, @model_metadata = new_model, model_metadata
    session.update(current_model: @model)

    if old_model != @model
      reconfigure_model_options(profile:, keep_options:)
      if @model_metadata&.can?('thinking')
        unless think_mode_states.include?(session.think_mode)
          default_think_mode = @model_metadata&.thinking&.first || 'disabled'
          default_think_mode = normalize_think_state(default_think_mode)
          think_mode.selected = default_think_mode
        end
      else
        think_mode.selected = 'disabled'
      end
    end

    log(:info, "Model switched", data: { old_model:, new_model: @model, profile: })
    @model_metadata
  end

  # Retrieves a sorted list of all available AI models, enriched with size
  # information and marked as favorites where applicable.
  #
  # This method fetches the list of models from the engine server, sorts them
  # alphabetically by name, and wraps each in a SearchUI::Wrapper for
  # consistent display in the user interface.
  #
  # @return [Array<SearchUI::Wrapper>] a sorted list of available models with
  #   metadata
  def all_models
    favs = all_favourited('model')
    engine.models.data.sort_by(&:id).map { |model_data|
      model_with_favourite(
        model_data,
        favourited: favs[model_data.id]
      )
    }
  end

  # The choose_model method selects a model from the available list based on
  # CLI input or user interaction.
  # It processes the provided CLI model parameter to determine if a regex
  # selector is used, filters the models accordingly, and prompts the user to
  # choose from the filtered list if needed.
  # The method ensures that a model is selected and displays a connection
  # message with the chosen model and base URL.
  #
  # @param cli_model [String] the model name or pattern provided via CLI
  # @param current_model [String] the fallback model if selection fails
  # @return [String] the selected model name
  def choose_model(cli_model, current_model)
    if model_present?(cli_model, engine:)
      return cli_model
    end
    selector = if cli_model =~ /\A\?+(.*)\z/
                 cli_model = ''
                 Regexp.new($1)
               end
    models = all_models
    selector and models = models.select { _1.value =~ selector }
    if models.size == 1
      models.first.value
    elsif cli_model == ''
      choose_entry(
        models,
        prompt: "Which digital oracle shall we consult? %s"
      )&.value || current_model
    else
      cli_model || current_model
    end
  end
end
