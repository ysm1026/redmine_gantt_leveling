# frozen_string_literal: true

module RedmineGanttLeveling
  class Hooks < Redmine::Hook::ViewListener
    # Hook to add assets to the page header
    def view_layouts_base_html_head(context = {})
      stylesheet_link_tag('gantt_leveling', plugin: 'redmine_gantt_leveling') +
        javascript_include_tag('gantt_leveling', plugin: 'redmine_gantt_leveling')
    end
  end
end
