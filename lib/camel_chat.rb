# The main module namespace for the CamelChat application.
#
# This module serves as the root namespace for all components of the CamelChat
# Ruby gem, providing access to core classes, utilities, and configuration
# management for interacting with engine language models through a terminal
# interface.
#
# All public classes and modules are namespaced under this module.
module CamelChat
  # Base error class for all CamelChat‑specific exceptions.
  #
  # This class inherits from `StandardError` and serves as the superclass
  # for all other error types raised by the library.  By rescuing
  # `CamelChatError` callers can catch any library‑specific failure
  # without swallowing unrelated `StandardError` subclasses.
  class CamelChatError < StandardError
  end

  # Error raised when a path is outside the allowed whitelist.
  #
  # The error carries the offending `#path` as an attribute so that
  # callers can log or display the problematic location.
  class InvalidPathError < CamelChatError
    # @!attribute [r] path
    #   @return [String] The path that caused the error.
    attr_accessor :path
  end

  # Error raised when a required configuration or setting is missing.
  class ConfigMissingError < CamelChatError
  end

  # Exception raised when a tool's logic determines that the arguments provided
  # within a tool call (the payload) are invalid, missing, or malformed.
  #
  # Unlike {::ArgumentError}, which typically indicates an issue with the
  # method's signature call, {ToolFunctionArgumentError} specifically
  # targets the data provided by the LLM/caller for the tool's execution.
  class ToolFunctionArgumentError < CamelChatError
  end

  # Error raised when an HTTP request returns a non‑200 status code.
  class HTTPError < CamelChatError
    # @!attribute [r] status
    #   @return [Integer] the HTTP status code that caused the error.
    attr_accessor :status
  end

  # Error raised when a system command fails to execute.
  #
  # This is typically raised by {CamelChat::Utils::Fetcher.execute} when an
  # exception occurs during the shell command execution process.
  class ExecuteError < CamelChatError
  end

  # UnknownModelError is raised when a requested model cannot be found or does
  # not exist on the engine server.
  class UnknownModelError < CamelChatError
  end

  # CamelChatQuitError is raised to signal a graceful shutdown of the
  # application.
  #
  # This is typically raised by {CamelChat::Chat#quit_app} or other commands
  # that need to terminate the main interaction loop cleanly.
  class CamelChatQuitError < CamelChatError
  end

  # Raised when a compaction operation fails, e.g. the LLM returns an
  # empty or unusable summary, or the context window is too small to
  # accommodate the summarization prompt.
  class CompactionError < CamelChatError
  end

  # Raised when a Vim server operation fails, either because the server
  # is not running or a remote command returned a non-zero exit status.
  #
  # Inherits from {CamelChatQuitError} so that the tool-call rescue
  # handlers can distinguish it from generic chat errors while still
  # propagating through the same exit path.
  class VimError < CamelChatQuitError
  end

  # Raised when a sandboxed Ruby evaluation (via `eval_ruby`) fails.
  #
  # Carries the interpreter `#version`, the command's `#stdout`,
  # and the process `#exit_status` for structured diagnostics in the
  # tool-call rescue handler.
  class RubyEvalError < CamelChatError
    # @!attribute [r] stdout
    #   @return [String, nil] the command's stdout output
    # @!attribute [r] version
    #   @return [String, nil] the Ruby version used for evaluation
    # @!attribute [r] exit_status
    #   @return [Integer, nil] the process exit status
    attr_reader :stdout, :version, :exit_status

    # @param message [String] the error description
    # @param stdout [String, nil] the command's stdout output
    # @param version [String, nil] the Ruby version used
    # @param exit_status [Integer, nil] the process exit status
    def initialize(message, stdout: nil, version: nil, exit_status: nil)
      super(message)
      @stdout      = stdout
      @version     = version
      @exit_status = exit_status
    end
  end

  # Regular expression defining the allowed characters for collection names.
  #
  # Matches alphanumeric characters, underscores, hyphens, and dots.
  # Explicitly excludes slashes and other shell metacharacters to prevent
  # path traversal and parsing issues.
  #
  # @return [Regexp] the pattern for validating collection identifiers
  COLLECTION_NAME_REGEXP = /[-\w\.]+/

  class << self
    # @!attribute [w] test_mode
    #   @return [Boolean] test_mode Whether test mode is enabled.
    #     Suppresses interactive prompts during seeding.
    attr_writer :test_mode

    # Checks whether test mode is enabled.
    #
    # When true, `AppState.seed` skips the interactive
    # `confirm?` prompt and auto-accepts new prompt fingerprints.
    #
    # @return [Boolean] true if test mode is enabled
    def test_mode?
      !!@test_mode
    end
  end
  self.test_mode = false
end

require 'camel'
require 'json/generic_object'
require 'documentrix'
require 'unix_socks'
require 'infobar'
require 'sequel'
require 'camel_chat/version'
require 'camel_chat/feedback'
require 'camel_chat/uuid_v7'
require 'camel_chat/utils'
require 'camel_chat/links_set'
require 'camel_chat/http_handling'
require 'camel_chat/redis_cache'
require 'camel_chat/message_format'
require 'camel_chat/pager'
require 'camel_chat/camel_chat_config'
require 'camel_chat/message'
require 'camel_chat/follow_chat'
require 'camel_chat/switches'
require 'camel_chat/state_selectors'
require 'camel_chat/message_list'
require 'camel_chat/context_window_sniffer'
require 'camel_chat/model_handling'
require 'camel_chat/asr'
require 'camel_chat/invidious'
require 'camel_chat/parsing'
require 'camel_chat/source_fetching'
require 'camel_chat/web_searching'
require 'camel_chat/dialog'
require 'camel_chat/think_control'
require 'camel_chat/context_usage'
require 'camel_chat/information'
require 'camel_chat/message_output'
require 'camel_chat/clipboard'
require 'camel_chat/vim'
require 'camel_chat/document_cache'
require 'camel_chat/history'
require 'camel_chat/server_socket'
require 'camel_chat/kramdown_ansi'
require 'camel_chat/tts'
require 'camel_chat/file_editing'
require 'camel_chat/conversation'
require 'camel_chat/input_content'
require 'camel_chat/message_editing'
require 'camel_chat/location_handling'
require 'camel_chat/cc'
require 'camel_chat/tools'
require 'camel_chat/tool_calling'
require 'camel_chat/tool_call_processor'
require 'camel_chat/config_handling'
require 'camel_chat/personae_management'
require 'camel_chat/commands'
require 'camel_chat/logging'
require 'camel_chat/database'
require 'camel_chat/session_management'
require 'camel_chat/collection_search'
require 'camel_chat/rag_handling'
require 'camel_chat/favourites_management'
require 'camel_chat/prompt_handling'
require 'camel_chat/system_prompt_management'
require 'camel_chat/prompt_management'
require 'camel_chat/compaction'
require 'camel_chat/generation'
require 'camel_chat/token_estimator'
require 'camel_chat/say'
require 'camel_chat/chat'
