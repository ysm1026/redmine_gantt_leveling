# frozen_string_literal: true

class AutoLevelingLog < ActiveRecord::Base
  belongs_to :auto_leveling_setting

  validates :auto_leveling_setting, presence: true
  validates :executed_at, presence: true

  scope :recent, -> { order(executed_at: :desc) }
  scope :successful, -> { where(success: true) }
  scope :failed, -> { where(success: false) }
  scope :for_project, ->(project) { joins(:auto_leveling_setting).where(auto_leveling_settings: { project_id: project.id }) }

  def project
    auto_leveling_setting&.project
  end
end
