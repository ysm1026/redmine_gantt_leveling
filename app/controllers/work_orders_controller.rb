# frozen_string_literal: true

class WorkOrdersController < ApplicationController
  before_action :find_project
  before_action :authorize

  helper :issues
  helper :queries

  def index
    @work_order_field = RedmineGanttLeveling::WorkOrderCustomField.find_or_create

    # Get issues with their work order values
    @issues = Issue.where(project: @project)
                   .where.not(estimated_hours: nil)
                   .joins(:status)
                   .where(issue_statuses: { is_closed: false })
                   .includes(:tracker, :priority, :assigned_to, :custom_values)
                   .order(Arel.sql("(SELECT value FROM custom_values WHERE custom_values.customized_type = 'Issue' AND custom_values.customized_id = issues.id AND custom_values.custom_field_id = #{@work_order_field.id}) DESC NULLS LAST"))
  end

  def update_all
    @work_order_field = RedmineGanttLeveling::WorkOrderCustomField.find_or_create
    updated_count = 0

    Issue.transaction do
      params[:work_orders].each do |issue_id, work_order|
        issue = Issue.find_by(id: issue_id, project: @project)
        next unless issue

        issue.custom_field_values = { @work_order_field.id => work_order.presence }
        if issue.save
          updated_count += 1
        end
      end
    end

    flash[:notice] = l(:notice_work_orders_updated, count: updated_count)
    redirect_to project_work_orders_path(@project)
  rescue => e
    flash[:error] = l(:error_work_orders_update_failed, message: e.message)
    redirect_to project_work_orders_path(@project)
  end

  private

  def find_project
    @project = Project.find(params[:project_id])
  rescue ActiveRecord::RecordNotFound
    render_404
  end
end
