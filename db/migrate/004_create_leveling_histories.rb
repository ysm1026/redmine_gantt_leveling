# frozen_string_literal: true

class CreateLevelingHistories < ActiveRecord::Migration[6.1]
  def change
    create_table :leveling_histories do |t|
      t.integer :project_id, null: false
      t.integer :user_id, null: false
      t.datetime :executed_at, null: false
      t.integer :issue_count, null: false, default: 0

      t.datetime :created_at, null: false
    end

    add_index :leveling_histories, :project_id
    add_index :leveling_histories, :user_id
    add_index :leveling_histories, [:project_id, :executed_at]
  end
end
