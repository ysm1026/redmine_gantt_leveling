# frozen_string_literal: true

class AddUniqueUserIndexToUserWorkingHolidayGroups < ActiveRecord::Migration[6.1]
  def up
    # 重複するuser_idのレコードを削除（最初の1件のみ残す）
    duplicates = UserWorkingHolidayGroup
      .select(:user_id)
      .group(:user_id)
      .having('COUNT(*) > 1')
      .pluck(:user_id)

    duplicates.each do |user_id|
      records = UserWorkingHolidayGroup.where(user_id: user_id).order(:id)
      # 最初の1件以外を削除
      records.offset(1).destroy_all
    end

    # 既存のインデックスを削除（存在する場合）
    if index_exists?(:user_working_holiday_groups, [:user_id, :working_holiday_group_id])
      remove_index :user_working_holiday_groups, [:user_id, :working_holiday_group_id]
    end

    # user_idにユニークインデックスを追加（1ユーザー1グループ制限）
    add_index :user_working_holiday_groups, :user_id, unique: true, name: 'index_user_working_holiday_groups_on_user_id_unique'
  end

  def down
    remove_index :user_working_holiday_groups, name: 'index_user_working_holiday_groups_on_user_id_unique'
    add_index :user_working_holiday_groups, [:user_id, :working_holiday_group_id], unique: true
  end
end
