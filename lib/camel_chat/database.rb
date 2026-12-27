# The CamelChat::Database module is responsible for managing the
# application's persistence layer, including the initialization
# of the database connection and the dynamic loading of models.
module CamelChat::Database
  # This module serves as the primary namespace and organized container for all
  # Sequel-based database models used throughout the application.
  #
  # This namespace acts as a central registry, grouping all persistent
  # entities—such as `Session`, `Favourite`, and `ModelOptions`—into a
  # single, logical structure. This organization ensures that all data
  # models are easily discoverable and logically separated from the
  # database initialization logic.
  module Models
  end

  # Bootstraps the database layer by establishing a connection, running
  # migrations, and dynamically loading all models.
  #
  # This method performs the following sequence:
  # 1. Identifies the SQLite database path within the XDG state directory.
  # 2. Establishes a connection using `Sequel` and assigns it to
  #    the `CamelChat::DB` constant.
  # 3. Executes the database migrations via
  #    `CamelChat::Database::Models::Migrations.run`.
  # 4. Iteratively requires all Ruby files found in the
  #    `database/models/` directory, ensuring the migration file itself is skipped.
  def self.setup_models
    db_path = CC::XDG_STATE_HOME.join('settings.db').expand_path

    url = 'sqlite://' + db_path.to_path
    db_log = CC::CAMEL::CHAT::LOG::DATABASE
    db_log.dirname.mkpath
    logger = Logger.new(db_log)
    logger.level = Logger::WARN
    unless CamelChat.const_defined?('DB')
      CamelChat.const_set('DB', Sequel.connect(url, logger:))
    end

    # Load and apply migrations first
    require_relative 'database/migrations'
    CamelChat::Database::Models::Migrations.run(CamelChat::DB)

    # Load the rest of the models
    Pathname.new(__dir__).glob('database/models/*.rb').map do |file|
      next if file.basename.to_s == 'migrations.rb'
      require file
      CamelChat::Database::Models.const_get(
        Pathname.new(file).basename.sub_ext('').to_path.camelize
      )
    end
  end
end
require 'sequel/plugins/serialization'
require 'camel_chat/database/duplicatable'
require 'camel_chat/database/generic_object'
require 'camel_chat/database/json_columns'
require 'camel_chat/database/row_locking'

# Register the :json_go serialization format: deserializes into a
# {CamelChat::Database::GenericObject}, serializes via its to_hash.
# Must run before any model declares `plugin :serialization, :json_go`.
Sequel::Plugins::Serialization.register_format(
  :json_go,
  CamelChat::Database::GenericObject.method(:dump),
  CamelChat::Database::GenericObject.method(:load)
)
