describe CamelChat::FollowChat do
  let :group_uuid do
    CamelChat::UUIDV7.generate
  end

  let :messages do
    [
      CamelChat::Message.new(role: 'user', content: 'hello', group_uuid:, images: []),
    ]
  end

  let :chat do
    double('Chat', markdown: double(on?: false), think_loud?: false,
           think?: false, debug: false, stream: double(on?: true),
           tool_call_processor: double(handle: nil))
  end

  let :follow_chat do
    described_class.new(chat:, messages:, output:, group_uuid:).expose
  end

  let :output do
    double('output', :sync= => true)
  end

  it 'has .call' do
    expect(follow_chat).to receive(:call).with(:foo)
    follow_chat.call(:foo)
  end

  it 'can follow without markdown' do
    expect(chat).to receive(:assistant).and_return nil
    expect(chat).to receive(:context_usage_colored).and_return nil
    expect(chat).to receive(:log).with(
      :info,
      'Chat response received',
      hash_including(data: kind_of(Hash))
    )
    message = CamelChat::Message.new(role: 'assistant', content: 'world')
    response = double(message:, done: false)
    expect(output).to receive(:print).with(
      "\e[1;1H", "\e[J", "📨 \e[1m\e[38;5;111massistant\e[0m\e[0m:\nworld"
    )
    follow_chat.call(response)
    response = double(
      message: nil,
      done:    true,
      timings: {
        prompt_n:               7,
        prompt_ms:              42.0,
        predicted_n:            23,
        predicted_ms:           666.66,
      },
    )
    expect(follow_chat).to receive(:feedback).
      with(a_string_including('Context Usage', 'predict_rate'))
    follow_chat.call(response)
  end

  context '#truncate_for_terminal' do
    it 'can truncate text for 5 lines' do
      text = (?A..?Z).to_a.join(?\n)
      expect(follow_chat.truncate_for_terminal(text, max_lines: 5)).to eq(
        (?V..?Z).to_a.join(?\n)
      )
    end

    it 'can truncate text for -1 lines' do
      text = (?A..?Z).to_a.join(?\n)
      expect(follow_chat.truncate_for_terminal(text, max_lines: -1)).to eq(?Z)
    end

    it 'can truncate text for 0 lines' do
      text = (?A..?Z).to_a.join(?\n)
      expect(follow_chat.truncate_for_terminal(text, max_lines: 0)).to eq(?Z)
    end

    it 'can truncate text for 1 lines' do
      text = (?A..?Z).to_a.join(?\n)
      expect(follow_chat.truncate_for_terminal(text, max_lines: 1)).to eq(?Z)
    end

    it 'can truncate text for 42 lines' do
      text = (?A..?Z).to_a.join(?\n)
      expect(follow_chat.truncate_for_terminal(text, max_lines: 42)).to eq(text)
    end
  end
end
