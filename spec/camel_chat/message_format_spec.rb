describe CamelChat::MessageFormat do
  let :chat do
    CamelChat::Chat.new(argv: chat_default_config)
  end

  connect_to_engine

  describe '#role_color' do
    it 'maps each message role to its terminal color' do
      { 'user' => 220, 'assistant' => 111, 'system' => 213, 'tool' => 106 }.each do |role, code|
        expect(chat.role_color(message(role))).to eq code
      end
    end

    it 'falls back to 210 for roles without a dedicated color' do
      expect(chat.role_color(message('function'))).to eq 210
    end
  end

  describe '#role_template' do
    it 'returns the configured template for each known role' do
      expect(chat.role_template(message('user'))).to eq '👨 %{sender_name}'
      expect(chat.role_template(message('assistant'))).to eq '🤖 %{sender_name}'
      expect(chat.role_template(message('tool'))).to eq '🪛 %{sender_name}'
    end

    it 'falls back to the default template for unmapped roles' do
      expect(chat.role_template(message('system'))).to eq '👽 %{sender_name}'
      expect(chat.role_template(message('function'))).to eq '👽 %{sender_name}'
    end
  end

  describe '#sender_name_displayed' do
    it 'applies the role template when a sender name is present' do
      expect(chat.sender_name_displayed(message('user', sender_name: 'Florian')))
        .to eq '👨 Florian'
      expect(chat.sender_name_displayed(message('tool', sender_name: 'grep')))
        .to eq '🪛 grep'
    end

    it 'returns the raw name without template when template is false' do
      expect(chat.sender_name_displayed(message('tool', sender_name: 'grep'), template: false))
        .to eq 'grep'
    end

    it 'falls back to the role when no sender name is set' do
      expect(chat.sender_name_displayed(message('system'))).to eq 'system'
    end
  end

  describe '#display_sender' do
    it 'renders the configured icon and color for every role' do
      expect(chat.display_sender(message('user', sender_name: 'Florian')))
        .to eq "📨 \e[1m\e[38;5;220m👨 Florian\e[0m\e[0m"
      expect(chat.display_sender(message('assistant', sender_name: 'Miyu')))
        .to eq "📨 \e[1m\e[38;5;111m🤖 Miyu\e[0m\e[0m"
      expect(chat.display_sender(message('tool', sender_name: 'grep')))
        .to eq "📨 \e[1m\e[38;5;106m🪛 grep\e[0m\e[0m"
      expect(chat.display_sender(message('system')))
        .to eq "📨 \e[1m\e[38;5;213msystem\e[0m\e[0m"
    end

    it 'swaps the envelope icon for a camera when images are present' do
      sender = chat.display_sender(message('assistant', sender_name: 'Miyu', images: %w[cat.jpg]))
      expect(sender).to eq "📸 \e[1m\e[38;5;111m🤖 Miyu\e[0m\e[0m"
    end
  end

  describe '#message_type' do
    it 'returns the camera icon for image messages and the envelope otherwise' do
      expect(chat.message_type(%w[ image ])).to eq ?📸
      expect(chat.message_type([])).to eq ?📨
    end
  end

  def message(role, content: 'x', **attributes)
    CamelChat::Message.new(**{ role:, content: } | attributes)
  end
end
