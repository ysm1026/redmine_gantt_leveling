# frozen_string_literal: true

class CreateAutoLevelingLogs < ActiveRecord::Migration[6.1]
  def change
    create_table :auto_leveling_logs do |t|
      t.integer :auto_leveling_setting_id, null: false
      t.datetime :executed_at, null: false
      t.boolean :success, null: false, default: false
      t.integer :issues_count, default: 0
      t.text :message

      t.timestamps
    end

    add_index :auto_leveling_logs, :auto_leveling_setting_id
    add_index :auto_leveling_logs, [:auto_leveling_setting_id, :executed_at], name: 'index_auto_leveling_logs_on_setting_and_time'
  end
end
