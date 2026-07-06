# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.1].define(version: 2026_07_06_193202) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"
  enable_extension "pgcrypto"

  create_table "audit_logs", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "action", null: false
    t.datetime "created_at", null: false
    t.uuid "customer_id", null: false
    t.jsonb "details", default: {}, null: false
    t.datetime "updated_at", null: false
    t.uuid "user_id"
    t.index ["customer_id"], name: "index_audit_logs_on_customer_id"
    t.index ["user_id"], name: "index_audit_logs_on_user_id"
  end

  create_table "customers", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "name", null: false
    t.string "slug", null: false
    t.datetime "updated_at", null: false
    t.index ["slug"], name: "index_customers_on_slug", unique: true
  end

  create_table "events", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "event_type", null: false
    t.string "external_id", null: false
    t.jsonb "payload", default: {}, null: false
    t.uuid "project_id", null: false
    t.string "status", default: "PENDING", null: false
    t.datetime "updated_at", null: false
    t.index ["project_id", "external_id"], name: "index_events_on_project_id_and_external_id", unique: true
    t.index ["project_id"], name: "index_events_on_project_id"
    t.index ["status"], name: "index_events_on_status"
  end

  create_table "files", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.uuid "event_id", null: false
    t.string "file_name", null: false
    t.string "storage_key", null: false
    t.datetime "updated_at", null: false
    t.index ["event_id"], name: "index_files_on_event_id"
  end

  create_table "integrations", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.boolean "active", default: true, null: false
    t.datetime "created_at", null: false
    t.jsonb "encrypted_credentials", default: {}, null: false
    t.string "name", null: false
    t.uuid "project_id", null: false
    t.string "system_type", null: false
    t.datetime "updated_at", null: false
    t.index ["encrypted_credentials"], name: "index_integrations_on_encrypted_credentials", using: :gin
    t.index ["project_id"], name: "index_integrations_on_project_id"
    t.index ["system_type"], name: "index_integrations_on_system_type"
  end

  create_table "jobs", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.text "error_message"
    t.uuid "event_id", null: false
    t.string "status", default: "queued", null: false
    t.datetime "updated_at", null: false
    t.index ["event_id"], name: "index_jobs_on_event_id"
  end

  create_table "jwt_denylist", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.datetime "exp", null: false
    t.string "jti", null: false
    t.datetime "updated_at", null: false
    t.index ["jti"], name: "index_jwt_denylist_on_jti", unique: true
  end

  create_table "mappings", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "event_type", null: false
    t.uuid "integration_id", null: false
    t.string "name", null: false
    t.jsonb "rules", default: {}, null: false
    t.datetime "updated_at", null: false
    t.index ["event_type"], name: "index_mappings_on_event_type"
    t.index ["integration_id"], name: "index_mappings_on_integration_id"
    t.index ["rules"], name: "index_mappings_on_rules", using: :gin
  end

  create_table "projects", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "api_key"
    t.datetime "created_at", null: false
    t.uuid "customer_id", null: false
    t.string "name"
    t.datetime "updated_at", null: false
    t.index ["api_key"], name: "index_projects_on_api_key", unique: true
    t.index ["customer_id"], name: "index_projects_on_customer_id"
  end

  create_table "users", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.uuid "customer_id", null: false
    t.string "email", default: "", null: false
    t.string "encrypted_password", default: "", null: false
    t.datetime "remember_created_at"
    t.datetime "reset_password_sent_at"
    t.string "reset_password_token"
    t.datetime "updated_at", null: false
    t.index ["customer_id"], name: "index_users_on_customer_id"
    t.index ["email"], name: "index_users_on_email", unique: true
    t.index ["reset_password_token"], name: "index_users_on_reset_password_token", unique: true
  end

  add_foreign_key "audit_logs", "customers"
  add_foreign_key "audit_logs", "users"
  add_foreign_key "events", "projects"
  add_foreign_key "files", "events"
  add_foreign_key "integrations", "projects"
  add_foreign_key "jobs", "events"
  add_foreign_key "mappings", "integrations"
  add_foreign_key "projects", "customers"
  add_foreign_key "users", "customers"
end
