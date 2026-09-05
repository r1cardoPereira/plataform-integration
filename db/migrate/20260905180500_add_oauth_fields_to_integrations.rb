class AddOauthFieldsToIntegrations < ActiveRecord::Migration[8.0]
  def change
    add_column :integrations, :auth_type, :string, default: "api_key", null: false
    add_column :integrations, :oauth_client_id, :string
    add_column :integrations, :oauth_client_secret, :string
    add_column :integrations, :oauth_access_token, :string
    add_column :integrations, :oauth_refresh_token, :string
    add_column :integrations, :oauth_expires_at, :datetime
    add_column :integrations, :instance_url, :string
  end
end
