# frozen_string_literal: true

module RedmineGanttLeveling
  VERSION = '1.0.0'

  class << self
    def setup
      # Setup code to run when plugin is loaded
    end
  end
end

# Require sub-modules
require 'redmine_gantt_leveling/hooks'
require 'redmine_gantt_leveling/work_order_custom_field'
require 'redmine_gantt_leveling/general_group_manager'
require 'redmine_gantt_leveling/calendar_service'
require 'redmine_gantt_leveling/dependency_service'
require 'redmine_gantt_leveling/leveling_service'
require 'redmine_gantt_leveling/user_patch'
