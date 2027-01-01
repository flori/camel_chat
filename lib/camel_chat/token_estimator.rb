# Provides tools for estimating token counts across different models and contexts.
module CamelChat::TokenEstimator
end

# Requires the core estimation implementations.
require 'camel_chat/token_estimator/crude'
require 'camel_chat/token_estimator/better'

# A data structure that holds the results of a token estimation,
# providing convenient formatting methods for both byte size and token count.
module CamelChat::TokenEstimator
  # Represents the result of a calculation including raw values
  # and their human-readable formatted strings.
  class Estimate < Data.define(:bytes, :tokens)
    include CamelChat::Utils::ValueFormatter

    # Returns an {Estimate} with both bytes and tokens set to zero.
    #
    # Useful as an initial accumulator when summing per-message
    # estimates via {#plus}.
    #
    # @return [Estimate] a zero-valued estimate
    def self.null
      new(bytes: 0, tokens: 0)
    end

    # Returns the byte count in a formatted string (e.g., "1.2 KB").
    # @return [String] The formatted byte size.
    def tokens_formatted
      format_tokens(tokens)
    end

    # Returns the byte count as a formatted string.
    # @return [String] The formatted byte size.
    def bytes_formatted
      format_bytes(bytes)
    end

    # Returns a new {Estimate} with the byte and token counts of
    # both operands summed.
    #
    # @param other [Estimate] the other estimate to add
    # @return [Estimate] the combined estimate
    # @raise [TypeError] if +other+ is not an {Estimate}
    def +(other)
      raise TypeError, "other not a #{self.class}" unless other.is_a?(self.class)
      self.class.new(bytes: bytes + other.bytes, tokens: tokens + other.tokens)
    end
  end

  # Estimates token count for a given piece of content.
  #
  # @param text [String, Integer] The content to estimate (string or raw byte count).
  # @return [CamelChat::TokenEstimator::Estimate] An object containing the results.
  def self.estimate(text)
    if bytes = text.ask_and_send(:to_int)
      CamelChat::TokenEstimator::Crude.new(bytes).perform
    else
      CamelChat::TokenEstimator::Better.new(text).perform
    end
  end
end
