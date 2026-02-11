# frozen_string_literal: true

class CreateWorkingHolidayGroups < ActiveRecord::Migration[6.1]
  def change
    create_table :working_holiday_groups do |t|
      t.string :name, null: false
      t.text :description

      t.timestamps
    end

    add_index :working_holiday_groups, :name, unique: true
  end
end
