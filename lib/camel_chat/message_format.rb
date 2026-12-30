# A module that provides formatting functionality for chat messages.
#
# The MessageFormat module encapsulates methods for determining role-based
# colors and display templates, and for conditionally annotating content
# with thinking or talk indicators. It supports customizable formatting of
# message text for display in terminal interfaces.
#
# @example Annotating content with thinking indicator
#   think_annotate { "Thinking..." } # => "💭\nThinking...\n" (when think is enabled)
#
# @example Annotating content with talk indicator
#   talk_annotate { "Speaking..." } # => "💬\nSpeaking...\n" (when think is enabled)
module CamelChat::MessageFormat
  # Returns the terminal color code associated with the message's role,
  # or applies the role color to the block's output when a block is given.
  #
  # @param message [ CamelChat::Message, String ] a message object or a
  #   bare role string (e.g. `'user'`)
  # @yield optional block whose return value is wrapped in the role color
  # @return [ Integer, String ] the color code, or the colored block output
  def role_color(message, &block)
    role = message.ask_and_send_or_self(:role)
    colored = case role
    when 'user'      then 220
    when 'assistant' then 111
    when 'system'    then 213
    when 'tool'      then 106
    else                  210
    end
    if block
      color(colored, &block)
    else
      colored
    end
  end

  # Returns the formatting template for the message sender's role.
  #
  # The template is retrieved from the chat configuration based on the
  # role. If no specific template is found, it falls back to the default
  # role template.
  #
  # @param message [ CamelChat::Message, String ] a message object or a
  #   bare role string
  # @return [ String ] the formatting template string
  def role_template(message)
    role = message.ask_and_send_or_self(:role)
    chat.config.roles[role] || chat.config.roles.default
  end

  # Returns the display name for the message sender.
  #
  # If a full sender name is available, it returns either the formatted
  # template or the raw name based on the `template` parameter.
  # Otherwise, it returns the message role.
  #
  # @param message [ CamelChat::Message, String ] a message object or a
  #   bare role string
  # @param template [ Boolean ] whether to apply the role formatting template
  #   (default: true)
  #
  # @return [ String ] the formatted sender name, the raw name, or the role
  def sender_name_displayed(message, template: true)
    if sender_name = message.ask_and_send(:sender_name).full?
      if template
        role_template(message) % { sender_name: }
      else
        sender_name
      end
    else
      message.role
    end
  end

  # Formats the sender's identity for display in the terminal, rendering
  # the sender's name or role with the appropriate role color and bold.
  #
  # @param message [ CamelChat::Message, String ] a message object or a
  #   bare role string
  # @return [ String ] the formatted string representing the sender
  def display_sender(message)
    name  = sender_name_displayed(message)
    bold { role_color(message) { name } }
  end

  # Returns the ISO 8601 timestamp for a message's group time.
  #
  # @param message [CamelChat::Message] the message to read the group time from
  # @return [String, nil] the ISO 8601 formatted timestamp, or `nil` if the
  #   message has no `group_time` assigned
  def display_timestamp(message)
    message.group_time&.iso8601
  end

  # Returns the current chat context.
  #
  # This method ensures that the formatting logic has access to the chat's
  # configuration (e.g., whether 'think_loud' is enabled). It returns `self`
  # if the object is already a `CamelChat::Chat` instance, otherwise it
  # returns the `@chat` instance variable.
  #
  # @return [ CamelChat::Chat ] the chat context
  def chat
    self.is_a?(CamelChat::Chat) ? self : @chat
  end

  # The think_annotate method processes a string and conditionally annotates it
  # with a thinking emoji if the think feature is enabled.
  #
  # @param think_loud [ Boolean ] whether to annotate the content (defaults to
  #   current chat setting) @param block [ Proc ] a block that returns a string
  # to be processed
  #
  # @return [ String, nil ] the annotated string with a thinking emoji if
  #   enabled, otherwise nil
  def think_annotate(think_loud: chat.think_loud?, &block)
    string = block.().full?(:to_s) or return
    if think_loud
      "💭\n#{string}\n"
    end
  end

  # The talk_annotate method processes a string output by a block and
  # conditionally adds annotation.
  #
  # @param think_loud [ Boolean ] whether to annotate the content (defaults to
  #   current chat setting)
  # @param block [ Proc ] a block that returns a string to be processed
  #
  # @return [ String, nil ] the annotated string if it has content, otherwise nil
  def talk_annotate(think_loud: chat.think_loud?, &block)
    string = block.()
    string.to_s.size == 0 and return
    if think_loud
      "💬\n#{string}\n"
    else
      string
    end
  end
end
