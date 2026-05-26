# frozen_string_literal: true

require "active_record"
require "sqlite3"

ActiveRecord::Base.establish_connection(adapter: "sqlite3", database: ":memory:")
ActiveRecord::Base.connection.execute("PRAGMA foreign_keys = ON")
ActiveRecord::Migration.verbose = false

ActiveRecord::Schema.define do
  create_table :subflag_flags, force: true do |t|
    t.string :key, null: false
    t.string :name, null: false
    t.text :description
    t.string :value_type, null: false
    t.boolean :enabled, null: false, default: true
    t.timestamps
  end
  add_index :subflag_flags, :key, unique: true

  create_table :subflag_flag_variants, force: true do |t|
    t.references :flag,
                 null: false,
                 index: true,
                 foreign_key: { to_table: :subflag_flags, on_delete: :cascade }
    t.string :name, null: false
    t.json :value, null: false
    t.boolean :is_default, null: false, default: false
    t.timestamps
  end
  add_index :subflag_flag_variants, [:flag_id, :name], unique: true

  create_table :subflag_segments, force: true do |t|
    t.string :key, null: false
    t.string :name, null: false
    t.text :description
    t.json :conditions, null: false
    t.timestamps
  end
  add_index :subflag_segments, :key, unique: true

  create_table :subflag_flag_targeting_rules, force: true do |t|
    t.references :flag,
                 null: false,
                 index: false,
                 foreign_key: { to_table: :subflag_flags, on_delete: :cascade }
    t.references :variant,
                 null: false,
                 index: true,
                 foreign_key: { to_table: :subflag_flag_variants, on_delete: :restrict }
    t.references :segment,
                 null: false,
                 index: true,
                 foreign_key: { to_table: :subflag_segments, on_delete: :restrict }
    t.integer :percentage
    t.integer :priority, null: false, default: 0
    t.boolean :enabled, null: false, default: true
    t.timestamps
  end
  add_index :subflag_flag_targeting_rules, [:flag_id, :priority]
end

# Load models after schema exists.
require_relative "../../app/models/subflag/record"
require_relative "../../app/models/subflag/flag"
require_relative "../../app/models/subflag/variant"
require_relative "../../app/models/subflag/segment"
require_relative "../../app/models/subflag/flag_targeting_rule"

RSpec.configure do |config|
  config.around(:each, :ar) do |example|
    ActiveRecord::Base.transaction do
      example.run
      raise ActiveRecord::Rollback
    end
  end
end
