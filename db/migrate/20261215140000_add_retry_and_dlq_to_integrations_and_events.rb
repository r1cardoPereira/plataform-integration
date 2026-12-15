# db/migrate/20261215140000_add_retry_and_dlq_to_integrations_and_events.rb
class AddRetryAndDlqToIntegrationsAndEvents < ActiveRecord::Migration[8.1]
  def change
    add_column :integrations, :max_retries, :integer, default: 0, null: false
    add_column :integrations, :retry_backoff_seconds, :integer, default: 30, null: false
    add_column :integrations, :dlq_webhook_url, :string

    add_column :events, :retry_count, :integer, default: 0, null: false
    add_column :events, :dead_lettered_at, :datetime
  end
end
