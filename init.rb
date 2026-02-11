# frozen_string_literal: true

# Add lib to load path
plugin_lib_path = File.expand_path('../lib', __FILE__)
$LOAD_PATH.unshift(plugin_lib_path) unless $LOAD_PATH.include?(plugin_lib_path)

require 'redmine_gantt_leveling'

# Apply patches to Redmine models (using require_dependency for eager loading)
require_dependency 'principal'
require_dependency 'user'
require_dependency 'issue_query'
User.send(:include, RedmineGanttLeveling::UserPatch) unless User.included_modules.include?(RedmineGanttLeveling::UserPatch)
IssueQuery.send(:include, RedmineGanttLeveling::IssueQueryPatch) unless IssueQuery.included_modules.include?(RedmineGanttLeveling::IssueQueryPatch)

Redmine::Plugin.register :redmine_gantt_leveling do
  name 'Gantt Leveling'
  author 'Redmine Gantt Leveling Team'
  description 'A plugin for automatic Gantt chart leveling - compacts gaps between tasks'
  version '1.0.0'
  url 'https://github.com/ysm1026/redmine_gantt_leveling'
  author_url 'https://github.com/ysm1026'

  requires_redmine version_or_higher: '5.0'

  # Project module
  project_module :gantt_leveling do
    permission :gantt_leveling, {
      gantt_leveling: [:index, :preview, :execute, :undo, :new_query, :create_query, :edit_query, :update_query, :destroy_query],
      work_orders: [:index, :update_all],
      auto_leveling_settings: [:show, :update, :run_now]
    }, require: :member

    permission :manage_working_holiday_groups, {
      working_holiday_groups: [:index, :show, :new, :create, :edit, :update, :destroy, :dates, :remove_date, :export, :import, :assign_users]
    }, require: :member
  end

  # Project menu - only visible when user has gantt_leveling permission
  menu :project_menu, :gantt_leveling,
       { controller: 'gantt_leveling', action: 'index' },
       caption: :label_gantt_leveling,
       after: :gantt,
       param: :project_id,
       if: proc { |project| User.current.allowed_to?(:gantt_leveling, project) }

  # Admin menu for working holiday groups
  menu :admin_menu, :working_holiday_groups,
       { controller: 'working_holiday_groups', action: 'index' },
       caption: :label_working_holiday_groups,
       html: { class: 'icon icon-calendar' }
end
