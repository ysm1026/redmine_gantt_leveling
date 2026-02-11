# frozen_string_literal: true

# Routes for Gantt Leveling Plugin
RedmineApp::Application.routes.draw do
  # Gantt leveling routes (project scope)
  resources :projects do
    resources :gantt_leveling, only: [:index], controller: 'gantt_leveling' do
      collection do
        get :preview
        post :execute
        post :undo
        # カスタムクエリ編集機能
        get :new_query
        post :create_query
        get :edit_query
        patch :update_query
        delete :destroy_query
      end
    end

    resources :work_orders, only: [:index], controller: 'work_orders' do
      collection do
        post :update_all
      end
    end

    resource :auto_leveling_setting, only: [:show, :update], controller: 'auto_leveling_settings' do
      post :run_now
    end
  end

  # Working holiday groups routes (admin scope)
  resources :working_holiday_groups do
    member do
      get :dates
      post :add_date
      delete 'dates/:date_id', action: :remove_date, as: :remove_date
      get :assign_users
      post :update_users
    end
    collection do
      get :export
      post :import
    end
  end
end
