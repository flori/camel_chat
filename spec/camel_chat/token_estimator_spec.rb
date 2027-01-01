describe CamelChat::TokenEstimator do
  describe '.estimate' do
    it 'uses content-aware estimation for string input' do
      # 10 digits → entropy bucket (1.7): 10/1.7 = 5.88 → ceil 6
      result = described_class.estimate('1234567890')
      expect(result).to be_a CamelChat::TokenEstimator::Estimate
      expect(result.tokens).to eq 6
    end
  end

  describe CamelChat::TokenEstimator::Crude do
    it 'correctly estimates tokens from a string' do
      # 11 bytes / 3.5 = 3.14… -> ceil is 4, as legislated by the state of
      # Indiana… probably.
      crude = described_class.new('Hello World') # 11 bytes
      result = crude.perform
      expect(result.bytes).to eq 11
      expect(result.tokens).to eq 4
    end

    it 'correctly estimates tokens from an integer byte count' do
      # 100 bytes / 3.5 = 28.5... -> ceil is 29
      crude = described_class.new(100)
      result = crude.perform
      expect(result.bytes).to eq 100
      expect(result.tokens).to eq 29
    end

    it 'raises ArgumentError for invalid input types' do
      expect {
        described_class.new({ not: 'a string or int' })
      }.to raise_error(ArgumentError, /cannot be used to estimate/)
    end

    it 'returns an Estimate object with formatted methods' do
      result = described_class.new('Test').perform
      expect(result).to respond_to(:bytes_formatted)
      expect(result).to respond_to(:tokens_formatted)
    end
  end

  describe CamelChat::TokenEstimator::Better do
    it 'returns zero Estimate for empty string' do
      result = described_class.new('').perform
      expect(result.bytes).to eq 0
      expect(result.tokens).to eq 0
    end

    it 'raises ArgumentError for non-string input' do
      expect {
        described_class.new(42)
      }.to raise_error(ArgumentError, /cannot be used to estimate/)
    end

    it 'exposes text and chunk_size accessors' do
      est = described_class.new('hello')
      expect(est.text).to eq 'hello'
      expect(est.chunk_size).to eq 2048
    end

    it 'honors custom chunk_size' do
      est = described_class.new('hello', chunk_size: 1024)
      expect(est.chunk_size).to eq 1024
    end

    describe 'content buckets' do
      it 'classifies English prose (divisor 3.8)' do
        text = 'The quick brown fox jumps over the lazy dog and then runs away.'
        # 63 bytes, 0 syntax, 0 digits, 12 ws → prose: 63/3.8 = 16.6 → 17
        result = described_class.new(text).perform
        expect(result.bytes).to eq 63
        expect(result.tokens).to eq 17
      end

      it 'classifies minified JSON (divisor 2.2)' do
        text = '{"key":"value","num":42}'
        # 24 bytes, 11 syntax (46%), 2 digits, 0 ws → minified: 24/2.2 = 10.9 → 11
        result = described_class.new(text).perform
        expect(result.bytes).to eq 24
        expect(result.tokens).to eq 11
      end

      it 'classifies pretty-printed JSON (divisor 1.9)' do
        text = %({"key": "value",\n  "num": 42\n})
        # 30 bytes, 11 syntax (37%), 2 digits, 6 ws (20%) → pretty: 30/1.9 = 15.8 → 16
        result = described_class.new(text).perform
        expect(result.bytes).to eq 30
        expect(result.tokens).to eq 16
      end

      it 'classifies code with moderate syntax (divisor 2.8)' do
        text = 'key: value'
        # 10 bytes, 1 syntax (10%) > 5%, 0 digits → code: 10/2.8 = 3.6 → 4
        result = described_class.new(text).perform
        expect(result.bytes).to eq 10
        expect(result.tokens).to eq 4
      end

      it 'classifies UUIDs and hex (divisor 1.7)' do
        text = 'a1b2c3d4-e5f6-7890-abcd-ef1234567890:ok'
        # 39 bytes, 1 syntax (3%), 20 digits (51%) → entropy 51% > 25%
        # 39/1.7 = 22.9 → 23
        result = described_class.new(text).perform
        expect(result.bytes).to eq 39
        expect(result.tokens).to eq 23
      end

      it 'classifies non-ASCII text (divisor 1.7)' do
        text = "\u3053\u3093\u306b\u3061\u306f \u306f\u306d\u3053\u3067\u3059"
        # 31 bytes (10 CJK×3 + 1 space), 1 space ws, 30 non-ASCII
        # entropy = 0 + (1-0.032) = 97% > 25% → 31/1.7 = 18.2 → 19
        result = described_class.new(text).perform
        expect(result.bytes).to eq 31
        expect(result.tokens).to eq 19
      end
    end

    describe 'chunking' do
      it 'processes text longer than chunk_size in slices' do
        text = 'a' * 4096
        # 4096 bytes > 2048 → 2 chunks of 2048
        # Each: 2048/3.8 = 538.9 → sum = 1077.9 → ceil 1078
        result = described_class.new(text).perform
        expect(result.bytes).to eq 4096
        expect(result.tokens).to eq 1078
      end

      it 'handles text that is not a multiple of chunk_size' do
        text = 'a' * 3000
        # 3000 bytes → chunk 1: 2048, chunk 2: 952
        # 2048/3.8 = 538.9, 952/3.8 = 250.5 → sum = 789.5 → ceil 790
        result = described_class.new(text).perform
        expect(result.bytes).to eq 3000
        expect(result.tokens).to eq 790
      end
    end
  end
end
