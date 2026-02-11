# Redmine Gantt Leveling Plugin

Redmine のガントチャートを自動平準化するプラグインです。チケットの依存関係・予定工数・担当者のカレンダーに基づいて、開始日と期日を自動調整します。

## 機能概要

### ガントチャート平準化
- **プレビュー**: 変更内容を事前に確認（実際のデータは変更されません）
- **実行**: 計算結果をチケットに一括適用
- **元に戻す**: 直前の平準化を取り消して日付を復元
- **クエリ保存**: フィルター条件・ソートキー・表示設定を保存して再利用

### 平準化ロジック
1. **依存関係**: 先行チケットの完了後に後続チケットを配置
2. **リソース平準化**: 同一担当者のチケットが重複しないよう順次配置
3. **進捗考慮**: 進捗率（done_ratio）に応じて残工数を計算
4. **ソート優先順位**（カスタマイズ可能、最大3キー）:
   - 作業順（Work Order）/ 優先度 / 開始日 / 期日 / チケットID / 担当者

### カレンダーグループ（稼働日/休日管理）
- ユーザーごとにカレンダーグループを割り当て
- 土日祝以外の休日登録（有給休暇、会社の休日など）
- 祝日でも稼働する日の登録
- 日本の祝日を自動判定（`holiday_jp` gem）
- Generalグループ（全ユーザーのデフォルト）

### 作業順（Work Order）
- カスタムフィールド「作業順」を自動作成
- 値が大きいチケットを優先的に処理
- 一括編集画面で複数チケットの作業順をまとめて設定
- 自動採番機能（10刻み）

### 自動平準化スケジューラ
- プロジェクトごとにスケジュール設定（毎日/毎週/毎月）
- 実行時刻の指定
- 「今すぐ実行」ボタン
- 実行履歴の記録

### フィルター
- バージョン / トラッカー / 担当者 でフィルタリング
- クローズ済みチケットは自動除外
- 予定工数未設定のチケットは自動除外

## 動作要件

| 項目 | 要件 |
|------|------|
| Redmine | 5.0 以上（6.x 対応済み） |
| Ruby | Redmine がサポートするバージョン |
| データベース | MySQL / PostgreSQL / SQLite |

## インストール

### 1. プラグインの配置

Redmine の `plugins` ディレクトリに `redmine_gantt_leveling` フォルダごと配置します。

```
redmine/
  plugins/
    redmine_gantt_leveling/    <-- ここに配置
      init.rb
      app/
      lib/
      ...
```

### 2. 依存 gem のインストール

Redmine のルートディレクトリで以下を実行します。

```bash
bundle install
```

これにより `holiday_jp` gem（日本の祝日判定）がインストールされます。

### 3. データベースマイグレーション

```bash
bundle exec rake redmine:plugins:migrate RAILS_ENV=production
```

### 4. Redmine の再起動

```bash
# 例: Passenger の場合
touch tmp/restart.txt

# 例: Docker の場合
docker restart <コンテナ名>
```

## 初期設定

### 1. プロジェクトモジュールの有効化

1. 対象プロジェクトの **設定** > **モジュール** を開く
2. **ガントチャート平準化** にチェックを入れて保存

### 2. ロールの権限設定

**管理** > **ロールと権限** で以下の権限を付与:

- **ガントチャート平準化**: 平準化の実行・プレビュー・作業順編集・自動平準化設定
- **カレンダーグループの管理**: カレンダーグループの作成・編集・削除・ユーザー割当

### 3. カレンダーグループの設定（任意）

1. **管理** > **カレンダーグループ** を開く
2. 必要に応じてグループを作成し、ユーザーを割り当て
3. 各グループに稼働日・休日を設定

> 初期状態では「General」グループが自動作成され、全ユーザーが所属します。

## 使い方

### 基本的な平準化

1. プロジェクトメニューの **ガントチャート平準化** をクリック
2. 必要に応じてフィルター（バージョン、トラッカー、担当者）を設定
3. **基準日** を確認（デフォルト: 今日）
4. ソートキーを必要に応じて変更
5. **プレビュー** ボタンで変更内容を確認
6. 内容に問題なければ **平準化を実行** をクリック

### 作業順の設定

1. プロジェクトメニューの **ガントチャート平準化** をクリック
2. サイドバーの **作業順の一括編集** リンクをクリック
3. 各チケットの作業順を入力、または **自動採番** を利用

### 自動平準化の設定

1. プロジェクトメニューの **ガントチャート平準化** をクリック
2. サイドバーの **自動平準化設定** リンクをクリック
3. スケジュール種別（毎日/毎週/毎月）と実行時刻を設定
4. **有効** にチェックを入れて保存

### Rake タスクによる自動実行

cron 等と組み合わせて定期実行できます。

```bash
# 有効な全プロジェクトの自動平準化を実行
bundle exec rake redmine:gantt_leveling:run_auto_leveling RAILS_ENV=production

# 特定プロジェクトの平準化を実行
bundle exec rake redmine:gantt_leveling:run_for_project[project_identifier] RAILS_ENV=production

# 自動平準化設定の一覧表示
bundle exec rake redmine:gantt_leveling:show_settings RAILS_ENV=production
```

## アンインストール

```bash
# マイグレーションのロールバック
bundle exec rake redmine:plugins:migrate NAME=redmine_gantt_leveling VERSION=0 RAILS_ENV=production

# プラグインフォルダの削除
rm -rf plugins/redmine_gantt_leveling

# Redmine を再起動
```

## ディレクトリ構成

```
redmine_gantt_leveling/
├── init.rb                          # プラグイン登録
├── Gemfile                          # 依存gem (holiday_jp)
├── app/
│   ├── controllers/                 # コントローラー
│   │   ├── gantt_leveling_controller.rb
│   │   ├── working_holiday_groups_controller.rb
│   │   ├── work_orders_controller.rb
│   │   └── auto_leveling_settings_controller.rb
│   ├── models/                      # モデル
│   │   ├── working_holiday_group.rb
│   │   ├── working_holiday_date.rb
│   │   ├── user_working_holiday_group.rb
│   │   ├── leveling_history.rb
│   │   ├── leveling_history_item.rb
│   │   ├── auto_leveling_setting.rb
│   │   └── auto_leveling_log.rb
│   └── views/                       # ビュー (ERB)
│       ├── gantt_leveling/
│       ├── working_holiday_groups/
│       ├── work_orders/
│       └── auto_leveling_settings/
├── assets/
│   ├── javascripts/gantt_leveling.js
│   └── stylesheets/gantt_leveling.css
├── config/
│   ├── routes.rb                    # ルーティング定義
│   └── locales/
│       ├── en.yml                   # 英語
│       └── ja.yml                   # 日本語
├── db/migrate/                      # マイグレーション (001-012)
├── lib/
│   ├── redmine_gantt_leveling.rb
│   ├── redmine_gantt_leveling/
│   │   ├── leveling_service.rb      # 平準化アルゴリズム
│   │   ├── calendar_service.rb      # 稼働日計算
│   │   ├── dependency_service.rb    # 依存関係解析
│   │   ├── work_order_custom_field.rb
│   │   ├── general_group_manager.rb
│   │   ├── issue_query_patch.rb
│   │   ├── user_patch.rb
│   │   └── hooks.rb
│   └── tasks/
│       └── gantt_leveling.rake      # Rakeタスク
└── test/                            # テスト
```

## 対応言語

- 日本語 (ja)
- English (en)

## ライセンス

GPL-2.0 (Redmine 本体に準拠)

## バージョン

- 1.0.0 - 初回リリース
