Sequel.migration do
  change do
    create_table :models do
      primary_key :id
      String :engine_id, null: false, unique: true
      String :name
      Text :capabilities # JSON-encoded array, e.g. ["tools","thinking"]
      Text :modalities # JSON-encoded array, e.g. ["vision","video"]
      Text :thinking # JSON-encoded array, e.g. ["low","medium","xhigh"]
      Integer :context_length
      DateTime :created_at, default: Sequel::CURRENT_TIMESTAMP, null: false
      DateTime :updated_at, default: Sequel::CURRENT_TIMESTAMP, null: false
    end
  end
end
