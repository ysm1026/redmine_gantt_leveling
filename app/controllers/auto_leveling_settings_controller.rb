# frozen_string_literal: true

class AutoLevelingSettingsController < ApplicationController
  before_action :find_project
  before_action :authorize

  def show
    @setting = AutoLevelingSetting.find_or_initialize_for(@project)
    @versions = @project.shared_versions.open.to_a
    @trackers = @project.trackers.to_a
    @assignees = @project.assignable_users.to_a
    @logs = AutoLevelingLog.for_project(@project).recent.limit(20)
  end

  def update
    @setting = AutoLevelingSetting.find_or_initialize_for(@project)

    @setting.enabled = params[:auto_leveling_setting][:enabled] == '1'
    @setting.schedule_type = params[:auto_leveling_setting][:schedule_type]
    @setting.execution_time = params[:auto_leveling_setting][:execution_time]
    @setting.day_of_week = params[:auto_leveling_setting][:day_of_week].presence&.to_i
    @setting.day_of_month = params[:auto_leveling_setting][:day_of_month].presence&.to_i
    @setting.notify_on_failure = params[:auto_leveling_setting][:notify_on_failure] == '1'

    # Parse filter conditions
    @setting.filter_conditions = {
      'version_id' => params[:auto_leveling_setting][:filter_conditions][:version_id].presence,
      'tracker_id' => params[:auto_leveling_setting][:filter_conditions][:tracker_id].presence,
      'assigned_to_id' => params[:auto_leveling_setting][:filter_conditions][:assigned_to_id].presence
    }.compact

    # Parse sort keys
    sort_keys = []
    if params[:auto_leveling_setting][:sort_keys].present?
      params[:auto_leveling_setting][:sort_keys].each do |_, key_data|
        next if key_data[:key].blank?
        sort_keys << {
          'key' => key_data[:key],
          'order' => key_data[:order] || 'desc'
        }
      end
    end
    @setting.sort_keys = sort_keys.presence

    if @setting.save
      flash[:notice] = l(:notice_auto_leveling_settings_saved)
      redirect_to project_auto_leveling_setting_path(@project)
    else
      @versions = @project.shared_versions.open.to_a
      @trackers = @project.trackers.to_a
      @assignees = @project.assignable_users.to_a
      @logs = AutoLevelingLog.for_project(@project).recent.limit(20)
      render :show
    end
  end

  def run_now
    @setting = AutoLevelingSetting.find_or_initialize_for(@project)

    begin
      result = @setting.execute_leveling
      flash[:notice] = l(:notice_leveling_completed, count: result[:count])
    rescue => e
      flash[:error] = l(:error_leveling_failed, message: e.message)
    end

    redirect_to project_auto_leveling_setting_path(@project)
  end

  private

  def find_project
    @project = Project.find(params[:project_id])
  rescue ActiveRecord::RecordNotFound
    render_404
  end
end
