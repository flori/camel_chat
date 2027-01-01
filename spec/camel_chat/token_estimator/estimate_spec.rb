# frozen_string_literal: true

describe CamelChat::TokenEstimator::Estimate do
  let(:a) { described_class.new(bytes: 100, tokens: 29) }
  let(:b) { described_class.new(bytes: 200, tokens: 58) }

  describe 'as a Data object' do
    it 'exposes bytes and tokens as accessors' do
      expect(a.bytes).to eq 100
      expect(a.tokens).to eq 29
    end

    it 'supports positional construction' do
      es = described_class.new(42, 12)
      expect(es.bytes).to eq 42
      expect(es.tokens).to eq 12
    end

    it 'is comparable for value equality' do
      expect(a).to eq described_class.new(bytes: 100, tokens: 29)
    end

    it 'supports deconstruction' do
      bytes, tokens = a.bytes, a.tokens
      expect(bytes).to eq 100
      expect(tokens).to eq 29
    end

    it 'implements to_h' do
      expect(a.to_h).to eq(bytes: 100, tokens: 29)
    end
  end

  describe '.null' do
    it 'returns an Estimate with zeros' do
      n = described_class.null
      expect(n).to be_a described_class
      expect(n.bytes).to eq 0
      expect(n.tokens).to eq 0
    end

    it 'is a neutral element for +' do
      expect(a + described_class.null).to eq a
      expect(described_class.null + a).to eq a
    end
  end

  describe '#tokens_formatted' do
    it 'formats small token counts' do
      expect(described_class.new(0, 15).tokens_formatted).to eq '15.0 T'
    end

    it 'formats thousand-scale token counts with SI prefix' do
      expect(described_class.new(0, 1500).tokens_formatted).to eq '1.5 KT'
    end

    it 'formats million-scale token counts' do
      expect(described_class.new(0, 2_500_000).tokens_formatted).to eq '2.5 MT'
    end
  end

  describe '#bytes_formatted' do
    it 'formats small byte counts' do
      expect(described_class.new(512, 0).bytes_formatted).to eq '512.0 B'
    end

    it 'formats KiB-scale byte counts with IEC prefix' do
      expect(described_class.new(2048, 0).bytes_formatted).to eq '2.0 KiB'
    end

    it 'formats MiB-scale byte counts' do
      expect(described_class.new(3_145_728, 0).bytes_formatted).to eq '3.0 MiB'
    end
  end

  describe '#+' do
    it 'sums bytes and tokens' do
      sum = a + b
      expect(sum).to be_a described_class
      expect(sum.bytes).to eq 300
      expect(sum.tokens).to eq 87
    end

    it 'does not mutate either operand' do
      _ = a + b
      expect(a.bytes).to eq 100
      expect(b.bytes).to eq 200
    end

    it 'is associative over three operands' do
      c = described_class.new(bytes: 50, tokens: 14)
      expect((a + b) + c).to eq a + (b + c)
    end

    it 'is commutative' do
      expect(a + b).to eq b + a
    end

    it 'raises TypeError for non-Estimate operands' do
      expect { a + 42 }.to raise_error(TypeError, /other not a/)
      expect { a + nil }.to raise_error(TypeError, /other not a/)
      expect { a + 'x' }.to raise_error(TypeError, /other not a/)
    end
  end
end
