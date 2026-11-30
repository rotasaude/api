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

ActiveRecord::Schema[8.1].define(version: 2026_11_30_600001) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"

  create_table "active_storage_attachments", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "blob_id", null: false
    t.datetime "created_at", null: false
    t.string "name", null: false
    t.uuid "record_id", null: false
    t.string "record_type", null: false
    t.index ["blob_id"], name: "index_active_storage_attachments_on_blob_id"
    t.index ["record_type", "record_id", "name", "blob_id"], name: "index_active_storage_attachments_uniqueness", unique: true
  end

  create_table "active_storage_blobs", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.bigint "byte_size", null: false
    t.string "checksum"
    t.string "content_type"
    t.datetime "created_at", null: false
    t.string "filename", null: false
    t.string "key", null: false
    t.text "metadata"
    t.string "service_name", null: false
    t.index ["key"], name: "index_active_storage_blobs_on_key", unique: true
  end

  create_table "active_storage_variant_records", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "blob_id", null: false
    t.string "variation_digest", null: false
    t.index ["blob_id", "variation_digest"], name: "index_active_storage_variant_records_uniqueness", unique: true
  end

  create_table "anvisa_list_releases", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "activated_at"
    t.integer "anticonvulsants_count", default: 0, null: false
    t.integer "antimicrobials_count", default: 0, null: false
    t.integer "controlled_count", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "imported_at", null: false
    t.string "imported_by", limit: 80, null: false
    t.string "source_sha256", limit: 64, null: false
    t.jsonb "sources", default: {}, null: false
    t.string "status", default: "importing", null: false
    t.datetime "updated_at", null: false
    t.index ["status"], name: "idx_anvisa_list_releases_one_active", unique: true, where: "((status)::text = 'active'::text)"
    t.index ["status"], name: "idx_anvisa_list_releases_one_importing", unique: true, where: "((status)::text = 'importing'::text)"
    t.check_constraint "status::text = ANY (ARRAY['importing'::text, 'active'::text, 'superseded'::text, 'failed'::text])", name: "ck_anvisa_list_releases_status"
  end

  create_table "anvisa_list_substances", force: :cascade do |t|
    t.string "controlled_list", limit: 3
    t.string "kind", null: false
    t.uuid "release_id", null: false
    t.string "substance", null: false
    t.string "substance_key", null: false
    t.index ["release_id", "kind", "substance_key"], name: "idx_anvisa_list_substances_unique", unique: true
    t.check_constraint "(kind::text = 'controlled'::text) = (controlled_list IS NOT NULL)", name: "ck_anvisa_list_substances_list"
    t.check_constraint "controlled_list IS NULL OR controlled_list::text ~ '^[A-F][0-9]?$'::text", name: "ck_anvisa_list_substances_list_code"
    t.check_constraint "kind::text = ANY (ARRAY['antimicrobial'::text, 'controlled'::text, 'anticonvulsant'::text])", name: "ck_anvisa_list_substances_kind"
  end

  create_table "care_line_templates", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.uuid "created_by_maintainer_id"
    t.string "declared_condition"
    t.jsonb "eligibility", null: false
    t.string "indicator", limit: 2, null: false
    t.string "key", null: false
    t.string "name", limit: 120, null: false
    t.jsonb "practices", null: false
    t.integer "version", null: false
    t.index ["key", "version"], name: "idx_care_line_templates_version", unique: true
    t.check_constraint "key::text = ANY (ARRAY['child_c2'::text, 'pregnancy_c3'::text, 'diabetes_c4'::text, 'hypertension_c5'::text, 'elderly_c6'::text, 'women_c7'::text])", name: "ck_care_line_templates_key"
    t.check_constraint "version >= 1 AND indicator::text ~ '^C[2-7]$'::text AND jsonb_typeof(practices) = 'array'::text AND jsonb_typeof(eligibility) = 'object'::text", name: "ck_care_line_templates_values"
  end

  create_table "ciap2_codes", force: :cascade do |t|
    t.string "code", limit: 3, null: false
    t.text "description", null: false
    t.uuid "release_id", null: false
    t.index ["release_id", "code"], name: "index_ciap2_codes_on_release_id_and_code", unique: true
  end

  create_table "cid10_codes", force: :cascade do |t|
    t.string "code", limit: 4, null: false
    t.text "description", null: false
    t.uuid "release_id", null: false
    t.string "sex_restriction", limit: 1
    t.index ["release_id", "code"], name: "index_cid10_codes_on_release_id_and_code", unique: true
    t.check_constraint "sex_restriction IS NULL OR (sex_restriction::text = ANY (ARRAY['F'::text, 'M'::text]))", name: "ck_cid10_codes_sex"
  end

  create_table "cities", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.text "database_url", null: false
    t.text "encryption_key", null: false
    t.string "health_department_name", limit: 120
    t.string "name", null: false
    t.string "pec_url", limit: 255
    t.string "record_mode", default: "off", null: false
    t.string "schema_version"
    t.string "slug", null: false
    t.string "status", default: "provisioning", null: false
    t.string "time_zone", default: "America/Sao_Paulo", null: false
    t.string "uf", limit: 2
    t.datetime "updated_at", null: false
    t.index ["slug"], name: "index_cities_on_slug", unique: true
    t.check_constraint "pec_url IS NULL OR pec_url::text ~ '^https://'::text", name: "ck_cities_pec_url_https"
    t.check_constraint "record_mode::text = ANY (ARRAY['off'::text, 'integrated'::text, 'record'::text])", name: "ck_cities_record_mode"
    t.check_constraint "slug::text ~ '^[a-z0-9]([a-z0-9-]*[a-z0-9])?$'::text AND length(slug::text) >= 2 AND length(slug::text) <= 63", name: "ck_cities_slug_is_dns_label"
    t.check_constraint "status::text = ANY (ARRAY['provisioning'::character varying, 'active'::character varying, 'suspended'::character varying, 'archived'::character varying]::text[])", name: "ck_cities_status"
    t.check_constraint "time_zone::text = ANY (ARRAY['America/Noronha'::character varying, 'America/Belem'::character varying, 'America/Fortaleza'::character varying, 'America/Recife'::character varying, 'America/Araguaina'::character varying, 'America/Maceio'::character varying, 'America/Bahia'::character varying, 'America/Sao_Paulo'::character varying, 'America/Santarem'::character varying, 'America/Campo_Grande'::character varying, 'America/Cuiaba'::character varying, 'America/Porto_Velho'::character varying, 'America/Boa_Vista'::character varying, 'America/Manaus'::character varying, 'America/Eirunepe'::character varying, 'America/Rio_Branco'::character varying]::text[])", name: "ck_cities_time_zone"
  end

  create_table "city_analytics_indicators", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "city_id", null: false
    t.string "indicator", null: false
    t.datetime "published_at", null: false
    t.boolean "suppressed", null: false
    t.decimal "value", precision: 8, scale: 2
    t.date "week_start", null: false
    t.index ["city_id", "week_start", "indicator"], name: "idx_city_analytics_indicators_cell", unique: true
    t.index ["week_start"], name: "idx_city_analytics_indicators_week"
    t.check_constraint "EXTRACT(isodow FROM week_start) = 1::numeric", name: "ck_city_analytics_indicators_monday"
    t.check_constraint "indicator::text = ANY (ARRAY['triages_started'::text, 'triages_completed'::text, 'attendances_closed'::text, 'wait_within_30_pct'::text, 'no_show_pct'::text, 'left_pct'::text])", name: "ck_city_analytics_indicators_indicator"
    t.check_constraint "suppressed = (value IS NULL)", name: "ck_city_analytics_indicators_suppressed"
  end

  create_table "city_channels", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.text "access_token", null: false
    t.boolean "active", default: true, null: false
    t.uuid "city_id", null: false
    t.datetime "created_at", null: false
    t.string "display_phone_number", null: false
    t.string "phone_number_id", null: false
    t.datetime "updated_at", null: false
    t.string "waba_id", null: false
    t.index ["city_id", "active"], name: "index_city_channels_on_city_id_and_active"
    t.index ["city_id"], name: "index_city_channels_on_city_id"
    t.index ["phone_number_id"], name: "index_city_channels_on_phone_number_id", unique: true
  end

  create_table "city_features", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "changed_at", null: false
    t.uuid "changed_by_maintainer_id", null: false
    t.uuid "city_id", null: false
    t.datetime "created_at", null: false
    t.boolean "enabled", default: false, null: false
    t.string "key", null: false
    t.datetime "updated_at", null: false
    t.index ["city_id", "key"], name: "idx_city_features_city_key", unique: true
  end

  create_table "city_grants", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "city_id", null: false
    t.datetime "consumed_at"
    t.datetime "created_at", null: false
    t.datetime "expires_at", null: false
    t.string "kind", null: false
    t.uuid "subject_id", null: false
    t.datetime "updated_at", null: false
    t.index ["city_id"], name: "index_city_grants_on_city_id"
    t.check_constraint "kind::text = ANY (ARRAY['operator'::character varying, 'user'::character varying]::text[])", name: "ck_city_grants_kind"
  end

  create_table "city_production_summaries", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.integer "accepted", default: 0, null: false
    t.uuid "city_id", null: false
    t.string "competence", limit: 6, null: false
    t.integer "failed", default: 0, null: false
    t.integer "pending", default: 0, null: false
    t.datetime "published_at", null: false
    t.integer "rejected", default: 0, null: false
    t.integer "sending", default: 0, null: false
    t.index ["city_id", "competence"], name: "idx_city_production_summaries_cell", unique: true
    t.check_constraint "competence::text ~ '^[0-9]{4}(0[1-9]|1[0-2])$'::text", name: "ck_city_production_summaries_competence"
  end

  create_table "cnes_establishments", force: :cascade do |t|
    t.string "cnes", limit: 7, null: false
    t.string "name", null: false
    t.uuid "snapshot_id", null: false
    t.string "unit_type", limit: 4
    t.index ["snapshot_id", "cnes"], name: "index_cnes_establishments_on_snapshot_id_and_cnes", unique: true
  end

  create_table "cnes_professional_bonds", force: :cascade do |t|
    t.string "cbo_code", limit: 6, null: false
    t.string "cnes", limit: 7, null: false
    t.text "cns"
    t.text "cpf"
    t.string "ine", limit: 10
    t.uuid "snapshot_id", null: false
    t.index ["snapshot_id"], name: "index_cnes_professional_bonds_on_snapshot_id"
  end

  create_table "cnes_snapshots", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "competence", limit: 6, null: false
    t.datetime "created_at", null: false
    t.string "ibge_code", limit: 7, null: false
    t.datetime "imported_at", null: false
    t.datetime "updated_at", null: false
    t.index ["ibge_code", "competence"], name: "idx_cnes_snapshots_municipality_competence", unique: true
    t.check_constraint "competence::text ~ '^[0-9]{4}(0[1-9]|1[0-2])$'::text", name: "ck_cnes_snapshots_competence"
    t.check_constraint "ibge_code::text ~ '^[0-9]{7}$'::text", name: "ck_cnes_snapshots_ibge_code"
  end

  create_table "cnes_teams", force: :cascade do |t|
    t.boolean "active", null: false
    t.string "cnes", limit: 7, null: false
    t.string "ine", limit: 10, null: false
    t.string "kind", limit: 4, null: false
    t.string "name"
    t.uuid "snapshot_id", null: false
    t.index ["snapshot_id", "ine"], name: "index_cnes_teams_on_snapshot_id_and_ine", unique: true
  end

  create_table "field_map_bases", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "error_code"
    t.datetime "ready_at"
    t.string "sha256", limit: 64
    t.bigint "size_bytes"
    t.string "source_url", null: false
    t.string "state", null: false
    t.string "storage_key"
    t.datetime "updated_at", null: false
    t.date "version", null: false
    t.index ["version"], name: "idx_field_map_bases_version", unique: true
    t.check_constraint "(state)::text = ANY ((ARRAY['copying'::character varying, 'ready'::character varying, 'failed'::character varying])::text[])", name: "ck_field_map_bases_state"
    t.check_constraint "((error_code IS NULL) OR ((error_code)::text = ANY ((ARRAY['base_missing'::character varying, 'extract_failed'::character varying, 'boundary_missing'::character varying])::text[]))) AND (((state)::text = 'failed'::text) = (error_code IS NOT NULL))", name: "ck_field_map_bases_error"
    t.check_constraint "(((state)::text = 'ready'::text) AND (storage_key IS NOT NULL) AND (size_bytes IS NOT NULL) AND (size_bytes > 0) AND (sha256 IS NOT NULL) AND (ready_at IS NOT NULL)) OR (((state)::text <> 'ready'::text) AND (storage_key IS NULL) AND (size_bytes IS NULL) AND (sha256 IS NULL) AND (ready_at IS NULL))", name: "ck_field_map_bases_ready"
    t.check_constraint "(sha256 IS NULL) OR ((sha256)::text ~ '^[0-9a-f]{64}$'::text)", name: "ck_field_map_bases_sha256"
  end

  create_table "field_maps", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "built_at"
    t.uuid "city_id", null: false
    t.datetime "created_at", null: false
    t.string "error_code"
    t.datetime "requested_at", null: false
    t.string "sha256", limit: 64
    t.bigint "size_bytes"
    t.string "state", null: false
    t.string "storage_key"
    t.datetime "updated_at", null: false
    t.date "version"
    t.index ["city_id"], name: "idx_field_maps_city", unique: true
    t.check_constraint "(state)::text = ANY ((ARRAY['building'::character varying, 'ready'::character varying, 'failed'::character varying])::text[])", name: "ck_field_maps_state"
    t.check_constraint "((error_code IS NULL) OR ((error_code)::text = ANY ((ARRAY['base_missing'::character varying, 'extract_failed'::character varying, 'boundary_missing'::character varying])::text[]))) AND (((state)::text = 'failed'::text) = (error_code IS NOT NULL))", name: "ck_field_maps_error"
    t.check_constraint "((version IS NULL) AND (size_bytes IS NULL) AND (sha256 IS NULL) AND (storage_key IS NULL) AND (built_at IS NULL)) OR ((version IS NOT NULL) AND (size_bytes IS NOT NULL) AND (size_bytes > 0) AND (sha256 IS NOT NULL) AND (storage_key IS NOT NULL) AND (built_at IS NOT NULL))", name: "ck_field_maps_published"
    t.check_constraint "(sha256 IS NULL) OR ((sha256)::text ~ '^[0-9a-f]{64}$'::text)", name: "ck_field_maps_sha256"
  end

  create_table "lab_analyte_templates", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.jsonb "choices", default: [], null: false
    t.datetime "created_at", null: false
    t.integer "decimals", default: 0, null: false
    t.string "key", limit: 40, null: false
    t.uuid "lab_exam_template_id", null: false
    t.string "loinc", limit: 10
    t.string "name", limit: 120, null: false
    t.integer "position", default: 0, null: false
    t.jsonb "reference_ranges", default: [], null: false
    t.string "unit", limit: 30
    t.datetime "updated_at", null: false
    t.string "value_type", null: false
    t.index ["lab_exam_template_id", "key"], name: "idx_lab_analyte_templates_key", unique: true
    t.check_constraint "decimals >= 0 AND decimals <= 4", name: "ck_lab_analyte_templates_decimals"
    t.check_constraint "key::text ~ '^[a-z][a-z0-9_]{0,39}$'::text", name: "ck_lab_analyte_templates_key"
    t.check_constraint "value_type::text = ANY (ARRAY['numeric'::text, 'text'::text, 'choice'::text])", name: "ck_lab_analyte_templates_type"
  end

  create_table "lab_exam_templates", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.boolean "active", default: true, null: false
    t.string "container", limit: 60, null: false
    t.datetime "created_at", null: false
    t.string "material", limit: 60, null: false
    t.string "name", limit: 120, null: false
    t.text "preparation"
    t.string "sector", null: false
    t.string "sigtap_code", limit: 10, null: false
    t.string "suggested_method", limit: 160
    t.datetime "updated_at", null: false
    t.index ["sigtap_code"], name: "index_lab_exam_templates_on_sigtap_code", unique: true
    t.check_constraint "sector::text = ANY (ARRAY['biochemistry'::text, 'hematology'::text, 'immunology'::text, 'urinalysis'::text, 'parasitology'::text, 'microbiology'::text])", name: "ck_lab_exam_templates_sector"
    t.check_constraint "sigtap_code::text ~ '^02[0-9]{8}$'::text", name: "ck_lab_exam_templates_sigtap"
  end

  create_table "maintainer_invitations", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.datetime "expires_at", null: false
    t.uuid "maintainer_id", null: false
    t.string "token_digest", null: false
    t.datetime "updated_at", null: false
    t.datetime "used_at"
    t.index ["maintainer_id"], name: "index_maintainer_invitations_on_maintainer_id"
    t.index ["token_digest"], name: "index_maintainer_invitations_on_token_digest", unique: true
  end

  create_table "maintainer_sessions", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "ip_address"
    t.datetime "last_seen_at"
    t.uuid "maintainer_id", null: false
    t.datetime "mfa_verified_at"
    t.integer "totp_attempts", default: 0, null: false
    t.datetime "updated_at", null: false
    t.string "user_agent"
    t.index ["maintainer_id"], name: "index_maintainer_sessions_on_maintainer_id"
  end

  create_table "maintainers", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.datetime "deactivated_at"
    t.string "email_address", null: false
    t.integer "failed_attempts", default: 0, null: false
    t.uuid "invited_by_id"
    t.bigint "last_otp_step"
    t.datetime "locked_until"
    t.datetime "otp_enabled_at"
    t.jsonb "otp_recovery_codes", default: [], null: false
    t.string "otp_secret"
    t.string "password_digest"
    t.datetime "updated_at", null: false
    t.index "lower((email_address)::text)", name: "index_maintainers_on_lower_email", unique: true
  end

  create_table "maintenance_tokens", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "access", null: false
    t.string "city_slugs", default: [], null: false, array: true
    t.datetime "created_at", null: false
    t.datetime "expires_at", null: false
    t.datetime "last_used_at"
    t.string "last_used_ip"
    t.uuid "maintainer_id", null: false
    t.string "name", null: false
    t.datetime "revoked_at"
    t.string "token_digest", null: false
    t.string "token_prefix", null: false
    t.datetime "updated_at", null: false
    t.index ["maintainer_id"], name: "index_maintenance_tokens_on_maintainer_id"
    t.index ["token_digest"], name: "index_maintenance_tokens_on_token_digest", unique: true
    t.check_constraint "access::text = ANY (ARRAY['read'::character varying, 'read_write'::character varying]::text[])", name: "ck_maintenance_tokens_access"
  end

  create_table "medication_catalog_items", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "active_ingredient", null: false
    t.boolean "anticonvulsant", default: false, null: false
    t.boolean "antimicrobial", default: false, null: false
    t.integer "catmat_code", null: false
    t.boolean "controlled", default: false, null: false
    t.string "controlled_list", limit: 3
    t.datetime "created_at", null: false
    t.string "dosage_form"
    t.uuid "first_release_id", null: false
    t.boolean "hidden", default: false, null: false
    t.uuid "last_release_id", null: false
    t.string "parse_status", null: false
    t.integer "pdm_code"
    t.string "review_reason"
    t.text "search_text", null: false
    t.text "source_description", null: false
    t.datetime "source_updated_at"
    t.string "status", default: "active", null: false
    t.string "strength"
    t.string "unit", limit: 20
    t.datetime "updated_at", null: false
    t.string "vmp_code"
    t.index ["catmat_code"], name: "index_medication_catalog_items_on_catmat_code", unique: true
    t.index ["parse_status"], name: "index_medication_catalog_items_on_parse_status"
    t.index ["status", "hidden"], name: "idx_medication_catalog_items_prescribable"
    t.index ["vmp_code"], name: "idx_medication_catalog_items_vmp_code"
    t.check_constraint "catmat_code > 0", name: "ck_medication_catalog_items_catmat_code"
    t.check_constraint "controlled = (controlled_list IS NOT NULL)", name: "ck_medication_catalog_items_controlled_list"
    t.check_constraint "parse_status::text = 'ok'::text OR hidden", name: "ck_medication_catalog_items_review_hidden"
    t.check_constraint "(parse_status::text = 'review'::text) OR strength IS NOT NULL", name: "ck_medication_catalog_items_strength"
    t.check_constraint "parse_status::text = ANY (ARRAY['ok'::text, 'review'::text])", name: "ck_medication_catalog_items_parse_status"
    t.check_constraint "status::text = ANY (ARRAY['active'::text, 'removed'::text])", name: "ck_medication_catalog_items_status"
    t.check_constraint "vmp_code IS NULL OR vmp_code::text ~ '^[@0-9A-Za-z]{1,25}$'::text", name: "ck_medication_catalog_items_vmp_code"
  end

  create_table "medication_catalog_releases", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "activated_at"
    t.integer "added_count", default: 0, null: false
    t.integer "changed_count", default: 0, null: false
    t.datetime "created_at", null: false
    t.integer "hidden_count", default: 0, null: false
    t.datetime "imported_at", null: false
    t.string "imported_by", limit: 80, null: false
    t.integer "items_count", default: 0, null: false
    t.integer "removed_count", default: 0, null: false
    t.string "source", default: "catmat_6505", null: false
    t.string "status", default: "importing", null: false
    t.datetime "updated_at", null: false
    t.index ["status"], name: "idx_medication_catalog_releases_one_active", unique: true, where: "((status)::text = 'active'::text)"
    t.index ["status"], name: "idx_medication_catalog_releases_one_importing", unique: true, where: "((status)::text = 'importing'::text)"
    t.check_constraint "(status::text = 'active'::text) <= (activated_at IS NOT NULL)", name: "ck_medication_catalog_releases_activation"
    t.check_constraint "status::text = ANY (ARRAY['importing'::text, 'active'::text, 'superseded'::text, 'failed'::text])", name: "ck_medication_catalog_releases_status"
  end

  create_table "notifiable_disease_versions", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.date "effective_from", null: false
    t.string "notes", limit: 500
    t.string "ordinance", limit: 200, null: false
    t.uuid "published_by_maintainer_id"
    t.jsonb "sources"
    t.integer "version", null: false
    t.index ["version"], name: "idx_notifiable_disease_versions_version", unique: true
    t.check_constraint "version >= 1", name: "ck_notifiable_disease_versions_version"
  end

  create_table "notifiable_diseases", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.jsonb "ciap2", null: false
    t.jsonb "cid10", null: false
    t.string "code", limit: 48, null: false
    t.string "deadline", null: false
    t.uuid "list_version_id", null: false
    t.string "name", limit: 120, null: false
    t.string "notes", limit: 300
    t.integer "repeat_after_days", null: false
    t.string "sinan_form", limit: 60
    t.jsonb "sources", null: false
    t.index ["list_version_id", "code"], name: "idx_notifiable_diseases_version_code", unique: true
    t.check_constraint "code::text ~ '^[a-z][a-z0-9_]{1,47}$'::text AND code::text !~ '^local_'::text", name: "ck_notifiable_diseases_code"
    t.check_constraint "deadline::text = ANY (ARRAY['immediate'::text, 'weekly'::text])", name: "ck_notifiable_diseases_deadline"
    t.check_constraint "jsonb_typeof(cid10) = 'array'::text AND jsonb_typeof(ciap2) = 'array'::text", name: "ck_notifiable_diseases_codes"
    t.check_constraint "repeat_after_days >= 1 AND repeat_after_days <= 36500", name: "ck_notifiable_diseases_repeat"
  end

  create_table "obm_presentations", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.boolean "active", default: true, null: false
    t.string "ampp_code", null: false
    t.string "anvisa_registration", limit: 13
    t.integer "catmat_code"
    t.datetime "created_at", null: false
    t.string "description", limit: 500, null: false
    t.datetime "imported_at", null: false
    t.string "manufacturer_cnpj", limit: 14
    t.datetime "updated_at", null: false
    t.string "vmp_code", null: false
    t.index ["ampp_code"], name: "idx_obm_presentations_ampp", unique: true
    t.index ["catmat_code"], name: "idx_obm_presentations_catmat"
    t.index ["vmp_code"], name: "idx_obm_presentations_vmp"
    t.check_constraint "ampp_code::text ~ '^[@0-9A-Za-z]{1,25}$'::text AND vmp_code::text ~ '^[@0-9A-Za-z]{1,25}$'::text", name: "ck_obm_presentations_codes"
    t.check_constraint "anvisa_registration IS NULL OR anvisa_registration::text ~ '^[0-9]{1,13}$'::text", name: "ck_obm_presentations_anvisa"
    t.check_constraint "catmat_code IS NULL OR catmat_code > 0", name: "ck_obm_presentations_catmat"
    t.check_constraint "char_length(description::text) >= 1 AND char_length(description::text) <= 500", name: "ck_obm_presentations_description"
    t.check_constraint "manufacturer_cnpj IS NULL OR manufacturer_cnpj::text ~ '^[0-9]{14}$'::text", name: "ck_obm_presentations_cnpj"
  end

  create_table "operator_sessions", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "ip_address"
    t.integer "mfa_failed_attempts", default: 0, null: false
    t.datetime "mfa_verified_at"
    t.uuid "operator_id", null: false
    t.datetime "updated_at", null: false
    t.string "user_agent"
    t.index ["operator_id"], name: "index_operator_sessions_on_operator_id"
  end

  create_table "operators", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.datetime "deactivated_at"
    t.string "email_address", null: false
    t.boolean "otp_enabled", default: false, null: false
    t.jsonb "otp_recovery_codes", default: [], null: false
    t.string "otp_secret"
    t.string "password_digest", null: false
    t.datetime "updated_at", null: false
    t.index "lower((email_address)::text)", name: "index_operators_on_lower_email", unique: true
  end

  create_table "platform_events", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "name", null: false
    t.datetime "occurred_at", null: false
    t.jsonb "payload", default: {}, null: false
    t.datetime "published_at"
    t.datetime "updated_at", null: false
    t.index ["name"], name: "index_platform_events_on_name"
    t.index ["occurred_at"], name: "idx_platform_events_pending", where: "(published_at IS NULL)"
    t.index ["occurred_at"], name: "index_platform_events_on_occurred_at"
  end

  create_table "signature_provider_checks", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.datetime "last_check_at", null: false
    t.boolean "last_check_ok", null: false
    t.string "provider", null: false
    t.datetime "updated_at", null: false
    t.index ["provider"], name: "index_signature_provider_checks_on_provider", unique: true
    t.check_constraint "provider::text = ANY (ARRAY['vidaas'::text, 'birdid'::text, 'safeid'::text, 'neoid'::text, 'remoteid'::text, 'simulated'::text])", name: "ck_signature_provider_checks_provider"
  end

  create_table "sigtap_attributes", force: :cascade do |t|
    t.string "code", limit: 3, null: false
    t.text "name", null: false
    t.uuid "release_id", null: false
    t.index ["release_id", "code"], name: "idx_sigtap_attributes_unique", unique: true
  end

  create_table "sigtap_financings", force: :cascade do |t|
    t.string "code", limit: 2, null: false
    t.text "name", null: false
    t.uuid "release_id", null: false
    t.index ["release_id", "code"], name: "idx_sigtap_financings_unique", unique: true
  end

  create_table "sigtap_procedure_attributes", force: :cascade do |t|
    t.string "attribute_code", limit: 3, null: false
    t.string "procedure_code", limit: 10, null: false
    t.uuid "release_id", null: false
    t.index ["release_id", "procedure_code", "attribute_code"], name: "idx_sigtap_procedure_attributes_unique", unique: true
  end

  create_table "sigtap_procedure_cbos", force: :cascade do |t|
    t.string "cbo_code", limit: 6, null: false
    t.string "procedure_code", limit: 10, null: false
    t.uuid "release_id", null: false
    t.index ["release_id", "procedure_code", "cbo_code"], name: "idx_sigtap_procedure_cbos_unique", unique: true
  end

  create_table "sigtap_procedure_cids", force: :cascade do |t|
    t.string "cid_code", limit: 4, null: false
    t.boolean "principal", default: false, null: false
    t.string "procedure_code", limit: 10, null: false
    t.uuid "release_id", null: false
    t.index ["release_id", "procedure_code", "cid_code"], name: "idx_sigtap_procedure_cids_unique", unique: true
  end

  create_table "sigtap_procedure_compatibilities", force: :cascade do |t|
    t.string "compatibility_type", limit: 1, null: false
    t.integer "max_quantity"
    t.string "principal_code", limit: 10, null: false
    t.string "principal_instrument_code", limit: 2, null: false
    t.uuid "release_id", null: false
    t.string "secondary_code", limit: 10, null: false
    t.string "secondary_instrument_code", limit: 2, null: false
    t.index ["release_id", "principal_code", "principal_instrument_code", "secondary_code", "secondary_instrument_code", "compatibility_type"], name: "idx_sigtap_procedure_compatibilities_unique", unique: true
  end

  create_table "sigtap_procedure_habilitations", force: :cascade do |t|
    t.string "habilitation_code", limit: 4, null: false
    t.string "habilitation_group", limit: 4
    t.string "procedure_code", limit: 10, null: false
    t.uuid "release_id", null: false
    t.index "release_id, procedure_code, habilitation_code, COALESCE(habilitation_group, ''::character varying)", name: "idx_sigtap_procedure_habilitations_unique", unique: true
  end

  create_table "sigtap_procedure_instruments", force: :cascade do |t|
    t.string "instrument_code", limit: 2, null: false
    t.string "instrument_name", null: false
    t.string "procedure_code", limit: 10, null: false
    t.uuid "release_id", null: false
    t.index ["release_id", "procedure_code", "instrument_code"], name: "idx_sigtap_procedure_instruments_unique", unique: true
  end

  create_table "sigtap_procedures", force: :cascade do |t|
    t.integer "age_max_months"
    t.integer "age_min_months"
    t.integer "amount_sa_cents"
    t.integer "amount_sh_cents"
    t.integer "amount_sp_cents"
    t.string "code", limit: 10, null: false
    t.string "complexity", limit: 1
    t.string "financing_code", limit: 2
    t.integer "max_quantity"
    t.integer "max_stay_days"
    t.text "name", null: false
    t.uuid "release_id", null: false
    t.string "rubric_code", limit: 6
    t.string "sex", limit: 1
    t.index ["release_id", "code"], name: "index_sigtap_procedures_on_release_id_and_code", unique: true
    t.check_constraint "((max_quantity IS NULL) OR (max_quantity > 0)) AND ((max_stay_days IS NULL) OR (max_stay_days > 0))", name: "ck_sigtap_procedures_limits"
  end

  create_table "sncr_checks", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "last_check_at", null: false
    t.boolean "last_check_ok", null: false
    t.string "target", null: false
    t.index ["target"], name: "index_sncr_checks_on_target", unique: true
    t.check_constraint "target::text = ANY (ARRAY['real'::text, 'simulated'::text])", name: "ck_sncr_checks_target"
  end

  create_table "solid_cache_entries", force: :cascade do |t|
    t.integer "byte_size", null: false
    t.datetime "created_at", null: false
    t.binary "key", null: false
    t.bigint "key_hash", null: false
    t.binary "value", null: false
    t.index ["byte_size"], name: "index_solid_cache_entries_on_byte_size"
    t.index ["key_hash", "byte_size"], name: "index_solid_cache_entries_on_key_hash_and_byte_size"
    t.index ["key_hash"], name: "index_solid_cache_entries_on_key_hash", unique: true
  end

  create_table "solid_queue_blocked_executions", force: :cascade do |t|
    t.string "concurrency_key", null: false
    t.datetime "created_at", null: false
    t.datetime "expires_at", null: false
    t.bigint "job_id", null: false
    t.integer "priority", default: 0, null: false
    t.string "queue_name", null: false
    t.index ["concurrency_key", "priority", "job_id"], name: "index_solid_queue_blocked_executions_for_release"
    t.index ["expires_at", "concurrency_key"], name: "index_solid_queue_blocked_executions_for_maintenance"
    t.index ["job_id"], name: "index_solid_queue_blocked_executions_on_job_id", unique: true
  end

  create_table "solid_queue_claimed_executions", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "job_id", null: false
    t.bigint "process_id"
    t.index ["job_id"], name: "index_solid_queue_claimed_executions_on_job_id", unique: true
    t.index ["process_id", "job_id"], name: "index_solid_queue_claimed_executions_on_process_id_and_job_id"
  end

  create_table "solid_queue_failed_executions", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.text "error"
    t.bigint "job_id", null: false
    t.index ["job_id"], name: "index_solid_queue_failed_executions_on_job_id", unique: true
  end

  create_table "solid_queue_jobs", force: :cascade do |t|
    t.string "active_job_id"
    t.text "arguments"
    t.string "class_name", null: false
    t.string "concurrency_key"
    t.datetime "created_at", null: false
    t.datetime "finished_at"
    t.integer "priority", default: 0, null: false
    t.string "queue_name", null: false
    t.datetime "scheduled_at"
    t.datetime "updated_at", null: false
    t.index ["active_job_id"], name: "index_solid_queue_jobs_on_active_job_id"
    t.index ["class_name"], name: "index_solid_queue_jobs_on_class_name"
    t.index ["finished_at"], name: "index_solid_queue_jobs_on_finished_at"
    t.index ["queue_name", "finished_at"], name: "index_solid_queue_jobs_for_filtering"
    t.index ["scheduled_at", "finished_at"], name: "index_solid_queue_jobs_for_alerting"
  end

  create_table "solid_queue_pauses", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "queue_name", null: false
    t.index ["queue_name"], name: "index_solid_queue_pauses_on_queue_name", unique: true
  end

  create_table "solid_queue_processes", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "hostname"
    t.string "kind", null: false
    t.datetime "last_heartbeat_at", null: false
    t.text "metadata"
    t.string "name", null: false
    t.integer "pid", null: false
    t.bigint "supervisor_id"
    t.index ["last_heartbeat_at"], name: "index_solid_queue_processes_on_last_heartbeat_at"
    t.index ["name", "supervisor_id"], name: "index_solid_queue_processes_on_name_and_supervisor_id", unique: true
    t.index ["supervisor_id"], name: "index_solid_queue_processes_on_supervisor_id"
  end

  create_table "solid_queue_ready_executions", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "job_id", null: false
    t.integer "priority", default: 0, null: false
    t.string "queue_name", null: false
    t.index ["job_id"], name: "index_solid_queue_ready_executions_on_job_id", unique: true
    t.index ["priority", "job_id"], name: "index_solid_queue_poll_all"
    t.index ["queue_name", "priority", "job_id"], name: "index_solid_queue_poll_by_queue"
  end

  create_table "solid_queue_recurring_executions", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "job_id", null: false
    t.datetime "run_at", null: false
    t.string "task_key", null: false
    t.index ["job_id"], name: "index_solid_queue_recurring_executions_on_job_id", unique: true
    t.index ["task_key", "run_at"], name: "index_solid_queue_recurring_executions_on_task_key_and_run_at", unique: true
  end

  create_table "solid_queue_recurring_tasks", force: :cascade do |t|
    t.text "arguments"
    t.string "class_name"
    t.string "command", limit: 2048
    t.datetime "created_at", null: false
    t.text "description"
    t.string "key", null: false
    t.integer "priority", default: 0
    t.string "queue_name"
    t.string "schedule", null: false
    t.boolean "static", default: true, null: false
    t.datetime "updated_at", null: false
    t.index ["key"], name: "index_solid_queue_recurring_tasks_on_key", unique: true
    t.index ["static"], name: "index_solid_queue_recurring_tasks_on_static"
  end

  create_table "solid_queue_scheduled_executions", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "job_id", null: false
    t.integer "priority", default: 0, null: false
    t.string "queue_name", null: false
    t.datetime "scheduled_at", null: false
    t.index ["job_id"], name: "index_solid_queue_scheduled_executions_on_job_id", unique: true
    t.index ["scheduled_at", "priority", "job_id"], name: "index_solid_queue_dispatch_all"
  end

  create_table "solid_queue_semaphores", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.datetime "expires_at", null: false
    t.string "key", null: false
    t.datetime "updated_at", null: false
    t.integer "value", default: 1, null: false
    t.index ["expires_at"], name: "index_solid_queue_semaphores_on_expires_at"
    t.index ["key", "value"], name: "index_solid_queue_semaphores_on_key_and_value"
    t.index ["key"], name: "index_solid_queue_semaphores_on_key", unique: true
  end

  create_table "supply_catalog_items", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.integer "catmat_code", null: false
    t.integer "class_code", null: false
    t.datetime "created_at", null: false
    t.text "description", null: false
    t.uuid "first_release_id", null: false
    t.string "group", null: false
    t.boolean "hidden", default: false, null: false
    t.uuid "last_release_id", null: false
    t.integer "pdm_code"
    t.text "pdm_name", null: false
    t.text "search_text", null: false
    t.string "sigtap_code", limit: 10
    t.datetime "source_updated_at"
    t.string "status", default: "active", null: false
    t.string "supply_unit", limit: 20, null: false
    t.boolean "unit_review", default: false, null: false
    t.datetime "updated_at", null: false
    t.index ["catmat_code"], name: "idx_supply_catalog_items_catmat_code", unique: true
    t.index ["group"], name: "idx_supply_catalog_items_group"
    t.index ["status", "hidden"], name: "idx_supply_catalog_items_searchable"
    t.check_constraint "catmat_code > 0", name: "ck_supply_catalog_items_catmat_code"
    t.check_constraint "class_code = ANY (ARRAY[6515, 6550])", name: "ck_supply_catalog_items_class_code"
    t.check_constraint "\"group\"::text = ANY (ARRAY['glucose_strip'::text, 'lancet'::text, 'insulin_syringe'::text, 'pen_needle'::text, 'ostomy_bag'::text, 'ostomy_accessory'::text, 'other'::text])", name: "ck_supply_catalog_items_group"
    t.check_constraint "sigtap_code IS NULL OR sigtap_code::text ~ '^[0-9]{10}$'::text", name: "ck_supply_catalog_items_sigtap_code"
    t.check_constraint "status::text = ANY (ARRAY['active'::text, 'removed'::text])", name: "ck_supply_catalog_items_status"
  end

  create_table "supply_catalog_releases", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "activated_at"
    t.integer "added_count", default: 0, null: false
    t.integer "changed_count", default: 0, null: false
    t.datetime "created_at", null: false
    t.integer "hidden_count", default: 0, null: false
    t.datetime "imported_at", null: false
    t.string "imported_by", limit: 80, null: false
    t.integer "items_count", default: 0, null: false
    t.integer "removed_count", default: 0, null: false
    t.string "source", default: "catmat_6515_6550", null: false
    t.string "status", default: "importing", null: false
    t.datetime "updated_at", null: false
    t.index ["status"], name: "idx_supply_catalog_releases_one_active", unique: true, where: "((status)::text = 'active'::text)"
    t.index ["status"], name: "idx_supply_catalog_releases_one_importing", unique: true, where: "((status)::text = 'importing'::text)"
    t.check_constraint "(status::text = 'active'::text) <= (activated_at IS NOT NULL)", name: "ck_supply_catalog_releases_activation"
    t.check_constraint "status::text = ANY (ARRAY['importing'::text, 'active'::text, 'superseded'::text, 'failed'::text])", name: "ck_supply_catalog_releases_status"
  end

  create_table "terminology_releases", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "activated_at"
    t.datetime "created_at", null: false
    t.datetime "imported_at", null: false
    t.string "imported_by", limit: 80, null: false
    t.string "kind", null: false
    t.string "source_sha256", limit: 64, null: false
    t.string "status", default: "importing", null: false
    t.datetime "updated_at", null: false
    t.string "version", limit: 20, null: false
    t.index ["kind", "status", "version"], name: "idx_terminology_releases_lookup"
    t.index ["kind", "version"], name: "idx_terminology_releases_one_active", unique: true, where: "((status)::text = 'active'::text)"
    t.check_constraint "kind::text <> 'sigtap'::text OR version::text ~ '^[0-9]{6}$'::text", name: "ck_terminology_releases_sigtap_version"
    t.check_constraint "kind::text = ANY (ARRAY['cid10'::text, 'ciap2'::text, 'sigtap'::text])", name: "ck_terminology_releases_kind"
    t.check_constraint "status::text = ANY (ARRAY['importing'::text, 'active'::text, 'superseded'::text, 'failed'::text])", name: "ck_terminology_releases_status"
  end

  create_table "unknown_channels", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.datetime "first_seen_at", null: false
    t.integer "hits", default: 1, null: false
    t.datetime "last_seen_at", null: false
    t.string "phone_number_id", null: false
    t.jsonb "sample_change", default: {}, null: false
    t.datetime "updated_at", null: false
    t.index ["phone_number_id"], name: "index_unknown_channels_on_phone_number_id", unique: true
  end

  add_foreign_key "active_storage_attachments", "active_storage_blobs", column: "blob_id"
  add_foreign_key "active_storage_variant_records", "active_storage_blobs", column: "blob_id"
  add_foreign_key "anvisa_list_substances", "anvisa_list_releases", column: "release_id"
  add_foreign_key "ciap2_codes", "terminology_releases", column: "release_id"
  add_foreign_key "cid10_codes", "terminology_releases", column: "release_id"
  add_foreign_key "city_analytics_indicators", "cities"
  add_foreign_key "city_channels", "cities"
  add_foreign_key "city_features", "cities"
  add_foreign_key "city_features", "maintainers", column: "changed_by_maintainer_id"
  add_foreign_key "city_grants", "cities"
  add_foreign_key "city_production_summaries", "cities"
  add_foreign_key "cnes_establishments", "cnes_snapshots", column: "snapshot_id", on_delete: :cascade
  add_foreign_key "cnes_professional_bonds", "cnes_snapshots", column: "snapshot_id", on_delete: :cascade
  add_foreign_key "cnes_teams", "cnes_snapshots", column: "snapshot_id", on_delete: :cascade
  add_foreign_key "field_maps", "cities"
  add_foreign_key "lab_analyte_templates", "lab_exam_templates"
  add_foreign_key "medication_catalog_items", "medication_catalog_releases", column: "first_release_id"
  add_foreign_key "medication_catalog_items", "medication_catalog_releases", column: "last_release_id"
  add_foreign_key "notifiable_diseases", "notifiable_disease_versions", column: "list_version_id"
  add_foreign_key "operator_sessions", "operators"
  add_foreign_key "sigtap_attributes", "terminology_releases", column: "release_id"
  add_foreign_key "sigtap_financings", "terminology_releases", column: "release_id"
  add_foreign_key "sigtap_procedure_attributes", "terminology_releases", column: "release_id"
  add_foreign_key "sigtap_procedure_cbos", "terminology_releases", column: "release_id"
  add_foreign_key "sigtap_procedure_cids", "terminology_releases", column: "release_id"
  add_foreign_key "sigtap_procedure_compatibilities", "terminology_releases", column: "release_id"
  add_foreign_key "sigtap_procedure_habilitations", "terminology_releases", column: "release_id"
  add_foreign_key "sigtap_procedure_instruments", "terminology_releases", column: "release_id"
  add_foreign_key "sigtap_procedures", "terminology_releases", column: "release_id"
  add_foreign_key "solid_queue_blocked_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_claimed_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_failed_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_ready_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_recurring_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_scheduled_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "supply_catalog_items", "supply_catalog_releases", column: "first_release_id"
  add_foreign_key "supply_catalog_items", "supply_catalog_releases", column: "last_release_id"
end
