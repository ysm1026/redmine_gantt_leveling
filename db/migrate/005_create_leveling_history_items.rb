# frozen_string_literal: true

class CreateLevelingHistoryItems < ActiveRecord::Migration[6.1]
  def change
    create_table :leveling_history_items do |t|
      t.integer :leveling_history_id, null: false
      t.integer :issue_id, null: false
      t.date :old_start_date
      t.date :new_start_date
      t.date :old_due_date
      t.date :new_due_date
    end

    add_index :leveling_history_items, :leveling_history_id
    add_index :leveling_history_items, :issue_id
  end
end
