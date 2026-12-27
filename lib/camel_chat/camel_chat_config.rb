require 'pathname'

# A configuration class for managing CamelChat settings and file paths.
#
# This class handles the initialization and management of configuration files
# for the CamelChat application. It provides methods for setting up default
# configurations, determining appropriate file paths for config and cache
# directories, and managing the loading and creation of configuration files
# based on XDG standards.
#
# @example Initializing with a custom configuration file
#   config = CamelChat::CamelChatConfig.new('/path/to/custom/config.yml')
#
# @example Accessing default configuration paths
#   config = CamelChat::CamelChatConfig.new
#   config.default_config_path # => Path to the default configuration file
#   config.config_dir_path     # => Path to the configuration directory
#   config.state_home_path     # => Path to the cache directory
#   config.database_path       # => Path to the documents database file
class CamelChat::CamelChatConfig
  include ComplexConfig
  include FileUtils

  # Path to the default config
  DEFAULT_CONFIG_PATH = Pathname.new(__FILE__).dirname.
    join('camel_chat_config/default_config.yml')

  # Content of the default config
  DEFAULT_CONFIG = File.read(DEFAULT_CONFIG_PATH)

  # The initialize method sets up the configuration file path and ensures the
  # cache directory exists.
  # It attempts to load configuration from the specified filename or uses a
  # default path.
  # If the configuration file is missing and the default path is used, it
  # creates the necessary directory structure and writes a default
  # configuration file.
  #
  # @param filename [ String, nil ] the path to the configuration file
  def initialize(filename = nil)
    @filename = filename || default_path
    state_home_path.mkpath
    @config = Provider.config(@filename, '⚙️')
    retried = false
  rescue ConfigurationFileMissing
    if @filename == default_path && !retried
      retried = true
      mkdir_p config_dir_path.to_s
      File.secure_write(default_path, DEFAULT_CONFIG)
      retry
    else
      raise
    end
  end

  # The filename reader returns the name of the file associated with this instance.
  attr_reader :filename

  # The config reader returns the configuration object for the chat instance.
  #
  # @return [ ComplexConfig::Settings ] the configuration object
  attr_reader :config

  # The default_config_path method returns the path to the default
  # configuration file.
  #
  # @return [ String ] the path to the default configuration file
  def default_config_path
    DEFAULT_CONFIG_PATH
  end

  # The default_path method constructs the full path to the default
  # configuration file.
  #
  # @return [ Pathname ] a Pathname object representing the path to the
  #   config.yml file within the configuration directory
  def default_path
    config_dir_path + 'config.yml'
  end

  # The config_dir_path method returns the path to the camel_chat
  # configuration directory by combining the XDG config home directory with the
  # 'camel_chat' subdirectory.
  #
  # @return [ Pathname ] the pathname object representing the configuration
  #   directory
  def config_dir_path
    CC::XDG_CONFIG_HOME
  end

  # Returns the path to the state directory, where the documents database for
  # RAG is stored.
  #
  # @return [String] the path to the state directory
  def state_home_path
    CC::XDG_STATE_HOME
  end

  # The database_path method constructs the full path to the documents database
  # file by joining the cache directory path with the filename 'documents.db'.
  #
  # @return [ Pathname ] the full path to the documents database file
  def database_path
    state_home_path + 'documents.db'
  end

  # The diff_tool method returns the preferred diff tool command.
  # It checks for the DIFF_TOOL environment variable and falls back to
  # 'vimdiff' if not set.
  #
  # @return [ String ] the command name of the diff tool to be used
  def diff_tool
    CC::DIFF_TOOL?
  end
end
