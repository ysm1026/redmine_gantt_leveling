# frozen_string_literal: true

module RedmineGanttLeveling
  class LevelingService
    HOURS_PER_DAY = 8.0
    BATCH_SIZE = 100
    # 遅延タスク判定を有効にするかどうか（falseの場合、遅延タスクも通常タスクとして平準化）
    ENABLE_DELAYED_TASK_DETECTION = false

    attr_reader :project, :base_date, :sort_keys

    def initialize(options = {})
      @project = options[:project]
      # Support both single value (backward compat) and array (multiple selection)
      @version_ids = normalize_ids(options[:version_ids] || options[:version_id])
      @version_op = options[:version_op] || '='
      @tracker_ids = normalize_ids(options[:tracker_ids] || options[:tracker_id])
      @tracker_op = options[:tracker_op] || '='
      @assigned_to_ids = normalize_ids(options[:assigned_to_ids] || options[:assigned_to_id])
      @assigned_to_op = options[:assigned_to_op] || '='
      @base_date = options[:base_date] || Date.today
      @sort_keys = options[:sort_keys] || default_sort_keys
      @enable_delayed_task_detection = options.fetch(:enable_delayed_task_detection, ENABLE_DELAYED_TASK_DETECTION)

      validate_base_date!

      @calendar_cache = {}
      @work_order_field = WorkOrderCustomField.find
      @closed_status_ids = nil
    end

    # Normalize IDs to array format
    def normalize_ids(value)
      return [] if value.blank?
      Array(value).map(&:to_s).select(&:present?)
    end

    # Get filtered issues based on criteria
    def filtered_issues
      scope = Issue.where(project: @project)

      # Filter by version if specified (supports multiple selection and operators)
      scope = apply_filter(scope, :fixed_version_id, @version_ids, @version_op)

      # Filter by tracker if specified (supports multiple selection and operators)
      scope = apply_filter(scope, :tracker_id, @tracker_ids, @tracker_op)

      # Filter by assignee if specified (supports multiple selection and operators)
      scope = apply_filter(scope, :assigned_to_id, @assigned_to_ids, @assigned_to_op)

      # Exclude issues without estimated hours
      scope = scope.where.not(estimated_hours: nil)

      # Exclude closed issues (cache the query)
      scope = scope.where.not(status_id: closed_status_ids)

      # Optimized eager loading for dependency resolution and sorting
      scope.includes(:priority, :assigned_to, :relations_to)
           .includes(custom_values: :custom_field)
           .references(:priorities)
    end

    # Apply filter with operator support (* for all, = for equals, ! for not equals)
    def apply_filter(scope, field, ids, operator)
      # Skip filter when operator is '*' (all) or no ids selected
      return scope if operator == '*' || ids.blank?

      case operator
      when '!'
        # Not equals - exclude issues with these values
        scope.where.not(field => ids)
      else
        # Equals (default) - include only issues with these values
        scope.where(field => ids)
      end
    end

    # Get closed status IDs (cached)
    def closed_status_ids
      @closed_status_ids ||= IssueStatus.where(is_closed: true).pluck(:id)
    end

    # Get issues sorted by priority
    def sorted_issues
      issues = filtered_issues.to_a
      sort_issues(issues)
    end

    # Calculate total effort in days (without considering progress)
    # Used for due_date calculation: due_date = start_date + total_effort_days
    def total_effort_days(issue)
      return 0 if issue.estimated_hours.nil? || issue.estimated_hours <= 0
      issue.estimated_hours / HOURS_PER_DAY
    end

    # Calculate remaining effort in days (considering progress)
    # Used for estimated_completion_date calculation
    def remaining_effort_days(issue)
      return 0 if issue.estimated_hours.nil? || issue.estimated_hours <= 0

      total_days = issue.estimated_hours / HOURS_PER_DAY
      done_ratio = issue.done_ratio || 0
      progress_days_decimal = total_days * (done_ratio / 100.0)
      progress_days_int = progress_days_decimal.floor

      # 残工数 = 工数 - 進捗日数（整数）
      [total_days - progress_days_int, 0].max
    end

    # Calculate progress end date (現在の進捗日)
    # 現在の進捗日 = 開始日 + floor(工数 × 進捗率) - 1
    # ※開始日分を1日引く
    def progress_end_date(issue, start_date, calendar)
      return start_date if issue.estimated_hours.nil? || issue.estimated_hours <= 0

      done_ratio = issue.done_ratio || 0
      return start_date if done_ratio <= 0

      total_days = issue.estimated_hours / HOURS_PER_DAY
      progress_days_decimal = total_days * (done_ratio / 100.0)
      progress_days_int = progress_days_decimal.floor

      return start_date if progress_days_int <= 0

      # 現在の進捗日 = 開始日 + 進捗日数 - 1（開始日分を1日引く）
      calendar.add_working_days(start_date, progress_days_int - 1)
    end

    # Get calendar service for a user
    def calendar_for(user)
      @calendar_cache[user&.id] ||= CalendarService.new(user)
    end

    # Get work order value for an issue (public for view access)
    def get_work_order(issue)
      return nil unless @work_order_field

      cv = issue.custom_values.find { |v| v.custom_field_id == @work_order_field.id }
      cv&.value.present? ? cv.value.to_i : nil
    end

    # Preview leveling results without applying changes
    #
    # Leveling Logic Priority:
    # 1. Dependencies (highest) - Successor starts after predecessor completes
    # 2. Work Order - Custom field value (higher value = earlier processing)
    # 3. Priority - Redmine priority (higher priority = earlier processing)
    # 4. Issue ID - Ascending order (creation order)
    #
    # Resource Leveling:
    # - Same assignee's issues are scheduled sequentially (no overlap)
    # - Start date = MAX(dependency constraint, assignee availability, base_date)
    def preview
      issues = sorted_issues
      return [] if issues.empty?

      # Preload working holiday dates for all assignees to avoid N+1 queries
      assignees = issues.map(&:assigned_to).compact.uniq
      CalendarService.preload_for_users(assignees)

      begin
        # Build dependency service for predecessor lookup
        dependency_service = DependencyService.new(issues)
        if dependency_service.has_cyclic_dependency?
          raise CyclicDependencyError.new
        end

        # 作業順を考慮しながら依存関係の制約を満たす処理
        #
        # アルゴリズム:
        # - 全タスクを作業順（sorted_issues）でループ
        # - 各タスクの依存先（predecessor）が未計算なら、先に依存先を再帰的に計算
        # - これにより、依存関係の制約を満たしつつ、可能な限り作業順を優先する
        #
        # 例: #1275(依存なし), #1276(依存なし), #1277(#1275の後), #1279(依存なし)
        #     作業順でループ → #1275処理 → #1276処理 → #1277処理(依存先#1275は計算済み) → #1279処理

        calculated_dates = {}
        assignee_next_available = {}

        issues.each do |issue|
          next if calculated_dates[issue.id]  # 既に計算済みならスキップ（再帰で先に処理された場合）
          calculate_issue_dates(issue, dependency_service, calculated_dates, assignee_next_available, update_assignee_available: true)
        end

        # 元のソート順（優先度順）で結果を返す
        results = issues.map { |issue| calculated_dates[issue.id][:result] }

        results
      ensure
        # Clear preloaded cache to free memory
        CalendarService.clear_preloaded_cache
      end
    end

    # Execute leveling and save changes
    def execute
      results = preview
      return { count: 0, results: [] } if results.empty?

      # Filter to only changed issues for saving
      changed_results = results.select { |r| r[:changed] }
      return { count: 0, results: results } if changed_results.empty?

      # Build a map of new dates for quick lookup (only changed issues)
      new_dates = changed_results.each_with_object({}) do |result, hash|
        hash[result[:issue_id]] = {
          start_date: result[:new_start_date],
          due_date: result[:new_due_date]
        }
      end

      Issue.transaction do
        # Process in batches for better memory management with large datasets
        new_dates.keys.each_slice(BATCH_SIZE) do |issue_ids|
          # Batch load fresh issues to avoid optimistic locking issues
          Issue.where(id: issue_ids).find_each do |issue|
            dates = new_dates[issue.id]
            save_issue_with_retry(issue, dates[:start_date], dates[:due_date])
          end
        end
      end

      { count: changed_results.size, results: results }
    end

    private

    # Save issue with retry logic for optimistic locking conflicts
    MAX_RETRIES = 3

    def save_issue_with_retry(issue, start_date, due_date, retries = 0)
      issue.start_date = start_date
      issue.due_date = due_date
      issue.save!
    rescue ActiveRecord::StaleObjectError
      if retries < MAX_RETRIES
        # Reload the issue and retry
        issue.reload
        save_issue_with_retry(issue, start_date, due_date, retries + 1)
      else
        raise
      end
    end

    def validate_base_date!
      if @base_date < Date.today
        raise ArgumentError, I18n.t('error_past_base_date')
      end
    end

    def default_sort_keys
      [
        { key: 'work_order', order: 'desc' },
        { key: 'priority', order: 'desc' },
        { key: 'issue_id', order: 'asc' }
      ]
    end

    def sort_issues(issues)
      issues.sort do |a, b|
        compare_issues(a, b)
      end
    end

    def compare_issues(a, b)
      @sort_keys.each do |sort_config|
        result = compare_by_key(a, b, sort_config[:key], sort_config[:order])
        return result unless result == 0
      end
      0
    end

    def compare_by_key(a, b, key, order)
      value_a = issue_sort_value(a, key)
      value_b = issue_sort_value(b, key)

      # Handle nil values - nil goes to the end
      if value_a.nil? && value_b.nil?
        return 0
      elsif value_a.nil?
        return 1
      elsif value_b.nil?
        return -1
      end

      result = value_a <=> value_b
      order == 'desc' ? -result : result
    end

    def issue_sort_value(issue, key)
      case key
      when 'priority'
        issue.priority&.position
      when 'work_order'
        get_work_order(issue)
      when 'start_date'
        issue.start_date
      when 'due_date'
        issue.due_date
      when 'issue_id'
        issue.id
      when 'assigned_to'
        issue.assigned_to&.name
      else
        nil
      end
    end

    # calculate_issue_dates: チケットの日付を計算する
    #
    # @param issue [Issue] 計算対象のチケット
    # @param dependency_service [DependencyService] 依存関係サービス
    # @param calculated_dates [Hash] 計算済み日付のキャッシュ
    # @param assignee_next_available [Hash] 担当者ごとの次の空き日
    # @param update_assignee_available [Boolean] assignee_next_availableを更新するかどうか
    #   - true: 優先度順での通常処理（担当者の空きを更新）
    #   - false: 再帰呼び出し（依存先の日付計算のみ、担当者の空きは更新しない）
    def calculate_issue_dates(issue, dependency_service, calculated_dates, assignee_next_available, update_assignee_available: true)
      # 既に計算済みの場合
      if calculated_dates[issue.id]
        # 担当者の空きを更新する必要がある場合は更新
        # （Pass 1で再帰的に計算された親タスクが、Pass 2で処理される場合）
        if update_assignee_available && issue.assigned_to
          completion_date = calculated_dates[issue.id][:estimated_completion_date]
          current_available = assignee_next_available[issue.assigned_to_id]
          if current_available.nil? || completion_date > current_available
            assignee_next_available[issue.assigned_to_id] = completion_date
          end
        end
        return calculated_dates[issue.id][:result]
      end

      calendar = calendar_for(issue.assigned_to)

      original_start_date = issue.start_date || @base_date
      original_due_date = issue.due_date

      # 遅延タスクの判定: 期日 < 基準日（フラグがONの場合のみ）
      is_delayed = @enable_delayed_task_detection && original_due_date && original_due_date < @base_date

      if is_delayed
        # 遅延タスク: 開始日・期日は変更せず、終了見込み日のみ計算
        # 目的: 遅延したタスクを可視化するため
        new_start_date = original_start_date
        new_due_date = original_due_date

        # 終了見込み日の計算（遅延タスク用）
        # 進捗がある場合: 基準日 + 残工数
        # 進捗0%の場合: 基準日 + 工数 - 1
        total_days = total_effort_days(issue)
        remaining_days = remaining_effort_days(issue)
        remaining_days_int = remaining_days.ceil
        remaining_days_int = [remaining_days_int, 1].max if remaining_days > 0

        done_ratio = issue.done_ratio || 0
        if done_ratio > 0
          # 進捗あり: 基準日 + 残工数
          estimated_completion_date = calendar.add_working_days(@base_date, remaining_days_int - 1)
        else
          # 進捗0%: 基準日 + 工数 - 1
          total_days_int = [total_days.ceil, 1].max
          estimated_completion_date = calendar.add_working_days(@base_date, total_days_int - 1)
        end

        current_progress_date = progress_end_date(issue, original_start_date, calendar)

        Rails.logger.info "[LEVELING DEBUG] Issue ##{issue.id}: DELAYED TASK - keeping original dates (start=#{original_start_date}, due=#{original_due_date}), estimated_completion=#{estimated_completion_date}"
      else
        # 通常タスク: 平準化処理を適用

        # Calculate the effective start date (base_date or dependency/resource constraint)
        candidate_dates = [@base_date]

        # 1. Dependency constraint: Start after all predecessors complete
        #    Use estimated_completion_date instead of due_date for leveling
        #    依存先がまだ計算されていない場合は先に再帰的に計算する
        predecessors = dependency_service.predecessor_issues(issue)
        if predecessors.any?
          predecessors.each do |pred|
            unless calculated_dates[pred.id]
              # 依存先を先に計算（再帰呼び出し、担当者の空きは更新しない）
              calculate_issue_dates(pred, dependency_service, calculated_dates, assignee_next_available, update_assignee_available: false)
            end
          end

          max_predecessor_completion = predecessors.map do |pred|
            calculated_dates[pred.id]&.dig(:estimated_completion_date) || pred.due_date
          end.compact.max

          if max_predecessor_completion
            candidate_dates << calendar.next_working_day(max_predecessor_completion)
          end
        end

        # 1b. External dependency constraint: predecessors outside the filtered set
        #     Use their due_date as the constraint (we don't calculate them)
        external_predecessors = dependency_service.external_predecessor_issues(issue)
        if external_predecessors.any?
          max_external_completion = external_predecessors.map(&:due_date).compact.max
          if max_external_completion
            candidate_dates << calendar.next_working_day(max_external_completion)
          end
        end

        # 2. Resource leveling constraint: Start after same assignee's previous issue completes
        #    Use estimated_completion_date for leveling
        if issue.assigned_to && assignee_next_available[issue.assigned_to_id]
          assignee_last_completion = assignee_next_available[issue.assigned_to_id]
          candidate_dates << calendar.next_working_day(assignee_last_completion)
        end

        # The effective start date
        calculated_start_date = candidate_dates.compact.max

        # Ensure it's a working day
        calculated_start_date = calendar.add_working_days(calculated_start_date, 0)

        # DEBUG: Log values for troubleshooting
        Rails.logger.info "[LEVELING DEBUG] Issue ##{issue.id}: assignee=#{issue.assigned_to&.name || 'nil'}, assignee_id=#{issue.assigned_to_id}"
        Rails.logger.info "[LEVELING DEBUG] Issue ##{issue.id}: assignee_next_available=#{assignee_next_available.inspect}"
        Rails.logger.info "[LEVELING DEBUG] Issue ##{issue.id}: original_start_date=#{original_start_date}, base_date=#{@base_date}, calculated_start_date=#{calculated_start_date}"

        new_start_date = calculated_start_date
        Rails.logger.info "[LEVELING DEBUG] Issue ##{issue.id}: USING calculated start date #{calculated_start_date}"

        # Calculate due date based on TOTAL effort (no progress consideration)
        total_days = total_effort_days(issue)
        new_due_date = calendar.calculate_due_date(new_start_date, total_days)

        # Calculate estimated completion date based on REMAINING effort (with progress)
        # 終了見込み日 = 開始日 + (残工数 - 1)
        # 例: 残工数1日 → 開始日当日に終了、残工数2日 → 開始日+1日に終了
        current_progress_date = progress_end_date(issue, new_start_date, calendar)
        remaining_days = remaining_effort_days(issue)
        remaining_days_int = remaining_days.ceil
        remaining_days_int = [remaining_days_int, 1].max if remaining_days > 0
        estimated_completion_date = calendar.add_working_days(new_start_date, remaining_days_int - 1)
      end

      result = {
        issue_id: issue.id,
        issue: issue,
        old_start_date: issue.start_date,
        old_due_date: issue.due_date,
        new_start_date: new_start_date,
        new_due_date: new_due_date,
        remaining_work_start_date: current_progress_date,  # 現在の進捗日（残作業開始日）
        estimated_completion_date: estimated_completion_date,
        changed: issue.start_date != new_start_date || issue.due_date != new_due_date
      }

      # 計算結果を保存（再帰呼び出し時の重複防止 & 依存関係解決用）
      calculated_dates[issue.id] = {
        start_date: result[:new_start_date],
        due_date: result[:new_due_date],
        estimated_completion_date: result[:estimated_completion_date],
        result: result
      }

      # Update next available date for this assignee using estimated_completion_date
      # ※再帰呼び出し（依存先の計算）の場合は更新しない
      #   理由: 優先度順で処理する際に、依存関係のないタスクが空きを埋められるようにするため
      if update_assignee_available && issue.assigned_to
        assignee_next_available[issue.assigned_to_id] = result[:estimated_completion_date]
      end

      result
    end

    # recalculate_issue_with_assignee: 依存関係のあるタスクを担当者の空きを考慮して再計算
    #
    # Pass 2で依存関係のないタスクが配置された後に、
    # 依存関係のあるタスクを担当者の空きを考慮して再配置する
    def recalculate_issue_with_assignee(issue, dependency_service, calculated_dates, assignee_next_available)
      calendar = calendar_for(issue.assigned_to)

      # 依存関係による制約（既に計算済み）
      predecessors = dependency_service.predecessor_issues(issue)
      dependency_constraint = nil
      if predecessors.any?
        max_predecessor_completion = predecessors.map do |pred|
          calculated_dates[pred.id]&.dig(:estimated_completion_date)
        end.compact.max
        if max_predecessor_completion
          dependency_constraint = calendar.next_working_day(max_predecessor_completion)
        end
      end

      # 担当者の空き制約
      assignee_constraint = nil
      if issue.assigned_to && assignee_next_available[issue.assigned_to_id]
        assignee_constraint = calendar.next_working_day(assignee_next_available[issue.assigned_to_id])
      end

      # 新しい開始日を計算
      candidate_dates = [@base_date]
      candidate_dates << dependency_constraint if dependency_constraint
      candidate_dates << assignee_constraint if assignee_constraint
      new_start_date = candidate_dates.compact.max
      new_start_date = calendar.add_working_days(new_start_date, 0)

      # 既存の計算結果と比較して、更新が必要な場合のみ更新
      old_result = calculated_dates[issue.id][:result]
      if new_start_date != old_result[:new_start_date]
        # 日付を再計算
        total_days = total_effort_days(issue)
        new_due_date = calendar.calculate_due_date(new_start_date, total_days)

        remaining_days = remaining_effort_days(issue)
        remaining_days_int = remaining_days.ceil
        remaining_days_int = [remaining_days_int, 1].max if remaining_days > 0
        estimated_completion_date = calendar.add_working_days(new_start_date, remaining_days_int - 1)

        current_progress_date = progress_end_date(issue, new_start_date, calendar)

        # 結果を更新
        result = {
          issue_id: issue.id,
          issue: issue,
          old_start_date: issue.start_date,
          old_due_date: issue.due_date,
          new_start_date: new_start_date,
          new_due_date: new_due_date,
          remaining_work_start_date: current_progress_date,
          estimated_completion_date: estimated_completion_date,
          changed: issue.start_date != new_start_date || issue.due_date != new_due_date
        }

        calculated_dates[issue.id] = {
          start_date: result[:new_start_date],
          due_date: result[:new_due_date],
          estimated_completion_date: result[:estimated_completion_date],
          result: result
        }

        Rails.logger.info "[LEVELING DEBUG] Issue ##{issue.id}: RECALCULATED with assignee constraint, new_start=#{new_start_date}"
      end

      # 担当者の空きを更新
      if issue.assigned_to
        current_completion = calculated_dates[issue.id][:estimated_completion_date]
        current_available = assignee_next_available[issue.assigned_to_id]
        if current_available.nil? || current_completion > current_available
          assignee_next_available[issue.assigned_to_id] = current_completion
        end
      end
    end
  end
end
