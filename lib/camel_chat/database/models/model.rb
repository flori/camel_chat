# Sequel model for persisting per-engine model metadata in the database.
#
# Each record is uniquely identified by its engine-provided model id
# (the wire identifier from `/v1/models`). The metadata is populated
# on first sight of a model and can be enriched via `/props` when
# available, or manually edited via `/model edit`.
#
# This is the client-side source of truth for model capabilities.
# The server is optional enrichment — a vanilla OpenAI-compatible
# endpoint that lacks `/props` still gets a usable metadata record
# from the `/v1/models` response alone.
class CamelChat::Database::Models::Model < Sequel::Model(CamelChat::DB)
  include CamelChat::Database::JSONColumns

  plugin :timestamps, update_on_create: true
  json_column :capabilities, default: []
  json_column :modalities,   default: []
  json_column :thinking,     default: []
  plugin :validation_helpers

  # Validates the model record.
  #
  # Ensures that the `engine_id` is present and unique.
  def validate
    super
    validates_presence :engine_id
    validates_unique :engine_id
  end

  # Finds or creates a model record by engine id, merging new metadata
  # into any existing record.
  #
  # @param engine_id [String] the wire identifier from `/v1/models`
  # @param name [String, nil] the display name (optional)
  # @param engine_url_prefix [String, nil] the engine base URL without
  #   query params, e.g. `http://host:9292` (optional)
  # @param capabilities [Array, nil] capability tags
  # @param modalities [Array, nil] modality tags
  # @param thinking [Array, nil] thinking level tags
  # @param context_length [Integer, nil] max context window
  # @return [CamelChat::Database::Models::Model] the saved record
  def self.find_or_create_by_engine_id(
    engine_id:, name: nil, engine_url_prefix: nil, capabilities: nil,
    modalities: nil, thinking: nil, context_length: nil
  )
    if found = where(engine_id:).first
      updates = {}
      updates[:name] = name if name
      updates[:engine_url_prefix] = engine_url_prefix if engine_url_prefix
      updates[:capabilities] = capabilities if capabilities
      updates[:modalities] = modalities if modalities
      updates[:thinking] = thinking if thinking
      updates[:context_length] = context_length if context_length
      found.update(updates) unless updates.empty?
      found
    else
      create(
        engine_id:, name:, engine_url_prefix:,
        capabilities: capabilities || [],
        modalities: modalities || [], thinking: thinking || [],
        context_length:
      )
    end
  end

  # Builds a `ModelMetadata` struct from this database record.
  #
  # @return [CamelChat::ModelHandling::ModelMetadata] the transient
  #   metadata struct used by the runtime
  def to_metadata
    CamelChat::ModelHandling::ModelMetadata.new(
      id:             engine_id,
      name:           name || engine_id,
      capabilities:   capabilities.to_a,
      thinking:       thinking.to_a,
      modalities:     modalities.to_a,
      context_length: context_length
    )
  end

  # @!attribute [v] id
  #   @return [Integer] The primary key.
  #
  # @!attribute [v] engine_id
  #   @return [String] The wire identifier from the engine's
  #     `/v1/models` response.
  #
  # @!attribute [v] engine_url_prefix
  #   @return [String, nil] The engine base URL this model was first
  #     seen on, without query params (e.g. `http://host:9292`).
  #
  # @!attribute [v] name
  #   @return [String, nil] The human-readable display name.
  #
  # @!attribute [v] capabilities
  #   @return [Array<String>] Capability tags, e.g.
  #     `["tools", "thinking"]`.
  #
  # @!attribute [v] modalities
  #   @return [Array<String>] Modality tags, e.g.
  #     `["vision", "video"]`.
  #
  # @!attribute [v] thinking
  #   @return [Array<String>] Thinking level tags, e.g.
  #     `["low", "medium", "xhigh"]`.
  #
  # @!attribute [v] context_length
  #   @return [Integer, nil] The maximum context window in tokens.
  #
  # @!attribute [v] created_at
  #   @return [Time] The timestamp when the record was created.
  #
  # @!attribute [v] updated_at
  #   @return [Time] The timestamp of the last update.
end
