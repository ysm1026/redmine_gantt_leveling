# frozen_string_literal: true

class LevelingHistoryItem < ActiveRecord::Base
  belongs_to :leveling_history
  belongs_to :issue

  validates :leveling_history, presence: true
  validates :issue_id, presence: true

  def issue
    Issue.find_by(id: issue_id)
  end
end
