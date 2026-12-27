Sequel.migration do
  change do
    alter_table :sessions do
      add_column :context_length, :integer, null: false, default: 8192
    end
  end
end
