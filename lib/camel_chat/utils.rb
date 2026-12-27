# A module that provides utility classes and methods for the CamelChat
# application.
#
# The Utils module serves as a namespace for various helper components that
# support the core functionality of CamelChat. It contains implementations for
# caching, interactive selection, content fetching, and file argument handling
# that are used throughout the application to provide robust and user-friendly
# features.
module CamelChat::Utils
end

require 'camel_chat/utils/redact'
require 'camel_chat/utils/analyze_directory'
require 'camel_chat/utils/audio_player'
require 'camel_chat/utils/backup'
require 'camel_chat/utils/cache_fetcher'
require 'camel_chat/utils/chooser'
require 'camel_chat/utils/excon_logger'
require 'camel_chat/utils/fetcher'
require 'camel_chat/utils/json_jsonl_io'
require 'camel_chat/utils/line_hash'
require 'camel_chat/utils/log_rotation'
require 'camel_chat/utils/log_viewer'
require 'camel_chat/utils/ordered_queue'
require 'camel_chat/utils/path_completer'
require 'camel_chat/utils/path_validator'
require 'camel_chat/utils/png_metadata_extractor'
require 'camel_chat/utils/strip_ansi'
require 'camel_chat/utils/tag_resolver'
require 'camel_chat/utils/utf8_converter'
require 'camel_chat/utils/value_formatter'
