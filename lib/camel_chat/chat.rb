require 'tins'
require 'tins/xt/full'
require 'json'
require 'set'
require 'term/ansicolor'
require 'reline'
require 'reverse_markdown'
require 'complex_config'
require 'fileutils'
require 'uri'
require 'nokogiri'
require 'rss'
require 'pdf/reader'
require 'csv'
require 'socket'
require 'shellwords'
require 'context_spook'

# A chat client for interacting with AI models through a terminal
# interface.
#
# The Chat class provides a complete command-line interface for chatting with
# language models via the engine API. It handles configuration management,
# message history, document processing, web searching, and various interactive
# features including voice output, markdown rendering, and embedding
# capabilities.
#
# @example Initializing a chat session
#   chat = CamelChat::Chat.new(argv: ['-m', 'qwen3.5-4b-q4'])
#
# @example Starting an interactive chat
#   chat.start
class CamelChat::Chat
  include Tins::GO
  include Term::ANSIColor
  include CamelChat::Feedback
  include CamelChat::TokenEstimator
  include CamelChat::HTTPHandling
  include CamelChat::Commands
  include CamelChat::Logging
  include CamelChat::DocumentCache
  include CamelChat::Switches
  include CamelChat::StateSelectors
  include CamelChat::ModelHandling
  include CamelChat::Parsing
  include CamelChat::SourceFetching
  include CamelChat::WebSearching
  include CamelChat::Dialog
  include CamelChat::ThinkControl
  include CamelChat::Information
  include CamelChat::MessageOutput
  include CamelChat::Clipboard
  include CamelChat::MessageFormat
  include CamelChat::Pager
  include CamelChat::History
  include CamelChat::ServerSocket
  include CamelChat::KramdownANSI
  include CamelChat::FileEditing
  include CamelChat::Conversation
  include CamelChat::InputContent
  include CamelChat::MessageEditing
  include CamelChat::LocationHandling
  include CamelChat::ToolCalling
  include CamelChat::ConfigHandling
  include CamelChat::PersonaeManagement
  include CamelChat::SessionManagement
  include CamelChat::CollectionSearch
  include CamelChat::RAGHandling
  include CamelChat::FavouritesManagement
  include CamelChat::PromptHandling
  include CamelChat::SystemPromptManagement
  include CamelChat::PromptManagement
  include CamelChat::Compaction
  include CamelChat::Generation
  include CamelChat::Utils::Chooser
  include CamelChat::Utils::ValueFormatter
  include CamelChat::Utils::UTF8Converter

  # Initializes a new CamelChat::Chat instance with the given command-line
  # arguments.
  #
  # Sets up the chat environment including configuration parsing, engine client
  # initialization, model selection, system prompt handling, document
  # processing setup, and history management. This method handles all the
  # bootstrapping necessary to create a functional chat session that can
  # communicate with an engine server and process various input types including
  # text, documents, web content, and images.
  #
  # The initialization process includes parsing command-line options using
  # Tins::GO for robust argument handling, setting up the engine client with
  # configurable timeouts (connect, read, write), validating engine API version
  # compatibility (requires >= 0.9.0 for features used), configuring model
  # selection based on command-line or configuration defaults, initializing
  # system prompts from files or inline content, setting up document processing
  # pipeline with embedding capabilities through Documentrix::Documents,
  # creating message history management through CamelChat::MessageList,
  # initializing cache systems for document embeddings, setting up
  # voice support and image handling for multimodal interactions, enabling
  # optional server socket functionality for remote input, and handling
  # configuration errors with interactive recovery mechanisms.
  #
  # @param argv [Array<String>] Command-line arguments to parse (defaults to ARGV.dup)
  #
  # @raise [RuntimeError] If the engine API version is less than 0.9.0, indicating
  #   incompatibility with required API features
  def initialize(argv: ARGV.dup)
    @opts               = go 'f:u:m:l:nSVh', argv
    @opts[?h] and exit usage
    @opts[?V] and exit version
    @camel_chat_config = CamelChat::CamelChatConfig.new(@opts[?f])
    self.config         = @camel_chat_config.config
    truncate_logs
    @messages           = CamelChat::MessageList.new(self)
    CamelChat::Database.setup_models.each { _1.ask_and_send(:seed, self) }
    setup_switches
    setup_session
    setup_state_selectors(config)
    connect_engine
    connect_embedding_engine
    @documents = setup_documents
    models::Collection.sync(self)
    @cache                = setup_cache
    @images               = []
    @kramdown_ansi_styles = configure_kramdown_ansi_styles
    @tool_call_processor  = CamelChat::ToolCallProcessor.new(chat: self)
    setup_personae_directory
    @opts[?S] and init_server_socket
  rescue ComplexConfig::AttributeMissing, ComplexConfig::ConfigurationSyntaxError => e
    fix_config(e)
  end

  # The engine reader returns the engine API client instance.
  #
  # @return [Camel::Client] the configured engine API client
  attr_reader :engine

  # Returns the documents set for this object, initializing it lazily if
  # needed.
  #
  # The documents set is memoized, meaning it will only be created once per
  # object instance and subsequent calls will return the same
  # Documentrix::Documents instance.
  #
  # @return [Documentrix::Documents] A Documentrix::Documents object containing
  #   all documents associated with this instance
  attr_reader :documents

  # Returns the messages set for this object, initializing it lazily if needed.
  #
  # The messages set is memoized, meaning it will only be created once per
  # object instance and subsequent calls will return the same
  # CamelChat::MessageList instance.
  #
  # @return [CamelChat::MessageList] A MessageList object containing all
  #   messages associated with this instance
  attr_reader :messages

  # Returns the list of images currently queued for the next message.
  #
  # @return [Array] a list of images to be sent with the next prompt
  attr_reader :images

  # Provides read-only access to the cache instance used by the object.
  #
  # @return [CamelChat::RedisCache, nil] the cache instance
  attr_reader :cache

  # Returns the voice handler class based on the configuration.
  #
  # This method resolves the voice handler class specified in the config.
  # If running within RSpec, it returns nil to avoid side effects.
  #
  # @return [Class, NilClass] the voice handler class or nil if in test mode
  def voice_handler
    defined?(RSpec) and return nil
    case config.voice.handler
    when 'CamelChat::TTS'
      CamelChat::TTS
    when 'CamelChat::Say'
      CamelChat::Say
    end
  end

  # The start method initializes the chat session by displaying information,
  # then prompts the user for input to begin interacting with the chat.
  def start
    log(:info, 'Starting chat client', data: {
      client:, server: { version: server_version, url: server_url }, user:,
      config: @camel_chat_config.filename,
    })
    begin
      if model = session.current_model.full?
        use_model(model, keep_options: true)
      else
        use_model(initial_model)
      end
    rescue CamelChat::UnknownModelError => e
      abort "Failed to use to model: #{e}"
    end

    feedback ?\n

    setup_persona_from_session
    setup_system_prompt

    prepare_model(@model)

    print_welcome
    info_session

    feedback("\nType /help to display the chat help.")

    interact_with_user
  end

  # The debug method accesses the debug configuration setting.
  #
  # @return [TrueClass, FalseClass] the current debug mode status
  def debug
    CC::CAMEL::CHAT::DEBUG
  end

  # Returns the model name to be used for the chat session.
  #
  # The resolution priority is:
  # 1. The current session's model (if present) — used by
  #    `/session duplicate` to carry the source session's model.
  # 2. The model specified via the command line option `-m`.
  # 3. The `CAMEL_CHAT_MODEL` environment variable.
  # 4. The `model.id` key in the user's local `config.yml`.
  #
  # Returns `nil` when none of the above resolve, causing
  # {#use_model} to fall through to the interactive model chooser.
  #
  # @return [String, nil] the model name, or `nil` when the user
  #   should be prompted to choose
  def initial_model
    session&.current_model.full? || @opts[?m].full? ||
      CC::CAMEL::CHAT::MODEL? || config.model.id
  end

  # The initial_collection method determines the collection name to be used for
  # embeddings in the RAG system.
  #
  # @return [ Symbol ] the collection name symbol
  def initial_collection
    c = session&.current_collection.full? || 'default'
    if c =~ /\A#{CamelChat::COLLECTION_NAME_REGEXP.source}\z/
      c
    else
      'default'
    end.to_sym
  end

  # The initial_system_prompt method returns the system prompt for the initial
  # message.
  #
  # @return [String] the system prompt for the initial message
  def initial_system_prompt
    @messages.system_name
  end

  # Synthesizes and plays a short voice notification using the session's
  # current voice.
  #
  # This is the chat-level facade for one-shot speech: it resolves the
  # active voice, instantiates the configured voice handler, and delegates
  # to its `#speak` method. It is a no-op when the voice switch is off,
  # no voice is selected, or the handler lacks `#speak`.
  #
  # @param text [String] the text to speak
  # @param background [Boolean, Integer] pass `true` for an immediate
  #   background thread, `false` for inline, or a numeric delay in
  #   seconds (e.g. `10`) to spawn a background thread that sleeps
  #   before speaking
  #
  # @return [CamelChat::TTS, CamelChat::Say, nil] the voice handler
  #   instance when a background thread was spawned (so callers can call
  #   `cancel_speaking`), or `nil` for inline playback or when voice is off
  def speak(text, background: true)
    session or return
    voice.on? or return
    current_voice = session.current_voice.full? or return
    voice_handler.method_defined?(:speak) or return
    voice_handler.new(chat: self, voice: current_voice).speak(text, background:)
  end

  # Returns the engine client to use for embedding operations.
  #
  # Falls back to the primary chat client when no dedicated embedding
  # URL has been configured.
  #
  # @return [Camel::Client] the embedding or chat engine client
  def embedding_engine
    @embedding_engine || engine
  end

  # Returns a human-readable string representation of the Chat object,
  # including the class name and the base URL.
  #
  # @return [String] the inspected string
  def inspect
    "#<#{self.class}: #{redact_password(base_url)}>"
  end

  # Returns the tool call processor instance.
  #
  # @return [CamelChat::ToolCallProcessor] the processor that handles
  #   tool execution and result storage
  attr_reader :tool_call_processor

  private

  # Builds the terminal input prompt, rendering the configured user-role
  # template (icon + name) in the user role color, followed by a `"> "`
  # suffix.
  #
  # @return [String] the formatted prompt string
  def build_input_prompt
    bold { role_color('user') {
      role_template('user') % { sender_name: user }
    } } + bold { "> " }
  end

  # Wrapper for engine.chat to provide consistent logging of all arguments.
  #
  # @param opts [Hash] keyword arguments for the chat call
  # @param block [Proc] optional handler block
  def call_camel_chat(**opts, &block)
    if debug
      log(:debug, "Chat request sent", data: opts)
    else
      clean_opts = opts.dup
      clean_opts = clean_opts.slice!(:messages, :tools)
      log(:info, "Chat request sent", data: clean_opts)
    end
    engine.chat(**opts, &block)
  end

  # Truncates chat.log and database.log to the configured tail line count
  # before any new logging begins for this session.
  def truncate_logs
    keep = CC::CAMEL::CHAT::LOG::TAIL_LINES
    CamelChat::Utils::LogRotation.truncate_tail(
      CC::CAMEL::CHAT::LOG::CHAT, keep_lines: keep
    )
    CamelChat::Utils::LogRotation.truncate_tail(
      CC::CAMEL::CHAT::LOG::DATABASE, keep_lines: keep
    )
  end

  # @return [Module] The module containing the database models.
  def models
    CamelChat::Database::Models
  end

  # The disable_content_parsing method turns off content parsing by setting
  # `@parse_content` to false.
  #
  # This prevents automatic parsing of user input content during chat
  # processing.
  #
  # @return [self] returns the current instance to allow for method chaining
  def disable_content_parsing
    @parse_content = false
    self
  end

  # The enable_content_parsing method enables content parsing for the chat
  # session.
  #
  # @return [self] returns the current instance to allow for method chaining
  def enable_content_parsing
    @parse_content = true
    self
  end

  # The parse_content? method returns the boolean value of the @parse_content
  # instance variable.
  #
  # @return [TrueClass, FalseClass] true if @parse_content is truthy, false
  #   otherwise
  def parse_content?
    !!@parse_content
  end

  # @!attribute [rw] prefill_prompt
  #   The content to prefill into the next user input prompt.
  #   @return [String, nil] the prefilled text
  attr_accessor :prefill_prompt

  # Signals a graceful shutdown of the application.
  #
  # Raises {CamelChat::CamelChatQuitError} which is caught by the main
  # interaction loop to terminate the session cleanly.
  def quit_app
    raise CamelChat::CamelChatQuitError
  end

  # Handles user input commands and processes chat interactions.
  #
  # @param content [String] The input content to process
  # @return [Symbol, String, nil] Returns a symbol indicating next action,
  #   the content to be processed, or nil for no action needed
  def handle_input(content)
    commands.each do |_name, command|
      action = command.execute_if_match?(content) {}
      action and return action
    end
    content
  end

  # The interact_with_user method manages the interactive loop for user input
  # and chat processing.
  # It handles reading user input, processing commands, managing messages, and
  # communicating with the engine server.
  # The method supports command completion, prefilling prompts, socket input
  # handling, and various chat features including embedding context and voice
  # support.
  # It processes user input through command handling, content parsing, and
  # message formatting before sending requests to the engine server.
  # The method also handles server socket messages, manages chat history, and
  # ensures proper cleanup and configuration handling throughout the
  # interaction.
  #
  # @return [Integer] returns 0 on successful completion or raises an error
  def interact_with_user
    loop do
      content           = nil
      group_uuid        = CamelChat::UUIDV7.generate
      tools_were_called = false
      enable_content_parsing
      type         = :terminal_input
      input_prompt = build_input_prompt
      begin
        tools_were_called = tool_call_processor.drain do
          |index, tool_name, content, tool_call_id|
          messages << CamelChat::Message.new(
            role:         'tool',
            sender_name:  tool_name,
            tool_name:    ,
            tool_call_id: ,
            content:      ,
            images:       @images.dup,
            group_uuid:
          )
        end
        tools_were_called and type = :tool_input
        unless tools_were_called
          begin
            content = enable_command_completion do
              if prefill_prompt.present?
                text = prefill_prompt.gsub(/\n*\z/, '')
                self.prefill_prompt = nil
                Reline.pre_input_hook = -> { Reline.insert_text text }
              end
              Reline.readline(input_prompt, true)&.chomp
            end
          ensure
            Reline.pre_input_hook = nil
          end
        end
      rescue Interrupt
        if message = server_socket_message
          type           = message.type.full?(:to_sym) || :socket_input
          content        = message.content
          @parse_content = message.parse
          feedback color(112) { "Received a server socket message. Processing now…" }, type: :info
        else
          raise
        end
      end

      content = content.strip if content =~ %r(\A/[^/])

      if type == :terminal_input
        case next_action = handle_input(content)
        when :next
          next
        when :redo
          redo
        when String
          content = next_action
        end
      end

      unless type == :tool_input
        content = content.encode(invalid: :replace)

        content.present? or next

        parse_content? and content = parse_content(content, @images)

        messages << CamelChat::Message.new(
          role:        'user',
          sender_name: user_name,
          content:     ,
          images:      @images.dup,
          group_uuid:
        )

        runtime_information_inject(group_uuid:)
        trigger_inject(content, group_uuid:)
      end
      @images.clear
      handler = CamelChat::FollowChat.new(
        chat:     self,
        messages:,
        voice:    (voices.selected if voice.on?),
        group_uuid:
      )
      begin
        retried = false
        prepare_model(@model)
        model_has_no_vision = @model_metadata && !@model_metadata.can?('vision')
        sent_messages = messages.compacted_messages
        sent_messages = sent_messages.map {
          _1.dup.tap { |message|
            message.sender_name = nil
            message.group_uuid  = nil
            message.tool_calls  = nil
            message.thinking    = nil if think_strip.on?
            message.images      = nil if model_has_no_vision
          }
        }
        call_camel_chat(
          model:    @model,
          messages: sent_messages,
          options:  model_options,
          stream:   stream.on?,
          think:    ,
          tools:    ,
          &handler
        )
        store_messages_in_session
      rescue Camel::Errors::ContextSizeExceededError => e
        msg = "Prompt exceeds the model's context window. " \
              "Try /conversation compact or /conversation clean."
        log(:debug, "Server said: #{e.message}", data: { backtrace: e.backtrace })
        log(:warn, msg, warn: true, data: { n_ctx: e.n_ctx, n_prompt_tokens: e.n_prompt_tokens } )
      rescue Camel::Errors::BadRequestError
        if (think? || tools_support.on?) && !retried
          msg = "Error in think mode/with tool support, switch both off and retry."
          log(:warn, msg, warn: true)
          sleep 1
          think_mode.selected  = 'disabled'
          tools_support.set false
          retried = true
          retry
        else
          raise
        end
      rescue Camel::Errors::SocketError, Camel::Errors::TimeoutError => e
        log(:warn, "Connection to engine lost (#{e.class.name.split('::').last}). Try again.")
      end

      case type
      when :socket_input
        server_socket_message&.disconnect
      when :socket_input_with_response
        if message = handler.messages.last
          server_socket_message.respond({ role: message.role, content: message.content })
        end
        server_socket_message&.disconnect
      end
    rescue Camel::Errors::TimeoutError
      msg = "Currently lost connection to engine server and cannot send command."
      log(:warn, msg, warn: true)
    rescue Interrupt
      feedback("Type /quit to quit.")
    ensure
      self.server_socket_message = nil
    end
    0
  rescue CamelChat::CamelChatQuitError
    feedback("Goodbye.")
  rescue ComplexConfig::AttributeMissing, ComplexConfig::ConfigurationSyntaxError => e
    log(:error, e)
    fix_config(e)
  ensure
    session_close
  end

  # The base_url method returns the engine server URL from command-line options
  # or environment configuration.
  #
  # @return [String] the base URL used for connecting to the engine API
  def base_url
    @opts[?u] || CC::CAMEL::URL
  end

  # The connect_engine method establishes a connection to the engine API server.
  #
  # This method initializes a new Camel::Client instance with configured timeouts
  # and connection parameters, then verifies that the connected server meets the
  # minimum required API version (0.9.0). It sets the @engine instance
  # variable to the configured client and stores the version in @server_version.
  #
  # @return [Camel::Client] the configured engine client instance
  def connect_engine
    connect_message(base_url:)
    @server_version = nil
    @engine = Camel::Client.new(
      connect_timeout: config.timeouts.connect_timeout?,
      read_timeout:    config.timeouts.read_timeout?,
      write_timeout:   config.timeouts.write_timeout?,
      base_url:        ,
      debug:           ,
      user_agent:
    )
    log(:info, "Connection established", data: {
      base_url:, provider: @engine.provider
    })
    connect_message_done
    @engine
  end

  # The setup_documents method initializes the document processing pipeline by
  # configuring the embedding model and database connection.
  # It then loads specified documents into the system and returns the
  # configured document collection.
  #
  # @return [ Documentrix::Documents, NULL ] the initialized document
  #   collection if embedding is enabled, otherwise NULL
  def setup_documents
    if embedding.on?
      @embedding_model         = config.embedding.model.id
      @embedding_model_options = config.embedding.model.options.to_h
      ensure_model_present(@embedding_model, engine: embedding_engine)
      collection = initial_collection
      @documents = Documentrix::Documents.new(
        client:            embedding_engine,
        model:             @embedding_model,
        model_options:     @embedding_model_options,
        embedding_length:  config.embedding.model.embedding_length,
        database_filename: config.embedding.database_filename || @camel_chat_config.database_path,
        collection:        ,
        cache:             configure_cache,
        redis_url:         CC::CAMEL::REDIS::URL?,
        debug:
      )
    else
      NULL
    end
  end

  # Establishes a dedicated engine connection for embedding operations.
  #
  # When CC::CAMEL::EMBEDDING_URL is configured, creates a separate
  # Camel::Client targeting that host so the embedding model can run
  # on a different machine (e.g. a GPU box running audio.cpp alongside
  # the embedding model) while the chat model stays on the primary
  # engine server.
  #
  # @return [Camel::Client, nil] the embedding client, or nil when no
  #   dedicated embedding URL is configured
  def connect_embedding_engine
    if base_url = CC::CAMEL::EMBEDDING_URL?
      connect_message(base_url:, prefix: 'embedding ')
      @embedding_engine = Camel::Client.new(
        connect_timeout: config.timeouts.connect_timeout?,
        read_timeout:    config.timeouts.read_timeout?,
        write_timeout:   config.timeouts.write_timeout?,
        base_url:        ,
        debug:           ,
        user_agent:
      )
      log(:info, "Embedding connection established", data: {
        base_url:, provider: @embedding_engine.provider
      })
      connect_message_done
      @embedding_engine
    end
  end

  # Adds documents from command line arguments to the document collection.
  #
  # Processes a list of document paths or URLs, handling both local files and
  # remote resources.
  #
  # @param document_list [Array<String>] List of document paths or URLs to process
  #
  # @example Adding local files
  #   add_documents_from_argv(['/path/to/file1.txt', '/path/to/file2.pdf'])
  #
  # @example Adding remote URLs
  #   add_documents_from_argv(['https://example.com/page1', 'http://example.com/page2'])
  #
  # @example Mixed local and remote
  #   add_documents_from_argv(['/local/file.txt', 'https://remote.com/document'])
  #
  # @note Empty entries in the document list will trigger a collection clear operation
  # @note Documents are processed in batches of 25 to manage memory usage
  # @note Progress is reported to STDOUT during processing
  def add_documents_from_argv(document_list)
    if document_list.any?(&:empty?)
      feedback("Clearing collection #{bold{collection}}.", type: :info)
      documents.clear
      document_list.reject!(&:empty?)
    end
    unless document_list.empty?
      document_list.map! do |doc|
        if doc =~ %r(\Ahttps?://)
          doc
        else
          File.expand_path(doc)
        end
      end
      feedback("Collection #{bold{collection}}: Adding #{document_list.size} documents…", type: :info)
      count = 1
      document_list.each_slice(25) do |docs|
        docs.each do |doc|
          fetch_source(doc) do |doc_io|
            embed_source(doc_io, doc, count:)
          end
          count += 1
        end
      end
    end
  end

  # The setup_cache method initializes and returns a Redis cache instance with
  # expiring keys if a Redis URL is configured.
  #
  # @return [ CamelChat::RedisCache, nil ] the configured Redis
  #   cache instance or nil if no URL is set.
  def setup_cache
    if url = CC::CAMEL::REDIS::EXPIRING_URL?
      ex = CC::CAMEL::REDIS::EXPIRING_RETENTION
      CamelChat::RedisCache.new(
        prefix: 'Expiring-',
        url:    ,
        ex:
      )
    end
  end

  # Enables tab completion for chat commands within the interactive session
  #
  # Temporarily replaces the current Reline completion procedure with a custom
  # one that provides command completion based on the chat help message.
  #
  # @param block [Proc] The block to execute with enhanced tab completion
  #   enabled
  #
  # @return [Object] The return value of the executed block
  def enable_command_completion(&block)
    old = Reline.completion_proc
    Reline.autocompletion = true
    Reline.completion_proc = -> input, pre {
      before = [ pre, input ].join
      case before
      when %r(^/)
        start = [ pre, input ].join(' ').strip.gsub(/\s+/, ' ')
        command_completions.select { _1.start_with?(start) }
      when %r((./\S*))
        CamelChat::Utils::PathCompleter.new(pre, input).complete
      end
    }
    block.()
  ensure
    Reline.completion_proc = old
  end
end
