# frozen_string_literal: true

require 'spec_helper'
require 'ostruct'
require 'camel_chat/context_window_sniffer'

describe CamelChat::ContextWindowSniffer do
  subject(:sniffer) { described_class }

  describe '.sniff' do
    it 'returns meta.n_ctx when present' do
      element = OpenStruct.new(
        meta: OpenStruct.new(n_ctx: 4096),
        context_length: 8192,
        max_model_len: 16384
      )
      expect(sniffer.sniff(element)).to eq 4096
    end

    it 'prefers meta.n_ctx over context_length' do
      element = OpenStruct.new(
        meta: OpenStruct.new(n_ctx: 4096),
        context_length: 8192
      )
      expect(sniffer.sniff(element)).to eq 4096
    end

    it 'returns context_length when meta is absent' do
      element = OpenStruct.new(context_length: 32768)
      expect(sniffer.sniff(element)).to eq 32768
    end

    it 'skips context_length when zero and falls through' do
      element = OpenStruct.new(
        context_length: 0,
        max_model_len: 131072
      )
      expect(sniffer.sniff(element)).to eq 131072
    end

    it 'returns max_context_length (LM Studio)' do
      element = OpenStruct.new(max_context_length: 65536)
      expect(sniffer.sniff(element)).to eq 65536
    end

    it 'returns max_model_len (vLLM)' do
      element = OpenStruct.new(max_model_len: 131072)
      expect(sniffer.sniff(element)).to eq 131072
    end

    it 'returns loaded_context_length when present' do
      element = OpenStruct.new(
        loaded_context_length: 8192,
        max_context_length: 32768
      )
      expect(sniffer.sniff(element)).to eq 8192
    end

    it 'returns context_window when nothing else is set' do
      element = OpenStruct.new(context_window: 16384)
      expect(sniffer.sniff(element)).to eq 16384
    end

    it 'ignores non-Integer values' do
      element = OpenStruct.new(
        context_length: '32768',
        max_model_len: '131072'
      )
      expect(sniffer.sniff(element)).to be_nil
    end

    it 'returns nil when all fields are nil' do
      expect(sniffer.sniff(OpenStruct.new)).to be_nil
    end

    it 'returns nil for a nil element' do
      expect(sniffer.sniff(nil)).to be_nil
    end
  end
end
