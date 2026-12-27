Sequel.migration do
  change do
    alter_table :models do
      add_column :engine_url_prefix, String
    end
  end
end
