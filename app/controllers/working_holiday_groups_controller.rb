# frozen_string_literal: true

class WorkingHolidayGroupsController < ApplicationController
  layout 'admin'

  before_action :require_admin
  before_action :find_group, only: [:show, :edit, :update, :destroy, :dates, :add_date, :remove_date, :assign_users, :update_users]

  def index
    @groups = WorkingHolidayGroup.includes(:working_holiday_dates, :users).ordered
  end

  def show
    @dates = @group.working_holiday_dates.ordered
    @users = @group.users
  end

  def new
    @group = WorkingHolidayGroup.new
  end

  def create
    @group = WorkingHolidayGroup.new(group_params)
    if @group.save
      flash[:notice] = l(:notice_working_holiday_group_created)
      redirect_to working_holiday_groups_path
    else
      render :new
    end
  end

  def edit
  end

  def update
    if @group.update(group_params)
      flash[:notice] = l(:notice_working_holiday_group_updated)
      redirect_to working_holiday_groups_path
    else
      render :edit
    end
  end

  def destroy
    if @group.general_group?
      flash[:error] = l(:error_cannot_delete_general_group)
    else
      @group.destroy
      flash[:notice] = l(:notice_working_holiday_group_deleted)
    end
    redirect_to working_holiday_groups_path
  end

  def dates
    @dates = @group.working_holiday_dates.ordered
    @working_dates = @dates.working_days
    @holiday_dates = @dates.holidays
  end

  def add_date
    date_type = params[:date_type].presence || WorkingHolidayDate::DATE_TYPE_WORKING
    date = @group.working_holiday_dates.build(
      date: params[:date],
      memo: params[:memo],
      date_type: date_type
    )
    if date.save
      notice_key = date_type == WorkingHolidayDate::DATE_TYPE_HOLIDAY ? :notice_holiday_date_added : :notice_working_holiday_date_added
      flash[:notice] = l(notice_key)
    else
      flash[:error] = date.errors.full_messages.join(', ')
    end
    redirect_to dates_working_holiday_group_path(@group)
  end

  def remove_date
    date = @group.working_holiday_dates.find(params[:date_id])
    date.destroy
    flash[:notice] = l(:notice_working_holiday_date_removed)
    redirect_to dates_working_holiday_group_path(@group)
  end

  def assign_users
    @available_users = User.active.sorted
    @assigned_user_ids = @group.user_ids

    # 全ユーザーの現在のグループを取得
    @user_groups = {}
    UserWorkingHolidayGroup.includes(:working_holiday_group).where(user_id: @available_users.map(&:id)).each do |uwg|
      @user_groups[uwg.user_id] = uwg.working_holiday_group
    end
  end

  def update_users
    user_ids = (params[:user_ids] || []).map(&:to_i)

    ActiveRecord::Base.transaction do
      # このグループから外すユーザー
      @group.user_working_holiday_groups.where.not(user_id: user_ids).destroy_all

      # 新しく追加するユーザー（他グループからの移動含む）
      user_ids.each do |user_id|
        # 既存の他グループへの所属を削除（1ユーザー1グループ制限）
        UserWorkingHolidayGroup.where(user_id: user_id).where.not(working_holiday_group_id: @group.id).destroy_all

        # このグループに追加
        @group.user_working_holiday_groups.find_or_create_by(user_id: user_id)
      end
    end

    flash[:notice] = l(:notice_users_assigned)
    redirect_to working_holiday_group_path(@group)
  end

  def export
    @groups = WorkingHolidayGroup.includes(:working_holiday_dates).ordered
    send_data generate_csv, filename: "working_holiday_groups_#{Date.today}.csv", type: 'text/csv'
  end

  def import
    if params[:file].present?
      begin
        import_csv(params[:file])
        flash[:notice] = l(:notice_import_successful)
      rescue StandardError => e
        flash[:error] = e.message
      end
    end
    redirect_to working_holiday_groups_path
  end

  private

  def find_group
    @group = WorkingHolidayGroup.find(params[:id])
  rescue ActiveRecord::RecordNotFound
    render_404
  end

  def group_params
    params.require(:working_holiday_group).permit(:name)
  end

  def generate_csv
    require 'csv'
    CSV.generate do |csv|
      csv << ['Group Name', 'Date', 'Type', 'Memo']
      @groups.each do |group|
        if group.working_holiday_dates.empty?
          csv << [group.name, '', '', '']
        else
          group.working_holiday_dates.each do |date|
            csv << [group.name, date.date.to_s, date.date_type, date.memo]
          end
        end
      end
    end
  end

  def import_csv(file)
    require 'csv'
    CSV.foreach(file.path, headers: true) do |row|
      group_name = row['Group Name'] || row[0]
      date_str = row['Date'] || row[1]
      date_type = row['Type'] || row[2] || WorkingHolidayDate::DATE_TYPE_WORKING
      memo = row['Memo'] || row[3]

      next if group_name.blank?

      group = WorkingHolidayGroup.find_or_create_by!(name: group_name)

      if date_str.present?
        date = Date.parse(date_str)
        group.working_holiday_dates.find_or_create_by!(date: date) do |d|
          d.date_type = date_type
          d.memo = memo
        end
      end
    end
  end
end
