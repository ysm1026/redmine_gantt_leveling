# frozen_string_literal: true

class GanttLevelingController < ApplicationController
  before_action :find_project
  before_action :authorize

  helper :issues
  helper :queries
  include QueriesHelper

  rescue_from Query::StatementInvalid, with: :query_statement_invalid

  def index
    # IssueQueryを使用（Redmine標準のretrieve_queryを流用）
    retrieve_query(IssueQuery, true, defaults: gantt_leveling_defaults)
    @query.project = @project

    # ガントレベリング固有パラメータをクエリから復元またはパラメータから取得
    @base_date = parse_base_date
    @sort_keys = parse_sort_keys(params[:sort_keys]) || @query.gantt_leveling_sort_keys

    # Parse Gantt zoom level (1-4, default 4 for most detailed view)
    @zoom_level = params[:zoom].present? ? [[params[:zoom].to_i, 1].max, 4].min : (@query.gantt_leveling_zoom || 4)
    @zoom_level = 4 if @zoom_level == 0

    # Parse Gantt period parameters
    @gantt_months = params[:months].present? ? params[:months].to_i : (@query.gantt_leveling_months || 6)
    @gantt_month_from = (params[:month].presence || Date.today.month).to_i
    @gantt_year_from = (params[:year].presence || Date.today.year).to_i

    # クエリにガントレベリング固有パラメータを保存（新規クエリ保存時に使用）
    if params[:set_filter]
      @query.gantt_leveling_base_date = @base_date
      @query.gantt_leveling_sort_keys = @sort_keys
      @query.gantt_leveling_zoom = @zoom_level
      @query.gantt_leveling_months = @gantt_months
    end

    # 後方互換性のためのインスタンス変数（旧UIで使用）
    @versions = @project.shared_versions.open.to_a
    @trackers = @project.trackers.to_a
    @assignees = @project.assignable_users.to_a

    # Get filtered and sorted issues for display
    begin
      @service = build_leveling_service
      flat_issues = @service.sorted_issues

      # 階層構造でソートし、各チケットのレベルを計算
      @issues, @issue_levels = build_hierarchy(flat_issues)
    rescue ArgumentError => e
      flash.now[:error] = e.message
      @issues = []
      @issue_levels = {}
    end

    # Generalグループの休日データを取得（ガントチャートのグリッド表示用）
    load_general_group_holidays
  end

  def preview
    begin
      # previewアクションでもretrieve_queryを呼び出してフィルタを復元
      retrieve_query(IssueQuery, true, defaults: gantt_leveling_defaults)
      @query.project = @project
      @base_date = parse_base_date
      @sort_keys = parse_sort_keys(params[:sort_keys]) || @query.gantt_leveling_sort_keys

      # カラム選択パラメータを明示的に処理
      apply_column_selection_params

      service = build_leveling_service
      @preview_results = service.preview
      @base_date = service.base_date

      # 階層構造を構築（level情報をJSONに含めるため）
      flat_issues = @preview_results.map { |r| r[:issue] }
      _, @issue_levels = build_hierarchy(flat_issues)

      respond_to do |format|
        format.html
        format.js
        format.json {
          render json: {
            success: true,
            results: serialize_preview_results(@preview_results),
            columns: serialize_selected_columns,
            # DEBUG: サーバー側のデバッグ情報
            debug: {
              params_query: params[:query]&.to_unsafe_h,
              params_c: params[:c],
              draw_selected_columns: @query.draw_selected_columns,
              column_names: @query.column_names,
              columns_count: @query.columns.count,
              column_names_from_columns: @query.columns.map(&:name)
            }
          }
        }
      end
    rescue RedmineGanttLeveling::CyclicDependencyError => e
      respond_to do |format|
        format.html do
          flash[:error] = l(:error_cyclic_dependency)
          redirect_to action: :index, project_id: @project.identifier
        end
        format.js { render js: "alert('#{j l(:error_cyclic_dependency)}');" }
        format.json { render json: { success: false, error: l(:error_cyclic_dependency) }, status: :unprocessable_entity }
      end
    rescue ArgumentError => e
      respond_to do |format|
        format.html do
          flash[:error] = e.message
          redirect_to action: :index, project_id: @project.identifier
        end
        format.js { render js: "alert('#{j e.message}');" }
        format.json { render json: { success: false, error: e.message }, status: :unprocessable_entity }
      end
    end
  end

  def execute
    begin
      # executeアクションでもretrieve_queryを呼び出してフィルタを復元
      retrieve_query(IssueQuery, true, defaults: gantt_leveling_defaults)
      @query.project = @project
      @base_date = parse_base_date
      @sort_keys = parse_sort_keys(params[:sort_keys]) || @query.gantt_leveling_sort_keys

      service = build_leveling_service
      result = service.execute

      # Save history for undo
      save_leveling_history(result[:results])

      respond_to do |format|
        format.html do
          flash[:notice] = l(:notice_leveling_completed, count: result[:count])
          redirect_to redirect_params_for_index
        end
        format.json { render json: { success: true, count: result[:count] } }
      end
    rescue RedmineGanttLeveling::CyclicDependencyError => e
      respond_to do |format|
        format.html do
          flash[:error] = l(:error_cyclic_dependency)
          redirect_to redirect_params_for_index
        end
        format.json { render json: { success: false, error: l(:error_cyclic_dependency) }, status: :unprocessable_entity }
      end
    rescue => e
      respond_to do |format|
        format.html do
          flash[:error] = l(:error_leveling_failed, message: e.message)
          redirect_to redirect_params_for_index
        end
        format.json { render json: { success: false, error: e.message }, status: :unprocessable_entity }
      end
    end
  end

  def undo
    history = LevelingHistory.where(project: @project).order(created_at: :desc).first

    if history.nil?
      respond_to do |format|
        format.html do
          flash[:warning] = l(:warning_no_history_to_undo)
          redirect_to redirect_params_for_index
        end
        format.json { render json: { success: false, error: l(:warning_no_history_to_undo) }, status: :unprocessable_entity }
      end
      return
    end

    begin
      restored_count = restore_from_history(history)
      history.destroy

      respond_to do |format|
        format.html do
          flash[:notice] = l(:notice_leveling_undone, count: restored_count)
          redirect_to redirect_params_for_index
        end
        format.json { render json: { success: true, count: restored_count } }
      end
    rescue => e
      respond_to do |format|
        format.html do
          flash[:error] = l(:error_undo_failed, message: e.message)
          redirect_to redirect_params_for_index
        end
        format.json { render json: { success: false, error: e.message }, status: :unprocessable_entity }
      end
    end
  end

  # カスタムクエリ編集機能
  def new_query
    @query = IssueQuery.new
    @query.project = @project
    @query.user = User.current
    @query.filters = gantt_leveling_defaults
    @query.build_from_params(params) if params[:f].present? || params[:op].present?
  end

  def create_query
    @query = IssueQuery.new
    @query.project = params[:query_is_for_all] ? nil : @project
    @query.user = User.current
    @query.build_from_params(params)

    # ガントレベリング固有パラメータを設定
    apply_gantt_leveling_params_to_query(@query)

    # クエリ属性を設定
    @query.name = params[:query][:name] if params[:query]
    @query.visibility = params[:query][:visibility].to_i if params[:query] && params[:query][:visibility]

    if @query.save
      flash[:notice] = l(:notice_successful_create)
      redirect_to project_gantt_leveling_index_path(@project, query_id: @query.id)
    else
      render action: 'new_query'
    end
  end

  def edit_query
    @query = IssueQuery.find(params[:query_id])
    return render_403 unless @query.editable_by?(User.current)

    @query.project = @project
  end

  def update_query
    @query = IssueQuery.find(params[:query_id])
    return render_403 unless @query.editable_by?(User.current)

    @query.project = params[:query_is_for_all] ? nil : @project
    @query.build_from_params(params)

    # ガントレベリング固有パラメータを設定
    apply_gantt_leveling_params_to_query(@query)

    # クエリ属性を更新
    @query.name = params[:query][:name] if params[:query]
    @query.visibility = params[:query][:visibility].to_i if params[:query] && params[:query][:visibility]

    if @query.save
      flash[:notice] = l(:notice_successful_update)
      redirect_to project_gantt_leveling_index_path(@project, query_id: @query.id)
    else
      render action: 'edit_query'
    end
  end

  def destroy_query
    @query = IssueQuery.find(params[:query_id])
    return render_403 unless @query.editable_by?(User.current)

    @query.destroy
    flash[:notice] = l(:notice_successful_delete)
    redirect_to project_gantt_leveling_index_path(@project)
  end

  private

  def find_project
    @project = Project.find(params[:project_id])
  rescue ActiveRecord::RecordNotFound
    render_404
  end

  def build_leveling_service
    # @queryが設定されている場合（indexアクションから）はそれを使用
    # preview/executeアクションからの場合はパラメータから直接取得
    if @query
      build_leveling_service_from_query
    else
      build_leveling_service_from_params
    end
  end

  def build_leveling_service_from_query
    # IssueQueryからフィルタ条件を抽出してサービスに渡す
    filter_options = extract_filter_options_from_query(@query)

    RedmineGanttLeveling::LevelingService.new(
      project: @project,
      query: @query,
      version_ids: filter_options[:version_ids],
      version_op: filter_options[:version_op],
      tracker_ids: filter_options[:tracker_ids],
      tracker_op: filter_options[:tracker_op],
      assigned_to_ids: filter_options[:assigned_to_ids],
      assigned_to_op: filter_options[:assigned_to_op],
      base_date: @base_date,
      sort_keys: @sort_keys
    )
  end

  def build_leveling_service_from_params
    RedmineGanttLeveling::LevelingService.new(
      project: @project,
      version_ids: Array(params[:version_ids]).select(&:present?),
      version_op: params[:version_op].presence || '*',
      tracker_ids: Array(params[:tracker_ids]).select(&:present?),
      tracker_op: params[:tracker_op].presence || '*',
      assigned_to_ids: Array(params[:assigned_to_ids]).select(&:present?),
      assigned_to_op: params[:assigned_to_op].presence || '*',
      base_date: params[:base_date].present? ? Date.parse(params[:base_date]) : Date.today,
      sort_keys: parse_sort_keys(params[:sort_keys])
    )
  end

  def extract_filter_options_from_query(query)
    filters = query.filters || {}
    {
      version_ids: extract_filter_values(filters, 'fixed_version_id'),
      version_op: extract_filter_operator(filters, 'fixed_version_id'),
      tracker_ids: extract_filter_values(filters, 'tracker_id'),
      tracker_op: extract_filter_operator(filters, 'tracker_id'),
      assigned_to_ids: extract_filter_values(filters, 'assigned_to_id'),
      assigned_to_op: extract_filter_operator(filters, 'assigned_to_id')
    }
  end

  def extract_filter_values(filters, field)
    return [] unless filters[field]

    values = filters[field][:values] || []
    values.select(&:present?)
  end

  def extract_filter_operator(filters, field)
    return '*' unless filters[field]

    filters[field][:operator] || '*'
  end

  def gantt_leveling_defaults
    # デフォルトフィルター: 工数が設定されている、完了していないチケット
    {
      'estimated_hours' => { operator: '*', values: [''] },
      'status_id' => { operator: 'o', values: [''] }
    }
  end

  def parse_base_date
    if params[:base_date].present?
      Date.parse(params[:base_date])
    elsif @query.gantt_leveling_base_date
      @query.gantt_leveling_base_date
    else
      Date.today
    end
  rescue ArgumentError
    Date.today
  end

  def parse_sort_keys(sort_keys_param)
    return nil if sort_keys_param.blank?

    keys = []
    # sort_keys_param comes as Hash like {"0" => {"key" => "priority", "order" => "desc"}, ...}
    sort_keys_param.each do |_index, key_data|
      next if key_data['key'].blank? && key_data[:key].blank?
      keys << {
        key: key_data['key'].presence || key_data[:key],
        order: key_data['order'].presence || key_data[:order] || 'asc'
      }
    end
    keys.presence
  end

  def apply_column_selection_params
    # query[draw_selected_columns]パラメータを処理
    if params[:query].present? && params[:query][:draw_selected_columns].present?
      @query.draw_selected_columns = params[:query][:draw_selected_columns] == '1'
    end

    # c[]パラメータからカラムを設定
    if params[:c].present? && @query.draw_selected_columns
      @query.column_names = params[:c]
    end

    Rails.logger.info "=== apply_column_selection_params ==="
    Rails.logger.info "params[:query]: #{params[:query].inspect}"
    Rails.logger.info "params[:c]: #{params[:c].inspect}"
    Rails.logger.info "@query.draw_selected_columns: #{@query.draw_selected_columns}"
    Rails.logger.info "@query.column_names: #{@query.column_names.inspect}"
    Rails.logger.info "@query.columns: #{@query.columns.map(&:name).inspect}"
  end

  def serialize_preview_results(results)
    # Get selected columns for preview (excluding unavailable ones)
    unavailable_columns = [:id, :done_ratio, :description, :last_notes]
    selected_columns = @query.draw_selected_columns ? @query.columns.reject { |c| unavailable_columns.include?(c.name) } : []

    results.map do |r|
      # Get predecessor issue IDs (issues that this issue follows/depends on)
      predecessor_ids = r[:issue].relations_to
        .select { |rel| rel.relation_type == IssueRelation::TYPE_PRECEDES }
        .map(&:issue_from_id)

      # Build column values for this issue
      column_values = {}
      selected_columns.each do |column|
        column_values[column.name.to_s] = column_value_for_preview(column, r[:issue])
      end

      {
        issue_id: r[:issue_id],
        subject: r[:issue].subject,
        assigned_to_name: r[:issue].assigned_to&.name,
        predecessor_ids: predecessor_ids,
        parent_id: r[:issue].parent_id,
        level: @issue_levels[r[:issue_id]] || 0,
        old_start_date: r[:old_start_date]&.to_s,
        new_start_date: r[:new_start_date]&.to_s,
        old_due_date: r[:old_due_date]&.to_s,
        new_due_date: r[:new_due_date]&.to_s,
        remaining_work_start_date: r[:remaining_work_start_date]&.to_s,
        estimated_completion_date: r[:estimated_completion_date]&.to_s,  # 作業終了見込日
        done_ratio: r[:issue].done_ratio || 0,
        status_name: r[:issue].status.name,
        estimated_hours: r[:issue].estimated_hours,
        column_values: column_values
      }
    end
  end

  def column_value_for_preview(column, issue)
    value = column.value_object(issue)
    case value
    when User
      value.name
    when Project
      value.name
    when Array
      value.map { |v| v.respond_to?(:name) ? v.name : v.to_s }.join(', ')
    when TrueClass
      l(:general_text_Yes)
    when FalseClass
      l(:general_text_No)
    when Date
      format_date(value)
    when Time
      format_time(value)
    when NilClass
      ''
    else
      value.respond_to?(:name) ? value.name : value.to_s
    end
  end

  def serialize_selected_columns
    return [] unless @query.draw_selected_columns

    unavailable_columns = [:id, :done_ratio, :description, :last_notes]
    @query.columns.reject { |c| unavailable_columns.include?(c.name) }.map do |column|
      {
        name: column.name.to_s,
        caption: column.caption
      }
    end
  end

  def save_leveling_history(results)
    return if results.empty?

    # Delete old histories (keep only 5)
    old_histories = LevelingHistory.where(project: @project).order(created_at: :desc).offset(4)
    old_histories.destroy_all if old_histories.any?

    # Create new history
    history = LevelingHistory.create!(
      project: @project,
      user: User.current,
      executed_at: Time.current
    )

    results.each do |r|
      LevelingHistoryItem.create!(
        leveling_history: history,
        issue_id: r[:issue_id],
        old_start_date: r[:old_start_date],
        old_due_date: r[:old_due_date],
        new_start_date: r[:new_start_date],
        new_due_date: r[:new_due_date]
      )
    end
  end

  def restore_from_history(history)
    count = 0
    Issue.transaction do
      history.leveling_history_items.each do |item|
        issue = Issue.find_by(id: item.issue_id)
        next unless issue

        issue.start_date = item.old_start_date
        issue.due_date = item.old_due_date
        issue.save!
        count += 1
      end
    end
    count
  end

  # リダイレクト時にフィルタとオプションのパラメータを保持する
  def redirect_params_for_index
    redirect_params = {
      controller: 'gantt_leveling',
      action: :index,
      project_id: @project.identifier,
      set_filter: '1'
    }

    # フィルタパラメータを保持
    if params[:f].present?
      redirect_params[:f] = params[:f]
    end
    if params[:op].present?
      redirect_params[:op] = params[:op]
    end
    if params[:v].present?
      redirect_params[:v] = params[:v]
    end

    # ガントレベリング固有パラメータを保持
    redirect_params[:base_date] = params[:base_date] if params[:base_date].present?
    redirect_params[:sort_keys] = params[:sort_keys] if params[:sort_keys].present?

    # ガント表示パラメータを保持
    redirect_params[:zoom] = params[:zoom] if params[:zoom].present?
    redirect_params[:months] = params[:months] if params[:months].present?
    redirect_params[:month] = params[:month] if params[:month].present?
    redirect_params[:year] = params[:year] if params[:year].present?

    # カラム選択パラメータを保持
    if params[:query].present? && params[:query][:draw_selected_columns].present?
      redirect_params[:query] = { draw_selected_columns: params[:query][:draw_selected_columns] }
    end
    redirect_params[:c] = params[:c] if params[:c].present?

    redirect_params
  end

  # チケットを階層構造でソートし、各チケットのレベルを計算
  # @param issues [Array<Issue>] フラットなチケット配列（ソート済み）
  # @return [Array<Array<Issue>, Hash<Integer, Integer>>] ソート済み配列とレベルマップ
  #
  # 注意: 入力配列のソート順（作業順、優先度等）を維持しながら階層構造を構築する
  def build_hierarchy(issues)
    return [[], {}] if issues.empty?

    # 元のソート順を保持するためのインデックスマップ
    original_order = issues.each_with_index.to_h { |issue, idx| [issue.id, idx] }

    # チケットIDをキーにしたマップを作成
    issue_map = issues.index_by(&:id)

    # 親IDでグループ化（元のソート順を維持）
    children_map = issues.group_by(&:parent_id)

    # ルートチケット（親がないか、親がフィルタ外）を特定し、元のソート順でソート
    root_issues = issues.select { |i| i.parent_id.nil? || !issue_map.key?(i.parent_id) }
                        .sort_by { |i| original_order[i.id] }

    # 階層順にソートし、レベルを計算
    sorted_issues = []
    issue_levels = {}

    # 再帰的にツリーを構築（子チケットも元のソート順を維持）
    build_tree = lambda do |parent_id, level|
      children = (children_map[parent_id] || []).sort_by { |i| original_order[i.id] }
      children.each do |issue|
        sorted_issues << issue
        issue_levels[issue.id] = level
        build_tree.call(issue.id, level + 1)
      end
    end

    # ルートチケットから開始（level 0）
    root_issues.each do |issue|
      sorted_issues << issue
      issue_levels[issue.id] = 0
      build_tree.call(issue.id, 1)
    end

    [sorted_issues, issue_levels]
  end

  # Generalグループの休日データを取得
  def load_general_group_holidays
    general_group = WorkingHolidayGroup.find_general
    return @general_holidays = [] unless general_group

    # ガント表示期間を計算
    gantt_months = @gantt_months || 6
    gantt_month_from = @gantt_month_from || Date.today.month
    gantt_year_from = @gantt_year_from || Date.today.year
    gantt_date_from = Date.new(gantt_year_from, gantt_month_from, 1)
    gantt_date_to = (gantt_date_from >> gantt_months) - 1

    # Generalグループの休日を取得
    @general_holidays = general_group.working_holiday_dates
      .holidays
      .where(date: gantt_date_from..gantt_date_to)
      .pluck(:date)
      .map(&:to_s)
  end

  # パラメータからクエリにフィルタとオプションを復元
  def restore_query_from_params(query)
    query.build_from_params(params) if params[:f].present? || params[:op].present?

    # ガントレベリング固有パラメータを設定
    apply_gantt_leveling_params_to_query(query)

    # カラム選択を設定
    if params[:query].present? && params[:query][:draw_selected_columns].present?
      query.draw_selected_columns = params[:query][:draw_selected_columns] == '1'
    end
    query.column_names = params[:c] if params[:c].present?
  end

  # ガントレベリング固有パラメータをクエリに適用
  def apply_gantt_leveling_params_to_query(query)
    query.gantt_leveling_base_date = parse_base_date_from_params
    query.gantt_leveling_sort_keys = parse_sort_keys(params[:sort_keys])
    query.gantt_leveling_zoom = params[:zoom].present? ? params[:zoom].to_i : 4
    query.gantt_leveling_months = params[:months].present? ? params[:months].to_i : 6
  end

  # パラメータから基準日を解析
  def parse_base_date_from_params
    if params[:base_date].present?
      Date.parse(params[:base_date])
    else
      Date.today
    end
  rescue ArgumentError
    Date.today
  end
end
