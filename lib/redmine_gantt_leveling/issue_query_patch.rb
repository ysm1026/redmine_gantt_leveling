# frozen_string_literal: true

module RedmineGanttLeveling
  module IssueQueryPatch
    extend ActiveSupport::Concern

    included do
      # ガントレベリング固有オプションをoptionsハッシュに保存
    end

    # ガントレベリング用基準日
    def gantt_leveling_base_date
      date = options[:gantt_leveling_base_date]
      return nil if date.blank?
      date.is_a?(Date) ? date : Date.parse(date.to_s)
    rescue ArgumentError
      nil
    end

    def gantt_leveling_base_date=(value)
      options[:gantt_leveling_base_date] = value.presence
    end

    # ガントレベリング用ソートキー
    def gantt_leveling_sort_keys
      options[:gantt_leveling_sort_keys]
    end

    def gantt_leveling_sort_keys=(value)
      options[:gantt_leveling_sort_keys] = value.presence
    end

    # ガントレベリング用表示月数
    def gantt_leveling_months
      options[:gantt_leveling_months]&.to_i
    end

    def gantt_leveling_months=(value)
      options[:gantt_leveling_months] = value.presence
    end

    # ガントレベリング用ズームレベル
    def gantt_leveling_zoom
      options[:gantt_leveling_zoom]&.to_i
    end

    def gantt_leveling_zoom=(value)
      options[:gantt_leveling_zoom] = value.presence
    end
  end
end
