# frozen_string_literal: true

class LevelingHistory < ActiveRecord::Base
  belongs_to :project
  belongs_to :user
  has_many :leveling_history_items, dependent: :destroy

  validates :project, presence: true
  validates :user, presence: true
  validates :executed_at, presence: true

  scope :recent, -> { order(created_at: :desc) }
  scope :for_project, ->(project) { where(project: project) }

  def items_count
    leveling_history_items.count
  end
end
