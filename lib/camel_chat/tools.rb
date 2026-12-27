require 'shellwords'

# A module that provides tool registration and management for CamelChat.
#
# The Tools module serves as a registry for available tools that can be invoked
# during chat conversations. It maintains a collection of registered tools and
# provides methods for registering new tools and accessing the complete set of
# available tools for use in chat interactions.
module CamelChat::Tools
  class << self
    # The registered attribute reader
    #
    # @return [ Hash ] the registered tools hash containing all available tools
    #   (as class or instance).
    attr_accessor :registered

    # Returns the tool class for a registered tool name.
    #
    # @param name [String, #to_s] the registered tool name
    # @return [Class] the tool class
    # @raise [ArgumentError] if no tool with the given name is registered
    def registered_class(name)
      name = name.to_s
      registered.key?(name) or raise ArgumentError, 'tool %s not registered'
      tool = registered[name]
      if tool.is_a?(Class)
        tool
      else
        tool.class
      end
    end

    # Instantiates a registered tool, binding it to the given chat session.
    #
    # The registry stores tool classes (not instances). This method
    # produces a fresh instance with the chat reference injected via
    # `Concern#initialize(chat)`, making `self.chat` available for
    # config access and feedback during execution.
    #
    # @param name [String, #to_s] the registered tool name
    # @param chat [CamelChat::Chat] the chat session to bind
    # @return [CamelChat::Tools::Concern, nil] a tool instance, or nil
    #   if the tool is not registered
    def registered_tool(name, chat:)
      name = name.to_s
      case tool = registered[name]
      when NilClass
        nil
      when Class
        tool.new(chat)
      else
        tool
      end
    end

    # Registers a tool class in the registry.
    #
    # The class (not an instance) is stored. Instantiation is deferred
    # to `registered_tool(name, chat:)` at request time, so each
    # invocation gets a fresh instance bound to the current session.
    #
    # @param tool [Class] the tool class to register
    # @return [CamelChat::Tools] the current instance after registration
    # @raise [ArgumentError] if the tool has no `register_name` or is
    #   already registered
    def register(tool)
      name = tool.register_name.to_s
      name.present? or raise ArgumentError, 'tool needs a name'
      registered.key?(name) and
        raise ArgumentError, 'tool %s already registered' % name
      registered[name] = tool
      self
    end

    # Checks if a tool with the given name is registered.
    #
    # @param register_name [ String, #to_s ] the name of the tool to check
    #
    # @return [ TrueClass, FalseClass ] true if the tool is registered, false
    #   otherwise
    def registered?(register_name)
      registered.key?(register_name.to_s)
    end
  end

  self.registered = {}
end
require 'camel_chat/tools/concern'
require 'camel_chat/tools/browse'
require 'camel_chat/tools/compute_bmi'
require 'camel_chat/tools/copy_to_clipboard'
require 'camel_chat/tools/delete_file'
require 'camel_chat/tools/eval_ruby'
require 'camel_chat/tools/execute_grep'
require 'camel_chat/tools/execute_ri'
require 'camel_chat/tools/execute_shell'
require 'camel_chat/tools/execute_jira_twg'
require 'camel_chat/tools/execute_sem_ai'
require 'camel_chat/tools/execute_sentry'
require 'camel_chat/tools/forget'
require 'camel_chat/tools/list_directory'
require 'camel_chat/tools/lookup_gem_path'
require 'camel_chat/tools/generate_image'
require 'camel_chat/tools/generate_password'
require 'camel_chat/tools/get_current_weather'
require 'camel_chat/tools/get_cve'
require 'camel_chat/tools/get_endoflife'
require 'camel_chat/tools/get_ghr'
require 'camel_chat/tools/get_jira_issue'
require 'camel_chat/tools/get_location'
require 'camel_chat/tools/get_rfc'
require 'camel_chat/tools/get_time'
require 'camel_chat/tools/get_url'
require 'camel_chat/tools/lookup_group'
require 'camel_chat/tools/memorize'
require 'camel_chat/tools/move_file'
require 'camel_chat/tools/open_file_in_editor'
require 'camel_chat/tools/paste_from_clipboard'
require 'camel_chat/tools/paste_into_editor'
require 'camel_chat/tools/patch_file'
require 'camel_chat/tools/read_file'
require 'camel_chat/tools/resolve_tag'
require 'camel_chat/tools/search_knowledge'
require 'camel_chat/tools/roll_dice'
require 'camel_chat/tools/run_tests'
require 'camel_chat/tools/search_web'
require 'camel_chat/tools/write_file'
