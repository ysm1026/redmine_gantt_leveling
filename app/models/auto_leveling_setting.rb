# frozen_string_literal: true

class AutoLevelingSetting < ActiveRecord::Base
  belongs_to :project

  SCHEDULE_TYPES = %w[daily weekly monthly].freeze
  DAYS_OF_WEEK = (0..6).to_a.freeze  # 0 = Sunday, 6 = Saturday
  DAYS_OF_MONTH = (1..28).to_a.freeze

  validates :project, presence: true
  validates :schedule_type, inclusion: { in: SCHEDULE_TYPES }, allow_nil: true
  validates :day_of_week, inclusion: { in: DAYS_OF_WEEK }, allow_nil: true
  validates :day_of_month, inclusion: { in: DAYS_OF_MONTH }, allow_nil: true

  serialize :filter_conditions, coder: JSON
  serialize :sort_keys, coder: JSON

  scope :enabled, -> { where(enabled: true) }
  scope :for_project, ->(project) { where(project: project) }

  def self.find_or_initialize_for(project)
    find_or_initialize_by(project: project)
  end

  def execution_hour
    execution_time&.hour || 2
  end

  def execution_minute
    execution_time&.min || 0
  end

  def schedule_description
    return l(:label_disabled) unless enabled?

    case schedule_type
    when 'daily'
      l(:label_schedule_daily, time: execution_time_str)
    when 'weekly'
      l(:label_schedule_weekly, day: day_of_week_name, time: execution_time_str)
    when 'monthly'
      l(:label_schedule_monthly, day: day_of_month, time: execution_time_str)
    else
      l(:label_not_configured)
    end
  end

  def execution_time_str
    format('%02d:%02d', execution_hour, execution_minute)
  end

  def day_of_week_name
    return nil unless day_of_week
    I18n.l(Date.commercial(2000, 1, day_of_week == 0 ? 7 : day_of_week), format: '%A')
  end

  def should_run_at?(time)
    return false unless enabled?
    return false unless schedule_type.present?

    case schedule_type
    when 'daily'
      time.hour == execution_hour && time.min == execution_minute
    when 'weekly'
      time.wday == (day_of_week || 0) &&
        time.hour == execution_hour &&
        time.min == execution_minute
    when 'monthly'
      time.day == (day_of_month || 1) &&
        time.hour == execution_hour &&
        time.min == execution_minute
    else
      false
    end
  end

  def build_leveling_service
    options = {
      project: project,
      base_date: Date.today
    }

    if filter_conditions.present?
      options[:version_id] = filter_conditions['version_id'] if filter_conditions['version_id'].present?
      options[:tracker_id] = filter_conditions['tracker_id'] if filter_conditions['tracker_id'].present?
      options[:assigned_to_id] = filter_conditions['assigned_to_id'] if filter_conditions['assigned_to_id'].present?
    end

    if sort_keys.present? && sort_keys.is_a?(Array)
      options[:sort_keys] = sort_keys.map { |k| k.symbolize_keys }
    end

    RedmineGanttLeveling::LevelingService.new(options)
  end

  def execute_leveling
    service = build_leveling_service
    result = service.execute

    # Update last execution info
    update!(
      last_executed_at: Time.current,
      last_execution_status: 'success'
    )

    # Log execution
    AutoLevelingLog.create!(
      auto_leveling_setting: self,
      executed_at: Time.current,
      success: true,
      issues_count: result[:count],
      message: I18n.t(:notice_leveling_completed, count: result[:count])
    )

    result
  rescue => e
    # Update last execution info
    update!(
      last_executed_at: Time.current,
      last_execution_status: 'failed'
    )

    # Log failure
    AutoLevelingLog.create!(
      auto_leveling_setting: self,
      executed_at: Time.current,
      success: false,
      issues_count: 0,
      message: e.message
    )

    # Send notification if enabled
    if notify_on_failure
      notify_failure(e.message)
    end

    raise e
  end

  private

  def notify_failure(message)
    # Send email to project managers
    project.users.select { |u| u.allowed_to?(:gantt_leveling, project) }.each do |user|
      begin
        # Note: This requires a custom mailer method to be implemented
        # For now, just log the failure
        Rails.logger.warn "[AutoLeveling] Failed for project #{project.identifier}: #{message}"
      rescue => e
        Rails.logger.error "[AutoLeveling] Failed to send notification: #{e.message}"
      end
    end
  end
end
