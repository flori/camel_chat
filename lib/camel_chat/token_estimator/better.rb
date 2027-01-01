# Content-aware token estimator that profiles the character
# composition of the input to select an appropriate bytes-per-token
# divisor. Unlike {CamelChat::TokenEstimator::Crude}, which applies a
# flat 3.5 ratio (calibrated for English prose), this estimator
# accounts for JSON punctuation, numeric entropy, and non-ASCII
# content — the actual shape of tool results, code, and config files
# that make up the bulk of a camel_chat session.
#
# For long inputs the text is processed in 2 KB chunks so that mixed
# content (e.g. a 400 KT session with code files followed by prose)
# gets per-chunk ratios rather than one blended average.
class CamelChat::TokenEstimator::Better
  # Structural punctuation common in JSON, XML, and code
  SYNTAX_CHARS = '{}[]":;,<>='.freeze
  DIGIT_CHARS  = '0-9'.freeze
  WHITESPACE   = " \n\t\r".freeze
  ASCII_RANGE  = "\x00-\x7F".freeze

  # @!attribute [r] DEFAULT_CHUNK_SIZE
  #   @note The default window size for chunked estimation.
  #   @return [Integer] 2048
  DEFAULT_CHUNK_SIZE = 2048 # 2KB windows

  # Initializes a new content-aware estimator.
  #
  # @param arg [String] the text to estimate
  # @option chunk_size [Integer, nil] override the chunk window
  #   size (defaults to {DEFAULT_CHUNK_SIZE})
  # @raise [ArgumentError] if the argument is not a String
  def initialize(arg, chunk_size: nil)
    if text = arg.ask_and_send(:to_str)
      @text = text
    else
      raise ArgumentError, "#{arg.inspect} cannot be used to estimate"
    end
    @chunk_size = chunk_size || DEFAULT_CHUNK_SIZE
  end

  # @!attribute [r] text
  #   @note The source text being estimated.
  #   @return [String]
  #
  # @!attribute [r] chunk_size
  #   @note The resolved chunk window size.
  #   @return [Integer]
  attr_reader :text, :chunk_size

  # Runs the estimation and returns the result.
  #
  # For text shorter than one chunk the entire string is profiled in a
  # single pass. For longer text the input is sliced into byte windows
  # of {#chunk_size} and each chunk is estimated independently; the
  # per-chunk token counts are summed.
  #
  # @return [CamelChat::TokenEstimator::Estimate] the estimated bytes
  #   and tokens
  def perform
    if text.nil? || text.empty?
      return CamelChat::TokenEstimator::Estimate.new(bytes: 0, tokens: 0)
    end

    bytes = text.bytesize
    if bytes <= chunk_size
      return CamelChat::TokenEstimator::Estimate.new(bytes:, tokens: estimate_chunk(text).ceil)
    end

    total_tokens = 0.0
    offset       = 0

    while offset < bytes
      chunk = text.byteslice(offset, chunk_size)
      total_tokens += estimate_chunk(chunk)
      offset += chunk_size
    end

    CamelChat::TokenEstimator::Estimate.new(bytes:, tokens: total_tokens.ceil)
  end

  private

  # Profiles a single chunk and returns the estimated token count.
  #
  # Counts structural punctuation, digits, whitespace, and non-ASCII
  # bytes via C-level {String#count} calls. The densities select a
  # divisor from four content buckets:
  #
  #   1.9 — pretty-printed JSON/XML (high syntax + high whitespace)
  #   2.2 — minified JSON/XML (high syntax, low whitespace)
  #   1.7 — high numeric/non-ASCII entropy (UUIDs, base64, hashes)
  #   2.8 — code or markdown mixed with prose (moderate syntax)
  #   3.8 — standard English/Latin prose (low syntax, low entropy)
  #
  # @param chunk [String] a raw byte slice (possibly mid-UTF-8)
  # @return [Float] estimated token count for this chunk
  def estimate_chunk(chunk)
    # Treat slice as raw bytes so mid-character UTF-8 splits never raise ArgumentError
    raw = chunk.encoding == Encoding::ASCII_8BIT ? chunk : chunk.b
    bytes = raw.bytesize.to_f
    return 0.0 if bytes.zero?

    # C-level byte counts (fast, zero allocations)
    syntax_count    = raw.count(SYNTAX_CHARS)
    digit_count     = raw.count(DIGIT_CHARS)
    ws_count        = raw.count(WHITESPACE)
    non_ascii_bytes = bytes - raw.count(ASCII_RANGE)

    syntax_density  = syntax_count / bytes
    entropy_density = (digit_count + non_ascii_bytes) / bytes
    ws_density      = ws_count / bytes

    divisor =
      if syntax_density > 0.15
        # Pretty-printed vs. minified JSON/XML
        ws_density > 0.15 ? 1.9 : 2.2
      elsif entropy_density > 0.25
        # Heavy numbers, UUIDs, base64, or non-Latin scripts
        1.7
      elsif syntax_density > 0.05
        # Code, Markdown, or prose mixed with JSON
        2.8
      else
        # Standard English/Latin prose
        3.8
      end

    bytes / divisor
  end
end
