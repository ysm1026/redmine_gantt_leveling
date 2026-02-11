# frozen_string_literal: true

module RedmineGanttLeveling
  # Manages the Work Order custom field for Gantt leveling
  # This field allows users to specify the processing order of issues during leveling
  class WorkOrderCustomField
    FIELD_NAME = '作業順'

    class << self
      # Find or create the work order custom field
      # @return [IssueCustomField] the work order custom field
      def find_or_create
        find || create
      end

      # Find the existing work order custom field
      # @return [IssueCustomField, nil] the field if it exists, nil otherwise
      def find
        IssueCustomField.find_by(name: FIELD_NAME)
      end

      # Check if the work order custom field exists
      # @return [Boolean] true if the field exists
      def exists?
        IssueCustomField.exists?(name: FIELD_NAME)
      end

      private

      def create
        cf = IssueCustomField.create!(
          name: FIELD_NAME,
          field_format: 'int',
          is_for_all: true,
          is_filter: true,
          is_required: false,
          searchable: false,
          min_length: 0,  # Minimum value: 0 (no negative values allowed)
          max_length: nil,
          default_value: '',
          visible: true,
          editable: true
        )
        # Associate with all trackers so it appears on issue forms
        cf.tracker_ids = Tracker.pluck(:id)
        cf.save!
        cf
      end
    end
  end
end
