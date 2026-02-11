# frozen_string_literal: true

namespace :redmine do
  namespace :gantt_leveling do
    desc 'Run automatic leveling for all enabled projects'
    task run_auto_leveling: :environment do
      puts "Starting automatic leveling at #{Time.current}..."

      settings = AutoLevelingSetting.enabled
      success_count = 0
      failure_count = 0

      settings.find_each do |setting|
        if setting.should_run_at?(Time.current)
          begin
            puts "  Running leveling for project: #{setting.project.identifier}"
            result = setting.execute_leveling
            puts "    Success: #{result[:count]} issues updated"
            success_count += 1
          rescue => e
            puts "    Failed: #{e.message}"
            failure_count += 1
          end
        end
      end

      puts "Completed. Success: #{success_count}, Failed: #{failure_count}"
    end

    desc 'Run leveling for a specific project'
    task :run_for_project, [:project_identifier] => :environment do |t, args|
      project_identifier = args[:project_identifier]

      unless project_identifier.present?
        puts "Usage: rake redmine:gantt_leveling:run_for_project[project_identifier]"
        exit 1
      end

      project = Project.find_by(identifier: project_identifier)
      unless project
        puts "Project not found: #{project_identifier}"
        exit 1
      end

      puts "Running leveling for project: #{project.name}..."

      setting = AutoLevelingSetting.find_or_initialize_for(project)

      begin
        result = setting.execute_leveling
        puts "Success: #{result[:count]} issues updated"
      rescue => e
        puts "Failed: #{e.message}"
        exit 1
      end
    end

    desc 'Show auto leveling settings for all projects'
    task show_settings: :environment do
      settings = AutoLevelingSetting.includes(:project).order('projects.identifier')

      if settings.empty?
        puts "No auto leveling settings configured."
      else
        puts "Auto Leveling Settings:"
        puts "-" * 60

        settings.each do |setting|
          puts "Project: #{setting.project.identifier}"
          puts "  Enabled: #{setting.enabled ? 'Yes' : 'No'}"
          puts "  Schedule: #{setting.schedule_description}"
          puts "  Last Run: #{setting.last_executed_at || 'Never'}"
          puts "  Last Status: #{setting.last_execution_status || 'N/A'}"
          puts ""
        end
      end
    end
  end
end
