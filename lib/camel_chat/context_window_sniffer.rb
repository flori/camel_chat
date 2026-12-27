# Extracts the context window size from a /v1/models element
# across multiple OpenAI-compatible backends.
module CamelChat::ContextWindowSniffer
  CANDIDATE_KEYS = %i[
    loaded_context_length
    context_length
    context_window
    max_context_length
    max_model_len
  ].freeze

  # @param element [OpenStruct] one item from the /v1/models `data` array.
  # @return [Integer, nil] the context window in tokens, or nil
  #   when no known field is present.
  def self.sniff(element)
    return nil if element.nil?

    n_ctx = element.meta&.n_ctx
    return n_ctx if n_ctx.is_a?(Integer) && n_ctx.positive?

    CANDIDATE_KEYS.each do |key|
      val = element.public_send(key)
      return val if val.is_a?(Integer) && val.positive?
    end

    nil
  end
end
