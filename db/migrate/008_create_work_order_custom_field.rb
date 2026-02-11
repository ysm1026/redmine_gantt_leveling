# frozen_string_literal: true

class CreateWorkOrderCustomField < ActiveRecord::Migration[6.1]
  def up
    # Require the work order custom field module
    require_dependency 'redmine_gantt_leveling/work_order_custom_field'

    # Create the work order custom field if it doesn't exist
    unless RedmineGanttLeveling::WorkOrderCustomField.exists?
      RedmineGanttLeveling::WorkOrderCustomField.find_or_create
      puts "Created '#{RedmineGanttLeveling::WorkOrderCustomField::FIELD_NAME}' custom field"
    end
  end

  def down
    # Find and destroy the custom field
    field = IssueCustomField.find_by(name: '作業順')
    if field
      field.destroy
      puts "Removed '作業順' custom field"
    end
  end
end
