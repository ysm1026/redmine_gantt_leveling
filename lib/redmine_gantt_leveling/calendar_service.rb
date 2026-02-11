# frozen_string_literal: true

module RedmineGanttLeveling
  class CalendarService
    # Maximum days to search for next working day (prevent infinite loop)
    MAX_SEARCH_DAYS = 365

    # Class-level cache for preloaded working holiday dates by user
    @preloaded_working_holidays = nil
    @preloaded_holidays = nil

    class << self
      attr_accessor :preloaded_working_holidays, :preloaded_holidays

      # Preload working holiday dates for multiple users at once
      # This avoids N+1 queries when processing many issues with different assignees
      def preload_for_users(users)
        user_ids = users.compact.map(&:id).uniq
        return if user_ids.empty?

        # Load all user-group associations
        user_group_ids = UserWorkingHolidayGroup
          .where(user_id: user_ids)
          .pluck(:user_id, :working_holiday_group_id)
          .group_by(&:first)
          .transform_values { |pairs| pairs.map(&:last) }

        # Load all working holiday dates for these groups (split by date_type)
        all_group_ids = user_group_ids.values.flatten.uniq

        # Load working days (holidays where work happens)
        working_group_dates = WorkingHolidayDate
          .where(working_holiday_group_id: all_group_ids)
          .working_days
          .pluck(:working_holiday_group_id, :date)
          .group_by(&:first)
          .transform_values { |pairs| Set.new(pairs.map(&:last)) }

        # Load holidays (weekdays that are off)
        holiday_group_dates = WorkingHolidayDate
          .where(working_holiday_group_id: all_group_ids)
          .holidays
          .pluck(:working_holiday_group_id, :date)
          .group_by(&:first)
          .transform_values { |pairs| Set.new(pairs.map(&:last)) }

        # Build user -> dates mapping
        @preloaded_working_holidays = {}
        @preloaded_holidays = {}
        user_ids.each do |user_id|
          group_ids = user_group_ids[user_id] || []

          working_dates = Set.new
          holiday_dates = Set.new
          group_ids.each do |gid|
            working_dates.merge(working_group_dates[gid] || [])
            holiday_dates.merge(holiday_group_dates[gid] || [])
          end

          @preloaded_working_holidays[user_id] = working_dates
          @preloaded_holidays[user_id] = holiday_dates
        end
      end

      # Clear preloaded cache
      def clear_preloaded_cache
        @preloaded_working_holidays = nil
        @preloaded_holidays = nil
      end
    end

    def initialize(user)
      @user = user
      @working_holiday_dates = load_working_holiday_dates
      @holiday_dates = load_holiday_dates
      @cache = {}
    end

    # Check if a date is a working day for the user
    def working_day?(date)
      @cache[date] ||= calculate_working_day(date)
    end

    # Get the next working day after the given date
    def next_working_day(date)
      current = date + 1.day
      count = 0

      while !working_day?(current) && count < MAX_SEARCH_DAYS
        current += 1.day
        count += 1
      end

      current
    end

    # Count working days between two dates (inclusive)
    def working_days_between(start_date, end_date)
      return 0 if start_date > end_date

      count = 0
      current = start_date

      while current <= end_date
        count += 1 if working_day?(current)
        current += 1.day
      end

      count
    end

    # Add N working days to a date
    # If start date is non-working day, first move to next working day
    def add_working_days(start_date, days)
      return start_date if days.negative?

      # Start from the given date or next working day
      current = working_day?(start_date) ? start_date : find_next_working_day(start_date)

      return current if days.zero?

      remaining = days
      count = 0

      while remaining > 0 && count < MAX_SEARCH_DAYS * days
        current += 1.day
        if working_day?(current)
          remaining -= 1
        end
        count += 1
      end

      current
    end

    # Calculate the due date given start date and remaining effort (in days)
    # remaining_effort_days: 0.9 means less than 1 day of work, still needs 1 working day
    def calculate_due_date(start_date, remaining_effort_days)
      return start_date if remaining_effort_days <= 0

      # Convert effort to integer days (round up)
      # 0.1 days -> 1 day, 1.0 days -> 1 day, 1.1 days -> 2 days
      days_needed = remaining_effort_days.ceil

      # Ensure at least 1 day is needed for any positive remaining effort
      days_needed = 1 if days_needed < 1

      # Subtract 1 because the start day counts as day 1
      # e.g., 1 day of work: start=1/20, due=1/20 (same day)
      # e.g., 2 days of work: start=1/20, due=1/21
      add_working_days(start_date, days_needed - 1)
    end

    private

    def calculate_working_day(date)
      # Check if it's a user-defined holiday first (highest priority - always off)
      return false if user_holiday?(date)

      # Check if it's a working holiday (holidays where work happens)
      return true if working_holiday?(date)

      # Check if it's a weekend
      return false if weekend?(date)

      # Check if it's a Japanese holiday
      return false if japanese_holiday?(date)

      # Otherwise it's a regular working day
      true
    end

    def weekend?(date)
      date.saturday? || date.sunday?
    end

    def japanese_holiday?(date)
      HolidayJp.holiday?(date)
    end

    def working_holiday?(date)
      @working_holiday_dates.include?(date)
    end

    def user_holiday?(date)
      @holiday_dates.include?(date)
    end

    def find_next_working_day(date)
      current = date
      count = 0

      while !working_day?(current) && count < MAX_SEARCH_DAYS
        current += 1.day
        count += 1
      end

      current
    end

    def load_working_holiday_dates
      return Set.new if @user.nil?

      # Check if we have preloaded data
      preloaded = self.class.preloaded_working_holidays
      if preloaded && preloaded.key?(@user.id)
        return preloaded[@user.id]
      end

      # Fall back to individual query
      dates = WorkingHolidayDate.for_user(@user).working_days.pluck(:date)
      Set.new(dates)
    end

    def load_holiday_dates
      return Set.new if @user.nil?

      # Check if we have preloaded data
      preloaded = self.class.preloaded_holidays
      if preloaded && preloaded.key?(@user.id)
        return preloaded[@user.id]
      end

      # Fall back to individual query
      dates = WorkingHolidayDate.for_user(@user).holidays.pluck(:date)
      Set.new(dates)
    end
  end
end
