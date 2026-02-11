# frozen_string_literal: true

class CreateAutoLevelingSettings < ActiveRecord::Migration[6.1]
  def change
    create_table :auto_leveling_settings do |t|
      t.integer :project_id, null: false
      t.boolean :enabled, null: false, default: false
      t.string :schedule_type, null: false, default: 'daily'
      t.time :execution_time, null: false, default: '02:00'
      t.integer :day_of_week
      t.integer :day_of_month
      t.text :filter_conditions
      t.text :sort_keys
      t.boolean :notify_on_failure, default: true
      t.datetime :last_executed_at
      t.string :last_execution_status

      t.timestamps
    end

    add_index :auto_leveling_settings, :project_id, unique: true
  end
end
