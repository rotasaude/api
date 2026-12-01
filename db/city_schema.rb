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

ActiveRecord::Schema[8.1].define(version: 2026_12_01_900003) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "btree_gist"
  enable_extension "citext"
  enable_extension "pg_catalog.plpgsql"
  enable_extension "pgcrypto"

  create_table "alert_recipients", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.boolean "active", default: true, null: false
    t.string "channel", null: false
    t.datetime "created_at", null: false
    t.string "destination", null: false
    t.integer "escalation_order", default: 0, null: false
    t.datetime "updated_at", null: false
    t.index ["escalation_order"], name: "index_alert_recipients_on_escalation_order"
    t.check_constraint "channel::text = ANY (ARRAY['whatsapp'::character varying::text, 'email'::character varying::text])", name: "ck_alert_recipients_channel"
  end

  create_table "analytics_daily_facts", force: :cascade do |t|
    t.datetime "consolidated_at", null: false
    t.date "day", null: false
    t.string "dim", default: "", null: false
    t.uuid "health_unit_id"
    t.string "metric", null: false
    t.uuid "neighborhood_id"
    t.string "protocol_name"
    t.integer "protocol_version"
    t.string "question_id"
    t.string "tier"
    t.integer "value", null: false
    t.index ["day", "metric", "health_unit_id", "neighborhood_id", "protocol_name", "protocol_version", "tier", "question_id", "dim"], name: "idx_analytics_facts_cell", unique: true, nulls_not_distinct: true
    t.index ["metric", "day"], name: "idx_analytics_facts_metric_day"
    t.index ["metric", "health_unit_id", "day"], name: "idx_analytics_facts_metric_unit_day"
    t.index ["metric", "neighborhood_id", "day"], name: "idx_analytics_facts_metric_neighborhood_day"
    t.check_constraint "metric::text = ANY (ARRAY['triage.started', 'triage.completed', 'triage.aborted', 'attendance.checked_in', 'attendance.closed', 'attendance.wait', 'appointment.ended', 'request.opened', 'request.closed', 'calibration.outcome', 'epi.answer']::text[])", name: "ck_analytics_facts_metric"
    t.check_constraint "value >= 1", name: "ck_analytics_facts_value"
  end

  create_table "analytics_runs", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "error", limit: 500
    t.datetime "finished_at"
    t.string "kind", null: false
    t.datetime "published_at"
    t.datetime "started_at", null: false
    t.string "status", null: false
    t.date "window_from", null: false
    t.date "window_to", null: false
    t.index ["started_at"], name: "idx_analytics_runs_started_at"
    t.check_constraint "kind::text = ANY (ARRAY['scheduled', 'rebuild']::text[])", name: "ck_analytics_runs_kind"
    t.check_constraint "status::text = ANY (ARRAY['running', 'succeeded', 'failed']::text[])", name: "ck_analytics_runs_status"
    t.check_constraint "window_from <= window_to", name: "ck_analytics_runs_window"
  end

  create_table "animals", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.date "birth_estimate_on"
    t.string "breed", limit: 60
    t.string "coat", limit: 40
    t.boolean "community", default: false, null: false
    t.datetime "created_at", null: false
    t.uuid "created_by_user_id", null: false
    t.uuid "household_id"
    t.text "microchip"
    t.string "name", limit: 60
    t.boolean "neutered", default: false, null: false
    t.string "registry_number", limit: 20
    t.string "sex", null: false
    t.string "size"
    t.string "species", null: false
    t.string "status", default: "active", null: false
    t.date "status_on"
    t.uuid "tutor_patient_id"
    t.datetime "updated_at", null: false
    t.integer "version", default: 1, null: false
    t.index "lower((registry_number)::text)", name: "idx_animals_registry_number", unique: true, where: "(registry_number IS NOT NULL)"
    t.index ["household_id"], name: "idx_animals_household", where: "(household_id IS NOT NULL)"
    t.index ["microchip"], name: "idx_animals_microchip", unique: true, where: "(microchip IS NOT NULL)"
    t.index ["tutor_patient_id"], name: "idx_animals_tutor", where: "(tutor_patient_id IS NOT NULL)"
    t.check_constraint "sex::text = ANY (ARRAY['male'::text, 'female'::text, 'unknown'::text])", name: "ck_animals_sex"
    t.check_constraint "size IS NULL OR size::text = ANY (ARRAY['small'::text, 'medium'::text, 'large'::text])", name: "ck_animals_size"
    t.check_constraint "species::text = ANY (ARRAY['dog'::text, 'cat'::text, 'other'::text])", name: "ck_animals_species"
    t.check_constraint "status::text = ANY (ARRAY['active'::text, 'deceased'::text, 'missing'::text, 'transferred'::text])", name: "ck_animals_status"
    t.check_constraint "tutor_patient_id IS NULL OR community = false", name: "ck_animals_tutor"
    t.check_constraint "version >= 1", name: "ck_animals_version"
  end

  create_table "apac_export_links", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "apac_export_id", null: false
    t.uuid "performed_procedure_id", null: false
    t.uuid "regulation_authorization_id", null: false
    t.integer "units", null: false
    t.index ["apac_export_id", "regulation_authorization_id", "performed_procedure_id"], name: "idx_apac_export_links_unique", unique: true
    t.index ["performed_procedure_id"], name: "index_apac_export_links_on_performed_procedure_id"
    t.index ["regulation_authorization_id"], name: "index_apac_export_links_on_regulation_authorization_id"
    t.check_constraint "units >= 1", name: "ck_apac_export_links_units"
  end

  create_table "apac_exports", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.integer "apacs", null: false
    t.string "competence", limit: 6, null: false
    t.text "file", null: false
    t.datetime "generated_at", null: false
    t.uuid "generated_by_user_id", null: false
    t.uuid "health_unit_id", null: false
    t.string "layout_version", limit: 20, null: false
    t.string "sha256", limit: 64, null: false
    t.integer "version", null: false
    t.index ["health_unit_id", "competence", "version"], name: "idx_apac_exports_version", unique: true
    t.check_constraint "competence::text ~ '^[0-9]{4}(0[1-9]|1[0-2])$'::text AND sha256::text ~ '^[0-9a-f]{64}$'::text", name: "ck_apac_exports_format"
    t.check_constraint "version >= 1 AND apacs >= 0", name: "ck_apac_exports_numbers"
  end

  create_table "appointment_notices", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "appointment_id", null: false
    t.uuid "citizen_id", null: false
    t.datetime "created_at", null: false
    t.datetime "read_at"
    t.index ["appointment_id"], name: "index_appointment_notices_on_appointment_id", unique: true
    t.index ["citizen_id"], name: "index_appointment_notices_on_citizen_id"
  end

  create_table "appointment_reminders", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "appointment_id", null: false
    t.datetime "created_at", null: false
    t.string "error"
    t.string "status", null: false
    t.index ["appointment_id"], name: "index_appointment_reminders_on_appointment_id", unique: true
    t.check_constraint "status::text = ANY (ARRAY['sent'::character varying, 'failed'::character varying]::text[])", name: "ck_appointment_reminders_status"
  end

  create_table "appointment_request_triages", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.uuid "request_id", null: false
    t.uuid "triage_id", null: false
    t.index ["request_id", "triage_id"], name: "idx_appointment_request_triages_pair", unique: true
    t.index ["triage_id"], name: "index_appointment_request_triages_on_triage_id"
  end

  create_table "appointment_requests", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "appointment_type_key", default: "retorno", null: false
    t.uuid "citizen_id", null: false
    t.datetime "closed_at"
    t.uuid "closed_by_user_id"
    t.string "closed_reason"
    t.datetime "created_at", null: false
    t.text "dismiss_reason"
    t.date "due_on", null: false
    t.string "kind", null: false
    t.uuid "moved_from_request_id"
    t.text "note"
    t.uuid "origin_attendance_id"
    t.uuid "origin_care_line_enrollment_id"
    t.uuid "origin_regulation_request_id"
    t.uuid "origin_screening_id"
    t.uuid "origin_triage_id"
    t.uuid "origin_unit_id"
    t.string "preferred_period"
    t.string "priority", default: "routine", null: false
    t.string "reopened_reason"
    t.integer "reschedule_count", default: 0, null: false
    t.text "reschedule_note"
    t.string "reschedule_reason_code"
    t.uuid "root_triage_id"
    t.string "status", default: "open", null: false
    t.uuid "target_unit_id"
    t.datetime "updated_at", null: false
    t.index ["citizen_id", "appointment_type_key"], name: "idx_appointment_requests_one_live_triage_type", unique: true, where: "kind::text = 'triage'::text AND status::text = ANY (ARRAY['open', 'scheduled']::text[])"
    t.index ["citizen_id"], name: "index_appointment_requests_on_citizen_id"
    t.index ["closed_by_user_id"], name: "index_appointment_requests_on_closed_by_user_id"
    t.index ["moved_from_request_id"], name: "index_appointment_requests_on_moved_from_request_id", unique: true
    t.index ["origin_attendance_id"], name: "index_appointment_requests_on_origin_attendance_id", unique: true, where: "((closed_reason)::text IS DISTINCT FROM 'moved'::text)"
    t.index ["origin_care_line_enrollment_id"], name: "idx_appointment_requests_one_live_care_line", unique: true, where: "origin_care_line_enrollment_id IS NOT NULL AND status::text = ANY (ARRAY['open'::text, 'scheduled'::text])"
    t.index ["origin_regulation_request_id"], name: "idx_appointment_requests_one_live_regulated", unique: true, where: "origin_regulation_request_id IS NOT NULL AND status::text = ANY (ARRAY['open'::text, 'scheduled'::text])"
    t.index ["origin_screening_id"], name: "index_appointment_requests_on_origin_screening_id", unique: true, where: "((closed_reason)::text IS DISTINCT FROM 'moved'::text)"
    t.index ["origin_triage_id"], name: "index_appointment_requests_on_origin_triage_id"
    t.index ["origin_unit_id"], name: "index_appointment_requests_on_origin_unit_id"
    t.index ["root_triage_id"], name: "index_appointment_requests_on_root_triage_id"
    t.index ["target_unit_id", "status", "due_on"], name: "idx_appointment_requests_queue"
    t.index ["target_unit_id"], name: "index_appointment_requests_on_target_unit_id"
    t.check_constraint "(closed_reason IS DISTINCT FROM 'dismissed' AND dismiss_reason IS NULL) OR (closed_reason = 'dismissed' AND dismiss_reason IS NOT NULL AND length(btrim(dismiss_reason)) >= 10)", name: "ck_appointment_requests_dismiss_reason"
    t.check_constraint "closed_reason IS NULL OR closed_reason::text = ANY (ARRAY['fulfilled', 'citizen_cancelled', 'dismissed', 'moved', 'consent_revoked']::text[])", name: "ck_appointment_requests_closed_reason"
    t.check_constraint "(status::text <> 'closed'::text AND closed_reason IS NULL AND closed_at IS NULL) OR (status::text = 'closed'::text AND closed_reason IS NOT NULL AND closed_at IS NOT NULL)", name: "ck_appointment_requests_closing"
    t.check_constraint "((kind)::text = 'care_line'::text) = (origin_care_line_enrollment_id IS NOT NULL) AND ((kind)::text = ANY (ARRAY['care_line'::text, 'regulated'::text]) OR origin_attendance_id IS NOT NULL OR root_triage_id IS NOT NULL) AND ((kind)::text <> ALL (ARRAY['care_line'::text, 'regulated'::text]) OR (origin_unit_id IS NOT NULL AND target_unit_id IS NOT NULL))", name: "ck_appointment_requests_care_line"
    t.check_constraint "kind::text = ANY (ARRAY['return'::text, 'referral'::text, 'triage'::text, 'screening'::text, 'care_line'::text, 'regulated'::text])", name: "ck_appointment_requests_kind"
    t.check_constraint "((kind)::text = 'regulated'::text) = (origin_regulation_request_id IS NOT NULL)", name: "ck_appointment_requests_regulated"
    t.check_constraint "(kind::text = 'screening'::text) = (origin_screening_id IS NOT NULL)", name: "ck_appointment_requests_screening_kind"
    t.check_constraint "origin_screening_id IS NULL OR origin_attendance_id IS NOT NULL", name: "ck_appointment_requests_screening_origin"
    t.check_constraint "(kind::text = 'triage'::text) = (origin_triage_id IS NOT NULL)", name: "ck_appointment_requests_triage_kind"
    t.check_constraint "num_nonnulls(origin_attendance_id, origin_triage_id, origin_care_line_enrollment_id, origin_regulation_request_id) = 1", name: "ck_appointment_requests_origin"
    t.check_constraint "origin_attendance_id IS NULL OR (origin_unit_id IS NOT NULL AND target_unit_id IS NOT NULL)", name: "ck_appointment_requests_attendance_units"
    t.check_constraint "preferred_period IS NULL OR preferred_period::text = ANY (ARRAY['morning', 'afternoon', 'any']::text[])", name: "ck_appointment_requests_preferred_period"
    t.check_constraint "priority::text = ANY (ARRAY['routine', 'priority']::text[])", name: "ck_appointment_requests_priority"
    t.check_constraint "reschedule_count >= 0", name: "ck_appointment_requests_reschedule_count"
    t.check_constraint "reschedule_note IS NULL OR length(reschedule_note) <= 200", name: "ck_appointment_requests_reschedule_note"
    t.check_constraint "reschedule_reason_code IS NULL OR reschedule_reason_code::text = ANY (ARRAY['work', 'health', 'transport', 'other']::text[])", name: "ck_appointment_requests_reschedule_reason_code"
    t.check_constraint "kind::text <> 'return'::text OR origin_unit_id = target_unit_id OR moved_from_request_id IS NOT NULL", name: "ck_appointment_requests_return_same_unit"
    t.check_constraint "reopened_reason IS NULL OR reopened_reason::text = ANY (ARRAY['expired', 'no_show', 'citizen_reschedule']::text[])", name: "ck_appointment_requests_reopened_reason"
    t.check_constraint "status::text = ANY (ARRAY['open', 'scheduled', 'closed']::text[])", name: "ck_appointment_requests_status"
  end

  create_table "appointment_types", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.boolean "active", default: true, null: false
    t.string "cbo_prefixes", default: [], null: false, array: true
    t.datetime "created_at", null: false
    t.integer "duration_minutes", null: false
    t.string "key", null: false
    t.string "name", null: false
    t.string "origin", null: false
    t.integer "position", default: 100, null: false
    t.datetime "updated_at", null: false
    t.index ["key"], name: "index_appointment_types_on_key", unique: true
    t.check_constraint "cardinality(cbo_prefixes) >= 1 AND cardinality(cbo_prefixes) <= 20", name: "ck_appointment_types_cbo_prefixes"
    t.check_constraint "duration_minutes >= 5 AND duration_minutes <= 240", name: "ck_appointment_types_duration"
    t.check_constraint "key::text ~ '^[a-z][a-z0-9_]{1,40}$'::text", name: "ck_appointment_types_key"
    t.check_constraint "origin::text = ANY (ARRAY['platform', 'city']::text[])", name: "ck_appointment_types_origin"
  end

  create_table "appointments", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "appointment_type_key"
    t.string "booking_kind", default: "legacy", null: false
    t.text "cancel_reason"
    t.uuid "citizen_id", null: false
    t.datetime "confirmation_deadline_at"
    t.datetime "confirmed_at"
    t.datetime "created_at", null: false
    t.datetime "ended_at"
    t.datetime "ends_at"
    t.text "fit_in_reason"
    t.uuid "health_unit_id", null: false
    t.uuid "moved_from_appointment_id"
    t.uuid "professional_id"
    t.datetime "reminded_at"
    t.uuid "request_id", null: false
    t.boolean "reschedule_requested", default: false, null: false
    t.datetime "scheduled_at", null: false
    t.uuid "scheduled_by_user_id", null: false
    t.uuid "shift_id"
    t.string "status", null: false
    t.datetime "updated_at", null: false
    t.index ["citizen_id", "scheduled_at"], name: "idx_appointments_citizen_time"
    t.index ["citizen_id"], name: "index_appointments_on_citizen_id"
    t.index ["health_unit_id", "scheduled_at"], name: "idx_appointments_unit_time"
    t.index ["health_unit_id"], name: "index_appointments_on_health_unit_id"
    t.index ["moved_from_appointment_id"], name: "index_appointments_on_moved_from_appointment_id", unique: true
    t.index ["professional_id", "scheduled_at"], name: "idx_appointments_professional_time"
    t.index ["request_id"], name: "idx_appointments_one_live_per_request", unique: true, where: "status IN ('scheduled', 'confirmed')"
    t.index ["request_id"], name: "index_appointments_on_request_id"
    t.index ["scheduled_by_user_id"], name: "index_appointments_on_scheduled_by_user_id"
    t.index ["shift_id"], name: "index_appointments_on_shift_id"
    t.check_constraint "booking_kind::text = 'legacy'::text OR (professional_id IS NOT NULL AND appointment_type_key IS NOT NULL AND ends_at IS NOT NULL AND shift_id IS NOT NULL)", name: "ck_appointments_booking_fields"
    t.check_constraint "booking_kind::text = ANY (ARRAY['slot', 'fit_in', 'legacy']::text[])", name: "ck_appointments_booking_kind"
    t.check_constraint "(status::text <> 'cancelled_by_citizen'::text AND cancel_reason IS NULL) OR (status::text = 'cancelled_by_citizen'::text AND cancel_reason IS NOT NULL AND length(btrim(cancel_reason)) >= 10)", name: "ck_appointments_cancel_reason"
    t.check_constraint "status::text <> 'scheduled'::text OR confirmation_deadline_at IS NOT NULL", name: "ck_appointments_deadline"
    t.check_constraint "(status::text = ANY (ARRAY['scheduled', 'confirmed']::text[])) = (ended_at IS NULL)", name: "ck_appointments_ended"
    t.check_constraint "ends_at IS NULL OR ends_at > scheduled_at", name: "ck_appointments_ends"
    t.check_constraint "((booking_kind::text = 'fit_in'::text) = (fit_in_reason IS NOT NULL)) AND (fit_in_reason IS NULL OR length(btrim(fit_in_reason)) >= 10)", name: "ck_appointments_fit_in_reason"
    t.check_constraint "status::text = ANY (ARRAY['scheduled', 'confirmed', 'checked_in', 'cancelled_by_citizen', 'expired', 'no_show', 'moved']::text[])", name: "ck_appointments_status"
    t.exclusion_constraint "professional_id WITH =, tsrange(scheduled_at, ends_at) WITH &&", where: "(booking_kind::text = 'slot'::text AND status::text = ANY (ARRAY['scheduled', 'confirmed', 'checked_in']::text[]))", using: :gist, name: "excl_appointments_slot_overlap"
  end

  create_table "attendance_calls", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "attendance_id", null: false
    t.uuid "call_location_id"
    t.datetime "called_at", null: false
    t.uuid "called_by_user_id", null: false
    t.datetime "created_at", null: false
    t.string "kind", null: false
    t.string "ticket", limit: 8
    t.index ["attendance_id", "called_at"], name: "idx_attendance_calls_attendance"
    t.index ["called_at"], name: "idx_attendance_calls_board", include: ["attendance_id", "ticket", "call_location_id", "kind"]
    t.check_constraint "(kind::text = ANY (ARRAY['classification'::text, 'care'::text])) AND (ticket IS NULL OR ticket::text ~ '^[A-Z]{1,3}-[0-9]{3,4}$'::text)", name: "ck_attendance_calls_domains"
  end

  create_table "attendances", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "appointment_id"
    t.datetime "called_at"
    t.uuid "called_by_user_id"
    t.datetime "checked_in_at", null: false
    t.uuid "checked_in_by_user_id", null: false
    t.string "check_in_method", null: false
    t.uuid "citizen_id"
    t.datetime "closed_at"
    t.uuid "closed_by_user_id"
    t.datetime "created_at", null: false
    t.text "exception_reason"
    t.uuid "health_unit_id", null: false
    t.string "origin_kind"
    t.string "outcome"
    t.uuid "patient_id"
    t.text "referral_note"
    t.boolean "referral_regulated", default: false, null: false
    t.uuid "referral_unit_id"
    t.string "status", default: "waiting", null: false
    t.string "ticket", limit: 8
    t.date "ticket_on"
    t.uuid "triage_id"
    t.index ["appointment_id"], name: "index_attendances_on_appointment_id", unique: true
    t.index ["called_by_user_id"], name: "index_attendances_on_called_by_user_id"
    t.index ["checked_in_by_user_id"], name: "index_attendances_on_checked_in_by_user_id"
    t.index ["citizen_id"], name: "index_attendances_on_citizen_id"
    t.index ["citizen_id", "checked_in_at"], name: "idx_attendances_citizen_checked_in"
    t.index ["closed_by_user_id"], name: "index_attendances_on_closed_by_user_id"
    t.index ["health_unit_id"], name: "index_attendances_on_health_unit_id"
    t.index ["health_unit_id", "ticket_on", "ticket"], name: "idx_attendances_ticket", unique: true, where: "(ticket IS NOT NULL)"
    t.index ["patient_id"], name: "index_attendances_on_patient_id"
    t.index ["patient_id", "health_unit_id"], name: "idx_attendances_open_walk_in", unique: true, where: "(((origin_kind)::text = 'walk_in'::text) AND ((status)::text <> 'closed'::text))"
    t.index ["referral_unit_id"], name: "index_attendances_on_referral_unit_id"
    t.index ["triage_id"], name: "index_attendances_on_triage_id", unique: true
    t.check_constraint "check_in_method::text = ANY (ARRAY['code'::text, 'cpf_exception'::text, 'urgency_reception'::text])", name: "ck_attendances_method"
    t.check_constraint "(check_in_method::text = 'code'::text AND exception_reason IS NULL) OR (check_in_method::text = 'cpf_exception'::text AND exception_reason IS NOT NULL AND length(btrim(exception_reason)) >= 10) OR (check_in_method::text = 'urgency_reception'::text AND exception_reason IS NULL)", name: "ck_attendances_exception_reason"
    t.check_constraint "(called_by_user_id IS NULL) = (called_at IS NULL)", name: "ck_attendances_calling"
    t.check_constraint "(status::text = 'waiting'::text AND called_at IS NULL AND outcome IS NULL AND closed_by_user_id IS NULL AND closed_at IS NULL AND referral_unit_id IS NULL AND referral_note IS NULL) OR (status::text = 'in_care'::text AND called_at IS NOT NULL AND outcome IS NULL AND closed_by_user_id IS NULL AND closed_at IS NULL AND referral_unit_id IS NULL AND referral_note IS NULL) OR (status::text = 'closed'::text AND outcome IS NOT NULL AND closed_by_user_id IS NOT NULL AND closed_at IS NOT NULL AND (called_at IS NULL OR outcome::text <> ALL (ARRAY['scheduled_from_screening'::text, 'oriented'::text])))", name: "ck_attendances_closing"
    t.check_constraint "origin_kind IS NOT NULL AND ((origin_kind::text = 'triage'::text AND triage_id IS NOT NULL AND appointment_id IS NULL) OR (origin_kind::text = 'appointment'::text AND appointment_id IS NOT NULL AND triage_id IS NULL) OR (origin_kind::text = 'walk_in'::text AND triage_id IS NULL AND appointment_id IS NULL AND patient_id IS NOT NULL AND citizen_id IS NULL))", name: "ck_attendances_origin"
    t.check_constraint "origin_kind::text = 'walk_in'::text OR citizen_id IS NOT NULL", name: "ck_attendances_citizen"
    t.check_constraint "(origin_kind::text = 'walk_in'::text) = (check_in_method::text = 'urgency_reception'::text)", name: "ck_attendances_walk_in_method"
    t.check_constraint "(ticket IS NULL) = (ticket_on IS NULL) AND (ticket IS NULL OR ticket::text ~ '^[A-Z]{1,3}-[0-9]{3,4}$'::text)", name: "ck_attendances_ticket"
    t.check_constraint "outcome IS NULL OR outcome::text = ANY (ARRAY['discharged'::text, 'referred'::text, 'return'::text, 'left'::text, 'scheduled_from_screening'::text, 'oriented'::text])", name: "ck_attendances_outcome"
    t.check_constraint "((outcome IS NULL OR outcome::text = ANY (ARRAY['discharged'::text, 'left'::text, 'scheduled_from_screening'::text, 'oriented'::text])) AND referral_unit_id IS NULL AND referral_note IS NULL AND NOT referral_regulated) OR (outcome = 'referred' AND (referral_unit_id IS NOT NULL OR (referral_note IS NOT NULL AND length(btrim(referral_note)) > 0) OR referral_regulated) AND NOT (referral_regulated AND referral_unit_id IS NOT NULL)) OR (outcome = 'return' AND referral_unit_id IS NULL AND NOT referral_regulated)", name: "ck_attendances_referral"
    t.check_constraint "status::text = ANY (ARRAY['waiting', 'in_care', 'closed']::text[])", name: "ck_attendances_status"
  end

  create_table "authorization_number_ranges", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.boolean "active", default: true, null: false
    t.datetime "created_at", null: false
    t.uuid "created_by_user_id", null: false
    t.string "fifth_digit", limit: 1, null: false
    t.integer "first_number", null: false
    t.string "kind", null: false
    t.integer "last_number", null: false
    t.integer "next_number", null: false
    t.datetime "updated_at", null: false
    t.integer "year", null: false

    t.check_constraint "first_number >= 1 AND first_number <= last_number AND last_number <= 9999999 AND next_number >= first_number AND next_number <= (last_number + 1)", name: "ck_authorization_number_ranges_numbers"
    t.check_constraint "kind::text = 'apac'::text AND (fifth_digit::text = ANY (ARRAY['2'::text, '7'::text, '6'::text, '9'::text])) OR kind::text = 'aih'::text AND (fifth_digit::text = ANY (ARRAY['1'::text, '5'::text, '8'::text]))", name: "ck_authorization_number_ranges_fifth_digit"
    t.check_constraint "year >= 2000 AND year <= 2099", name: "ck_authorization_number_ranges_year"
    t.exclusion_constraint "kind WITH =, fifth_digit WITH =, year WITH =, int4range(first_number, last_number, '[]'::text) WITH &&", using: :gist, name: "excl_authorization_number_ranges_overlap"
  end

  create_table "authors", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "email", null: false
    t.string "name"
    t.string "token", null: false
    t.datetime "updated_at", null: false
    t.index ["email"], name: "index_authors_on_email", unique: true
    t.index ["token"], name: "index_authors_on_token", unique: true
  end

  create_table "billing_exports", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "billing_period_id", null: false
    t.string "cnes", limit: 7, null: false
    t.string "competence", limit: 6, null: false
    t.integer "control_field", null: false
    t.datetime "created_at", null: false
    t.text "file", null: false
    t.datetime "generated_at", null: false
    t.uuid "generated_by_user_id", null: false
    t.integer "lines_bpa_c", null: false
    t.integer "lines_bpa_i", null: false
    t.string "sha256", limit: 64, null: false
    t.integer "sheets", null: false
    t.integer "version", null: false
    t.index ["billing_period_id", "version"], name: "idx_billing_exports_version", unique: true
    t.check_constraint "cnes::text ~ '^[0-9]{7}$'::text AND competence::text ~ '^[0-9]{4}(0[1-9]|1[0-2])$'::text AND sha256::text ~ '^[0-9a-f]{64}$'::text", name: "ck_billing_exports_format"
    t.check_constraint "version >= 1 AND lines_bpa_c >= 0 AND lines_bpa_i >= 0 AND (lines_bpa_c + lines_bpa_i) >= 1 AND sheets >= 1 AND sheets <= 999 AND control_field >= 1111 AND control_field <= 2221", name: "ck_billing_exports_numbers"
  end

  create_table "billing_periods", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "closed_at"
    t.uuid "closed_by_user_id"
    t.string "competence", limit: 6, null: false
    t.datetime "created_at", null: false
    t.uuid "exam_provider_id"
    t.uuid "health_unit_id"
    t.datetime "reopened_at"
    t.uuid "reopened_by_user_id"
    t.text "reopened_reason"
    t.string "status", default: "open", null: false
    t.datetime "updated_at", null: false
    t.integer "version", default: 0, null: false
    t.index ["competence"], name: "idx_billing_periods_competence"
    t.index ["exam_provider_id", "competence"], name: "idx_billing_periods_lab", unique: true, where: "(exam_provider_id IS NOT NULL)"
    t.index ["health_unit_id", "competence"], name: "idx_billing_periods_unit", unique: true, where: "(health_unit_id IS NOT NULL)"
    t.check_constraint "competence::text ~ '^[0-9]{4}(0[1-9]|1[0-2])$'::text", name: "ck_billing_periods_competence"
    t.check_constraint "num_nonnulls(health_unit_id, exam_provider_id) = 1", name: "ck_billing_periods_establishment"
    t.check_constraint "num_nulls(reopened_reason, reopened_at, reopened_by_user_id) = ANY (ARRAY[0, 3])", name: "ck_billing_periods_reopened"
    t.check_constraint "status::text <> 'closed'::text OR closed_at IS NOT NULL AND closed_by_user_id IS NOT NULL AND version >= 1", name: "ck_billing_periods_closed"
    t.check_constraint "status::text = ANY (ARRAY['open'::text, 'closed'::text]) AND version >= 0", name: "ck_billing_periods_status"
  end

  create_table "billing_settings", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "destination_body", limit: 40, null: false
    t.string "management", limit: 1, null: false
    t.string "origin_acronym", limit: 6
    t.string "origin_cnpj", limit: 14, null: false
    t.string "origin_name", limit: 30, null: false
    t.boolean "singleton", default: true, null: false
    t.datetime "updated_at", null: false
    t.uuid "updated_by_user_id", null: false
    t.index ["singleton"], name: "idx_billing_settings_singleton", unique: true
    t.check_constraint "origin_cnpj::text ~ '^[0-9]{14}$'::text AND (management::text = ANY (ARRAY['M'::text, 'E'::text]))", name: "ck_billing_settings_values"
    t.check_constraint "singleton", name: "ck_billing_settings_singleton"
  end

  create_table "bite_observations", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "animal_id"
    t.uuid "closed_by_user_id"
    t.datetime "created_at", null: false
    t.uuid "disease_notification_id", null: false
    t.date "ends_on", null: false
    t.date "exposure_on", null: false
    t.string "outcome"
    t.text "outcome_note"
    t.date "outcome_on"
    t.string "place", default: "home", null: false
    t.string "species", null: false
    t.string "state", default: "open", null: false
    t.datetime "updated_at", null: false
    t.integer "version", default: 1, null: false
    t.index ["animal_id"], name: "idx_bite_observations_animal", where: "(animal_id IS NOT NULL)"
    t.index ["disease_notification_id"], name: "idx_bite_observations_notification", unique: true
    t.index ["ends_on"], name: "idx_bite_observations_open", where: "((state)::text = 'open'::text)"
    t.check_constraint "(state::text = 'closed'::text) = (outcome IS NOT NULL) AND (outcome IS NOT NULL) = (outcome_on IS NOT NULL)", name: "ck_bite_observations_outcome"
    t.check_constraint "ends_on > exposure_on", name: "ck_bite_observations_period"
    t.check_constraint "outcome IS NULL OR (outcome::text = ANY (ARRAY['healthy'::text, 'died'::text, 'missing'::text, 'rabies_signs'::text, 'sent_to_exam'::text, 'euthanized'::text]))", name: "ck_bite_observations_outcome_list"
    t.check_constraint "outcome_on IS NULL OR outcome_on >= exposure_on", name: "ck_bite_observations_outcome_on"
    t.check_constraint "place::text = ANY (ARRAY['home'::text, 'shelter'::text])", name: "ck_bite_observations_place"
    t.check_constraint "species::text = ANY (ARRAY['dog'::text, 'cat'::text])", name: "ck_bite_observations_species"
    t.check_constraint "state::text = ANY (ARRAY['open'::text, 'closed'::text])", name: "ck_bite_observations_state"
    t.check_constraint "version >= 1", name: "ck_bite_observations_version"
  end

  create_table "bnafar_batches", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.integer "attempts", default: 0, null: false
    t.uuid "bnafar_submission_id", null: false
    t.datetime "created_at", null: false
    t.jsonb "evidence"
    t.datetime "finished_at"
    t.string "last_error", limit: 20
    t.datetime "last_attempted_at"
    t.datetime "next_attempt_at"
    t.string "operation", null: false
    t.bigint "protocol"
    t.datetime "sent_at"
    t.string "status", default: "queued", null: false
    t.datetime "updated_at", null: false
    t.index ["bnafar_submission_id"], name: "index_bnafar_batches_on_bnafar_submission_id"
    t.index ["status", "next_attempt_at"], name: "idx_bnafar_batches_due"
    t.check_constraint "attempts >= 0", name: "ck_bnafar_batches_attempts"
    t.check_constraint "evidence IS NULL OR jsonb_typeof(evidence) = 'array'::text", name: "ck_bnafar_batches_evidence"
    t.check_constraint "last_error IS NULL OR last_error::text ~ '^[A-Za-z0-9_-]{2,20}$'::text", name: "ck_bnafar_batches_last_error"
    t.check_constraint "operation::text = ANY (ARRAY['post'::text, 'put'::text, 'delete'::text])", name: "ck_bnafar_batches_operation"
    t.check_constraint "protocol IS NULL OR protocol > 0", name: "ck_bnafar_batches_protocol"
    t.check_constraint "status::text = ANY (ARRAY['queued'::text, 'sending'::text, 'processing'::text, 'finished'::text, 'failed'::text])", name: "ck_bnafar_batches_status"
  end

  create_table "bnafar_movement_links", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "bnafar_record_id", null: false
    t.datetime "created_at", null: false
    t.string "kind", null: false
    t.uuid "stock_movement_id", null: false
    t.index ["bnafar_record_id"], name: "index_bnafar_movement_links_on_bnafar_record_id"
    t.index ["stock_movement_id"], name: "idx_bnafar_movement_links_movement", unique: true
    t.check_constraint "kind::text = ANY (ARRAY['exit'::text, 'deletion'::text, 'late_reversal'::text])", name: "ck_bnafar_movement_links_kind"
  end

  create_table "bnafar_records", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "accepted_at"
    t.uuid "bnafar_batch_id"
    t.bigint "bnafar_code"
    t.uuid "bnafar_submission_id", null: false
    t.datetime "created_at", null: false
    t.datetime "deleted_at"
    t.uuid "deletion_batch_id"
    t.text "error_codes", default: [], null: false, array: true
    t.string "item_key", limit: 60, null: false
    t.uuid "origin_code", null: false
    t.text "payload"
    t.integer "rejected_items", default: 0, null: false
    t.uuid "replaces_record_id"
    t.datetime "sent_at"
    t.string "status", default: "pending", null: false
    t.uuid "stock_external_exit_id"
    t.uuid "stock_location_id", null: false
    t.string "subject", null: false
    t.datetime "updated_at", null: false
    t.index ["bnafar_batch_id"], name: "index_bnafar_records_on_bnafar_batch_id"
    t.index ["bnafar_submission_id"], name: "index_bnafar_records_on_bnafar_submission_id"
    t.index ["deletion_batch_id"], name: "idx_bnafar_records_deletion_batch", where: "(deletion_batch_id IS NOT NULL)"
    t.index ["origin_code"], name: "idx_bnafar_records_origin_code", unique: true
    t.index ["replaces_record_id"], name: "idx_bnafar_records_replaces", where: "(replaces_record_id IS NOT NULL)"
    t.index ["status", "accepted_at"], name: "idx_bnafar_records_status"
    t.index ["stock_external_exit_id"], name: "idx_bnafar_records_external_exit", where: "(stock_external_exit_id IS NOT NULL)"
    t.index ["stock_location_id", "created_at"], name: "idx_bnafar_records_location"
    t.check_constraint "(deleted_at IS NULL AND deletion_batch_id IS NULL) OR status::text = 'accepted'::text", name: "ck_bnafar_records_deletion"
    t.check_constraint "(status::text = 'accepted'::text) = (accepted_at IS NOT NULL)", name: "ck_bnafar_records_accepted"
    t.check_constraint "array_position(error_codes, NULL::text) IS NULL AND array_to_string(error_codes, ','::text) ~ '^([A-Za-z0-9_-]{2,20}(,[A-Za-z0-9_-]{2,20})*)?$'::text", name: "ck_bnafar_records_error_codes"
    t.check_constraint "bnafar_code IS NULL OR bnafar_code > 0 AND status::text = 'accepted'::text", name: "ck_bnafar_records_code"
    t.check_constraint "deleted_at IS NULL OR deletion_batch_id IS NOT NULL", name: "ck_bnafar_records_deleted_by_batch"
    t.check_constraint "rejected_items >= 0", name: "ck_bnafar_records_rejected_items"
    t.check_constraint "status::text = ANY (ARRAY['pending'::text, 'accepted'::text, 'rejected'::text])", name: "ck_bnafar_records_status"
    t.check_constraint "subject::text = ANY (ARRAY['position'::text, 'exit'::text])", name: "ck_bnafar_records_subject"
  end

  create_table "bnafar_settings", id: :smallint, default: nil, force: :cascade do |t|
    t.string "environment", default: "production", null: false
    t.date "started_on"
    t.datetime "updated_at", null: false
    t.uuid "updated_by_maintainer_id"
    t.check_constraint "environment::text = ANY (ARRAY['homologation'::text, 'production'::text])", name: "ck_bnafar_settings_environment"
    t.check_constraint "id = 1", name: "ck_bnafar_settings_singleton"
  end

  create_table "bnafar_submissions", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.integer "attempts", default: 0, null: false
    t.datetime "building_started_at"
    t.datetime "created_at", null: false
    t.string "environment", null: false
    t.datetime "finished_at"
    t.string "last_error", limit: 20
    t.datetime "next_attempt_at"
    t.date "reference_on", null: false
    t.datetime "sent_at"
    t.string "status", default: "building", null: false
    t.string "subject", null: false
    t.datetime "updated_at", null: false
    t.index ["reference_on", "subject", "environment"], name: "idx_bnafar_submissions_once", unique: true
    t.index ["status", "reference_on"], name: "idx_bnafar_submissions_status"
    t.check_constraint "attempts >= 0", name: "ck_bnafar_submissions_attempts"
    t.check_constraint "environment::text = ANY (ARRAY['homologation'::text, 'production'::text])", name: "ck_bnafar_submissions_environment"
    t.check_constraint "last_error IS NULL OR last_error::text ~ '^[A-Za-z0-9_-]{2,20}$'::text", name: "ck_bnafar_submissions_last_error"
    t.check_constraint "status::text <> 'finished'::text OR finished_at IS NOT NULL", name: "ck_bnafar_submissions_finished"
    t.check_constraint "status::text = ANY (ARRAY['building'::text, 'queued'::text, 'sending'::text, 'processing'::text, 'finished'::text, 'failed'::text, 'lost'::text])", name: "ck_bnafar_submissions_status"
    t.check_constraint "subject::text = ANY (ARRAY['position'::text, 'exit'::text])", name: "ck_bnafar_submissions_subject"
  end

  create_table "call_locations", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.boolean "active", default: true, null: false
    t.datetime "created_at", null: false
    t.uuid "health_unit_id", null: false
    t.string "name", limit: 40, null: false
    t.datetime "updated_at", null: false
    t.uuid "updated_by_user_id", null: false
    t.index "health_unit_id, lower((name)::text)", name: "idx_call_locations_name", unique: true
  end

  create_table "campaign_recipients", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "campaign_id", null: false
    t.uuid "citizen_id", null: false
    t.datetime "created_at", null: false
    t.datetime "notice_read_at"
    t.string "sms_error", limit: 200
    t.datetime "sms_sent_at"
    t.string "sms_status", null: false
    t.index ["campaign_id", "citizen_id"], name: "idx_campaign_recipients_pair", unique: true
    t.index ["campaign_id", "sms_status"], name: "idx_campaign_recipients_sms"
    t.index ["citizen_id", "created_at"], name: "idx_campaign_recipients_citizen_created"
    t.index ["citizen_id"], name: "index_campaign_recipients_on_citizen_id"
    t.check_constraint "sms_status::text = ANY (ARRAY['not_opted_in', 'duplicate_phone', 'pending', 'deferred', 'sent', 'failed', 'unavailable']::text[])", name: "ck_campaign_recipients_sms_status"
  end

  create_table "campaigns", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.jsonb "audience", null: false
    t.text "body", null: false
    t.datetime "cancelled_at"
    t.uuid "cancelled_by_user_id"
    t.datetime "created_at", null: false
    t.uuid "created_by_user_id", null: false
    t.datetime "dispatched_at"
    t.uuid "dispatched_by_user_id"
    t.string "failure_reason"
    t.integer "phones_count"
    t.integer "recipients_count"
    t.datetime "send_at"
    t.boolean "sms_enabled"
    t.string "status", default: "draft", null: false
    t.string "title", limit: 120, null: false
    t.datetime "updated_at", null: false
    t.index ["cancelled_by_user_id"], name: "index_campaigns_on_cancelled_by_user_id"
    t.index ["created_at"], name: "index_campaigns_on_created_at"
    t.index ["created_by_user_id"], name: "index_campaigns_on_created_by_user_id"
    t.index ["dispatched_by_user_id"], name: "index_campaigns_on_dispatched_by_user_id"
    t.index ["status", "send_at"], name: "idx_campaigns_status_send_at"
    t.check_constraint "status::text = ANY (ARRAY['draft', 'scheduled', 'sending', 'sent', 'cancelled', 'failed']::text[])", name: "ck_campaigns_status"
    t.check_constraint "length(title::text) >= 3 AND length(title::text) <= 120 AND title::text = btrim(title::text)", name: "ck_campaigns_title"
    t.check_constraint "length(body) >= 10 AND length(body) <= 2000", name: "ck_campaigns_body"
    t.check_constraint "status::text <> 'scheduled'::text OR send_at IS NOT NULL", name: "ck_campaigns_send_at"
    t.check_constraint "(status::text = 'failed'::text) = (failure_reason IS NOT NULL) AND (failure_reason IS NULL OR failure_reason::text = 'below_minimum'::text)", name: "ck_campaigns_failure"
    t.check_constraint "(cancelled_by_user_id IS NULL) = (cancelled_at IS NULL) AND (status::text = 'cancelled'::text) = (cancelled_at IS NOT NULL)", name: "ck_campaigns_cancelled"
  end

  create_table "care_line_enrollments", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.text "anchor_date"
    t.uuid "care_line_id", null: false
    t.datetime "created_at", null: false
    t.datetime "ended_at"
    t.uuid "ended_by_user_id"
    t.text "ended_note"
    t.string "ended_reason"
    t.datetime "enrolled_at", null: false
    t.uuid "enrolled_by_user_id", null: false
    t.uuid "patient_id", null: false
    t.string "source", null: false
    t.string "status", default: "active", null: false
    t.uuid "suggestion_id"
    t.uuid "team_id", null: false
    t.datetime "updated_at", null: false
    t.index ["patient_id", "care_line_id"], name: "idx_care_line_enrollments_one_active", unique: true, where: "((status)::text = 'active'::text)"
    t.index ["patient_id"], name: "idx_care_line_enrollments_patient"
    t.index ["suggestion_id"], name: "index_care_line_enrollments_on_suggestion_id", unique: true
    t.index ["team_id", "status", "enrolled_at"], name: "idx_care_line_enrollments_team"
    t.check_constraint "source::text = ANY (ARRAY['suggestion'::text, 'manual'::text]) AND ((source::text = 'suggestion') = (suggestion_id IS NOT NULL)) AND status::text = ANY (ARRAY['active'::text, 'ended'::text]) AND ((status::text = 'ended') = (ended_reason IS NOT NULL AND ended_at IS NOT NULL AND ended_by_user_id IS NOT NULL)) AND (status::text = 'ended' OR ended_note IS NULL) AND (ended_reason IS NULL OR ended_reason::text = ANY (ARRAY['discharge'::text, 'death'::text, 'moved'::text, 'pregnancy_ended'::text, 'other'::text]))", name: "ck_care_line_enrollments_values"
  end

  create_table "care_line_suggestions", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "care_line_id", null: false
    t.uuid "citizen_id"
    t.datetime "created_at", default: -> { "CURRENT_TIMESTAMP" }, null: false
    t.datetime "decided_at"
    t.uuid "decided_by_user_id"
    t.text "dismiss_reason"
    t.uuid "enrollment_id"
    t.string "evidence_ref", limit: 60
    t.uuid "patient_id"
    t.string "reason", null: false
    t.string "status", default: "pending", null: false
    t.uuid "team_id", null: false
    t.index ["care_line_id", "citizen_id"], name: "idx_care_line_suggestions_one_citizen", unique: true, where: "(((status)::text = 'pending'::text) AND (citizen_id IS NOT NULL) AND ((reason)::text <> 'resolved_problem'::text))"
    t.index ["care_line_id", "patient_id"], name: "idx_care_line_suggestions_one_patient", unique: true, where: "(((status)::text = 'pending'::text) AND (patient_id IS NOT NULL) AND ((reason)::text <> 'resolved_problem'::text))"
    t.index ["citizen_id"], name: "idx_care_line_suggestions_citizen"
    t.index ["enrollment_id"], name: "idx_care_line_suggestions_one_closure", unique: true, where: "(((status)::text = 'pending'::text) AND ((reason)::text = 'resolved_problem'::text))"
    t.index ["patient_id"], name: "idx_care_line_suggestions_patient"
    t.index ["team_id", "status", "created_at"], name: "idx_care_line_suggestions_team"
    t.check_constraint "num_nonnulls(patient_id, citizen_id) = 1 AND reason::text = ANY (ARRAY['problem'::text, 'age_sex'::text, 'declared'::text, 'resolved_problem'::text]) AND ((reason::text = 'resolved_problem') = (enrollment_id IS NOT NULL)) AND (reason::text <> 'resolved_problem' OR patient_id IS NOT NULL) AND status::text = ANY (ARRAY['pending'::text, 'accepted'::text, 'dismissed'::text]) AND ((status::text = 'pending') = (decided_at IS NULL AND decided_by_user_id IS NULL)) AND ((status::text = 'dismissed') = (dismiss_reason IS NOT NULL))", name: "ck_care_line_suggestions_values"
  end

  create_table "care_lines", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.boolean "active", default: true, null: false
    t.datetime "created_at", null: false
    t.string "declared_condition"
    t.jsonb "eligibility", null: false
    t.string "indicator", limit: 2
    t.string "name", limit: 120, null: false
    t.jsonb "practices", null: false
    t.string "source", null: false
    t.string "template_key"
    t.integer "template_version"
    t.datetime "updated_at", null: false
    t.uuid "updated_by_user_id", null: false
    t.index ["declared_condition"], name: "idx_care_lines_one_declared", unique: true, where: "(active AND (declared_condition IS NOT NULL))"
    t.index ["template_key"], name: "idx_care_lines_one_adoption", unique: true, where: "((source)::text = 'template'::text)"
    t.check_constraint "source::text = ANY (ARRAY['template'::text, 'custom'::text]) AND ((source::text = 'template') = (template_key IS NOT NULL AND template_version IS NOT NULL AND indicator IS NOT NULL)) AND (declared_condition IS NULL OR declared_condition::text = ANY (ARRAY['diabetes'::text, 'hypertension'::text, 'pregnancy'::text, 'mental_health'::text])) AND jsonb_typeof(practices) = 'array'::text AND jsonb_typeof(eligibility) = 'object'::text", name: "ck_care_lines_values"
  end

  create_table "care_offers", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "care_provider_id", null: false
    t.datetime "created_at", null: false
    t.date "month", null: false
    t.string "performer_cbo", limit: 6
    t.integer "quantity", null: false
    t.string "target_code", limit: 10, null: false
    t.string "target_type", null: false
    t.datetime "updated_at", null: false
    t.uuid "updated_by_user_id", null: false
    t.index ["care_provider_id", "target_type", "target_code", "month"], name: "idx_care_offers_unique", unique: true
    t.index ["target_type", "target_code", "month"], name: "idx_care_offers_target_month"
    t.check_constraint "month = date_trunc('month'::text, month::timestamp without time zone)::date", name: "ck_care_offers_month"
    t.check_constraint "performer_cbo IS NULL OR performer_cbo::text ~ '^[0-9]{6}$'::text", name: "ck_care_offers_performer_cbo"
    t.check_constraint "quantity >= 0 AND quantity <= 9999", name: "ck_care_offers_quantity"
    t.check_constraint "target_type::text = ANY (ARRAY['specialty'::text, 'procedure'::text])", name: "ck_care_offers_target_type"
  end

  create_table "care_outreach_contacts", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "channel", null: false
    t.uuid "enrollment_id", null: false
    t.text "note"
    t.string "outcome", null: false
    t.datetime "recorded_at", null: false
    t.uuid "recorded_by_user_id", null: false
    t.index ["enrollment_id", "recorded_at"], name: "idx_care_outreach_contacts_enrollment"
    t.check_constraint "channel::text = ANY (ARRAY['phone'::text, 'home_visit'::text, 'wpda_message'::text, 'in_person'::text]) AND outcome::text = ANY (ARRAY['reached'::text, 'no_answer'::text, 'scheduled'::text, 'refused'::text])", name: "ck_care_outreach_contacts_values"
  end

  create_table "care_providers", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.boolean "active", default: true, null: false
    t.string "cnes", limit: 7
    t.datetime "created_at", null: false
    t.string "default_performer_cbo", limit: 6
    t.uuid "health_unit_id"
    t.string "ibge_code", limit: 7
    t.string "kind", null: false
    t.string "name", limit: 120, null: false
    t.datetime "updated_at", null: false
    t.uuid "updated_by_user_id", null: false
    t.index ["cnes"], name: "idx_care_providers_cnes", unique: true, where: "(cnes IS NOT NULL)"
    t.index ["health_unit_id"], name: "idx_care_providers_unit", unique: true, where: "(health_unit_id IS NOT NULL)"
    t.check_constraint "(kind::text = 'own'::text) = (health_unit_id IS NOT NULL)", name: "ck_care_providers_unit"
    t.check_constraint "cnes IS NULL OR cnes::text ~ '^[0-9]{7}$'::text", name: "ck_care_providers_cnes"
    t.check_constraint "default_performer_cbo IS NULL OR default_performer_cbo::text ~ '^[0-9]{6}$'::text", name: "ck_care_providers_default_performer_cbo"
    t.check_constraint "ibge_code IS NULL OR ibge_code::text ~ '^[0-9]{7}$'::text", name: "ck_care_providers_ibge_code"
    t.check_constraint "kind::text = 'own'::text OR cnes IS NOT NULL", name: "ck_care_providers_cnes_required"
    t.check_constraint "kind::text = ANY (ARRAY['own'::text, 'contracted'::text, 'consortium'::text, 'ppi'::text])", name: "ck_care_providers_kind"
  end

  create_table "ceo_profiles", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "ceo_type", null: false
    t.datetime "created_at", null: false
    t.uuid "health_unit_id", null: false
    t.string "specialties", default: [], null: false, array: true
    t.datetime "updated_at", null: false
    t.uuid "updated_by_user_id", null: false
    t.index ["health_unit_id"], name: "index_ceo_profiles_on_health_unit_id", unique: true
    t.check_constraint "ceo_type::text = ANY (ARRAY['I'::text, 'II'::text, 'III'::text]::text[])", name: "ck_ceo_profiles_ceo_type"
    t.check_constraint "cardinality(specialties) >= 1 AND specialties <@ ARRAY['endodontics'::character varying, 'periodontics'::character varying, 'oral_surgery'::character varying, 'stomatology'::character varying, 'special_needs'::character varying, 'prosthesis'::character varying]", name: "ck_ceo_profiles_specialties"
  end

  create_table "city_block_neighbors", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "city_block_id", null: false
    t.datetime "created_at", null: false
    t.datetime "ended_at"
    t.uuid "neighbor_block_id", null: false
    t.index ["city_block_id", "neighbor_block_id"], name: "idx_city_block_neighbors_pair", unique: true, where: "(ended_at IS NULL)"
    t.index ["neighbor_block_id"], name: "idx_city_block_neighbors_neighbor"
    t.check_constraint "city_block_id < neighbor_block_id", name: "ck_city_block_neighbors_order"
  end

  create_table "city_blocks", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.boolean "active", default: true, null: false
    t.datetime "created_at", null: false
    t.uuid "created_by_user_id", null: false
    t.uuid "neighborhood_id", null: false
    t.string "number", limit: 10, null: false
    t.datetime "updated_at", null: false
    t.integer "version", default: 1, null: false
    t.index "neighborhood_id, lower((number)::text)", name: "idx_city_blocks_number", unique: true
    t.check_constraint "(number)::text ~ '^[0-9A-Za-z-]{1,10}$'::text", name: "ck_city_blocks_number"
    t.check_constraint "version >= 1", name: "ck_city_blocks_version"
  end

  create_table "city_medication_list", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "added_by_user_id", null: false
    t.uuid "catalog_item_id", null: false
    t.datetime "created_at", null: false
    t.uuid "unit_ids", default: [], null: false, array: true
    t.datetime "updated_at", null: false
    t.index ["added_by_user_id"], name: "index_city_medication_list_on_added_by_user_id"
    t.index ["catalog_item_id"], name: "index_city_medication_list_on_catalog_item_id", unique: true
  end

  create_table "city_profile", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.boolean "campaigns_sms_enabled", default: false, null: false
    t.string "cnpj", limit: 14
    t.datetime "created_at", null: false
    t.integer "default_fit_in_limit", default: 2, null: false
    t.string "ibge_code", limit: 7
    t.string "name", null: false
    t.jsonb "settings", default: {}, null: false
    t.boolean "singleton", default: true, null: false
    t.string "uf", limit: 2
    t.datetime "updated_at", null: false
    t.index ["singleton"], name: "index_city_profile_singleton", unique: true
    t.check_constraint "cnpj IS NULL OR cnpj::text ~ '^[0-9A-Z]{12}[0-9]{2}$'::text", name: "ck_city_profile_cnpj"
    t.check_constraint "default_fit_in_limit >= 0 AND default_fit_in_limit <= 20", name: "ck_city_profile_default_fit_in_limit"
    t.check_constraint "singleton", name: "ck_city_profile_singleton"
  end

  create_table "citizen_contact_preferences", primary_key: "citizen_id", id: :uuid, default: nil, force: :cascade do |t|
    t.boolean "appointment_reminders_muted", default: false, null: false
    t.datetime "created_at", null: false
    t.boolean "notices_muted", default: false, null: false
    t.boolean "sms_opt_in", default: false, null: false
    t.datetime "sms_opt_in_changed_at"
    t.datetime "updated_at", null: false
  end

  create_table "citizen_declared_conditions", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "citizen_id", null: false
    t.text "condition", null: false
    t.datetime "declared_at", null: false
    t.datetime "withdrawn_at"
    t.index ["citizen_id"], name: "index_citizen_declared_conditions_on_citizen_id"
  end

  create_table "citizen_erasure_requests", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "cpf", null: false
    t.datetime "created_at", null: false
    t.uuid "decided_by_user_id"
    t.timestamptz "decided_at"
    t.boolean "document_checked", null: false
    t.uuid "presented_citizen_id", null: false
    t.text "reject_reason"
    t.uuid "requested_by_user_id", null: false
    t.string "status", null: false
    t.datetime "updated_at", null: false
    t.index ["cpf"], name: "idx_citizen_erasure_requests_one_pending", unique: true, where: "((status)::text = 'pending'::text)"
    t.index ["cpf"], name: "index_citizen_erasure_requests_on_cpf"
    t.index ["decided_by_user_id"], name: "index_citizen_erasure_requests_on_decided_by_user_id"
    t.index ["presented_citizen_id"], name: "index_citizen_erasure_requests_on_presented_citizen_id"
    t.index ["requested_by_user_id"], name: "index_citizen_erasure_requests_on_requested_by_user_id"
    t.check_constraint "((status)::text = 'pending'::text) = (decided_at IS NULL)", name: "ck_citizen_erasure_requests_decision"
    t.check_constraint "(status)::text <> 'rejected'::text OR length(btrim(COALESCE(reject_reason, ''::text))) >= 10", name: "ck_citizen_erasure_requests_reason"
    t.check_constraint "status IN ('pending', 'confirmed', 'rejected', 'retained')", name: "ck_citizen_erasure_requests_status"
    t.check_constraint "document_checked", name: "ck_citizen_erasure_requests_document"
  end

  create_table "citizen_sessions", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.datetime "expires_at", null: false
    t.datetime "last_seen_at"
    t.string "phone", null: false
    t.datetime "revoked_at"
    t.string "token_digest", null: false
    t.datetime "updated_at", null: false
    t.index ["phone"], name: "index_citizen_sessions_on_phone"
    t.index ["token_digest"], name: "index_citizen_sessions_on_token_digest", unique: true
  end

  create_table "citizen_verification_codes", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "appointment_id"
    t.integer "attempts", default: 0, null: false
    t.uuid "citizen_id", null: false
    t.string "code_digest", null: false
    t.datetime "consumed_at"
    t.datetime "created_at", null: false
    t.datetime "expires_at", null: false
    t.string "purpose", default: "verification", null: false
    t.uuid "triage_id"
    t.datetime "updated_at", null: false
    t.index ["appointment_id"], name: "index_citizen_verification_codes_on_appointment_id"
    t.index ["citizen_id"], name: "index_citizen_verification_codes_on_citizen_id"
    t.index ["triage_id"], name: "index_citizen_verification_codes_on_triage_id"
    t.check_constraint "purpose::text = ANY (ARRAY['verification', 'check_in']::text[])", name: "ck_citizen_verification_codes_purpose"
    t.check_constraint "(purpose::text = 'verification'::text AND triage_id IS NULL AND appointment_id IS NULL) OR (purpose::text = 'check_in'::text AND (triage_id IS NULL) <> (appointment_id IS NULL))", name: "ck_citizen_verification_codes_purpose_target"
  end

  create_table "citizen_verifications", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "citizen_id", null: false
    t.datetime "created_at", null: false
    t.text "revoke_reason"
    t.datetime "revoked_at"
    t.uuid "revoked_by_user_id"
    t.datetime "verified_at", null: false
    t.uuid "verified_by_user_id", null: false
    t.index ["citizen_id"], name: "idx_citizen_verifications_one_active", unique: true, where: "(revoked_at IS NULL)"
    t.index ["citizen_id"], name: "index_citizen_verifications_on_citizen_id"
    t.index ["revoked_by_user_id"], name: "index_citizen_verifications_on_revoked_by_user_id"
    t.index ["verified_by_user_id"], name: "index_citizen_verifications_on_verified_by_user_id"
    t.check_constraint "revoked_at IS NULL AND revoked_by_user_id IS NULL AND revoke_reason IS NULL OR revoked_at IS NOT NULL AND revoked_by_user_id IS NOT NULL AND revoke_reason IS NOT NULL AND length(btrim(revoke_reason)) >= 10", name: "ck_citizen_verifications_revocation"
  end

  create_table "citizens", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.text "birth_date"
    t.timestamptz "cadsus_checked_at"
    t.timestamptz "cadsus_pending_at"
    t.string "cadsus_pending_cns"
    t.uuid "cadsus_pending_session_id"
    t.string "cns"
    t.string "cpf", null: false
    t.datetime "created_at", null: false
    t.timestamptz "erased_at"
    t.text "full_name"
    t.text "gender_identity"
    t.text "mother_name"
    t.uuid "neighborhood_id"
    t.uuid "patient_id"
    t.string "phone", null: false
    t.string "profile_source"
    t.text "sex"
    t.text "social_name"
    t.datetime "updated_at", null: false
    t.string "verification_level", default: "declared", null: false
    t.index ["cpf", "phone"], name: "index_citizens_on_cpf_and_phone", unique: true
    t.index ["neighborhood_id"], name: "index_citizens_on_neighborhood_id"
    t.index ["patient_id"], name: "index_citizens_on_patient_id"
    t.index ["phone"], name: "index_citizens_on_phone"
    t.check_constraint "(verification_level)::text = ANY (ARRAY['declared'::text, 'verified'::text])", name: "ck_citizens_verification_level"
    t.check_constraint "profile_source IS NULL OR profile_source::text = ANY (ARRAY['declared', 'verified']::text[])", name: "ck_citizens_profile_source"
    t.check_constraint "(profile_source IS NULL AND birth_date IS NULL AND sex IS NULL) OR (profile_source IS NOT NULL AND birth_date IS NOT NULL AND sex IS NOT NULL)", name: "ck_citizens_profile_complete"
  end

  create_table "clinical_documents", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "attendance_id"
    t.uuid "author_user_id", null: false
    t.text "cancel_reason"
    t.datetime "cancelled_at"
    t.uuid "cancelled_by_user_id"
    t.string "cbo_code"
    t.uuid "citizen_id"
    t.uuid "consultation_id"
    t.text "content", null: false
    t.datetime "created_at", null: false
    t.string "issue_mode", null: false
    t.datetime "issued_at", null: false
    t.string "kind", null: false
    t.string "paper_reason"
    t.uuid "patient_id"
    t.uuid "psychosocial_action_id"
    t.uuid "replaces_document_id"
    t.string "short_code", limit: 10, null: false
    t.string "status", default: "issued", null: false
    t.bigint "txid", default: -> { "txid_current()" }, null: false
    t.string "verification_token", null: false
    t.index ["attendance_id"], name: "index_clinical_documents_on_attendance_id"
    t.index ["author_user_id"], name: "index_clinical_documents_on_author_user_id"
    t.index ["cancelled_by_user_id"], name: "index_clinical_documents_on_cancelled_by_user_id"
    t.index ["citizen_id", "issued_at"], name: "idx_clinical_documents_citizen_issued"
    t.index ["citizen_id"], name: "index_clinical_documents_on_citizen_id"
    t.index ["consultation_id"], name: "index_clinical_documents_on_consultation_id"
    t.index ["patient_id"], name: "index_clinical_documents_on_patient_id"
    t.index ["psychosocial_action_id"], name: "index_clinical_documents_on_psychosocial_action_id"
    t.index ["replaces_document_id"], name: "index_clinical_documents_on_replaces_document_id", unique: true, where: "(replaces_document_id IS NOT NULL)"
    t.index ["short_code"], name: "index_clinical_documents_on_short_code", unique: true
    t.index ["verification_token"], name: "index_clinical_documents_on_verification_token", unique: true
    t.check_constraint "(status::text = 'cancelled'::text) = (cancelled_at IS NOT NULL) AND (status::text = 'cancelled'::text) = (cancel_reason IS NOT NULL) AND (status::text = 'cancelled'::text) = (cancelled_by_user_id IS NOT NULL)", name: "ck_clinical_documents_cancellation"
    t.check_constraint "cbo_code IS NULL OR cbo_code::text ~ '^[0-9]{6}$'::text", name: "ck_clinical_documents_cbo"
    t.check_constraint "(consultation_id IS NULL AND psychosocial_action_id IS NULL) OR cbo_code IS NOT NULL", name: "ck_clinical_documents_cbo_required"
    t.check_constraint "(psychosocial_action_id IS NULL OR citizen_id IS NULL) AND (psychosocial_action_id IS NOT NULL OR citizen_id IS NOT NULL OR patient_id IS NOT NULL)", name: "ck_clinical_documents_citizen"
    t.check_constraint "consultation_id IS NOT NULL OR psychosocial_action_id IS NOT NULL OR issue_mode::text = 'paper'::text", name: "ck_clinical_documents_paper_outside_consultation"
    t.check_constraint "consultation_id IS NOT NULL OR psychosocial_action_id IS NOT NULL OR kind::text = 'attendance_declaration'::text", name: "ck_clinical_documents_consultation"
    t.check_constraint "issue_mode::text = ANY (ARRAY['digital'::text, 'paper'::text])", name: "ck_clinical_documents_issue_mode"
    t.check_constraint "kind::text = ANY (ARRAY['sick_note'::text, 'attendance_declaration'::text, 'prescription'::text, 'exam_requisition'::text, 'controlled_notification_record'::text])", name: "ck_clinical_documents_kind"
    t.check_constraint "kind::text <> 'controlled_notification_record'::text OR issue_mode::text = 'paper'::text", name: "ck_clinical_documents_notification_paper"
    t.check_constraint "paper_reason IS NULL OR paper_reason::text = ANY (ARRAY['no_certificate'::text, 'signature_unavailable'::text, 'no_sncr_number'::text, 'nurse_antimicrobial'::text, 'feature_disabled'::text, 'free_text_items'::text])", name: "ck_clinical_documents_paper_reason"
    t.check_constraint "paper_reason IS NULL OR issue_mode::text = 'paper'::text", name: "ck_clinical_documents_paper_reason_mode"
    t.check_constraint "num_nonnulls(attendance_id, psychosocial_action_id) = 1 AND (psychosocial_action_id IS NULL OR consultation_id IS NULL)", name: "ck_clinical_documents_parent"
    t.check_constraint "patient_id IS NOT NULL OR kind::text = 'attendance_declaration'::text", name: "ck_clinical_documents_patient"
    t.check_constraint "short_code::text ~ '^[2-9ABCDEFGHJKMNPQRSTUVWXYZ]{10}$'::text", name: "ck_clinical_documents_short_code"
    t.check_constraint "status::text = ANY (ARRAY['issued'::text, 'cancelled'::text])", name: "ck_clinical_documents_status"
    t.check_constraint "verification_token::text ~ '^[A-Za-z0-9_-]{22}$'::text", name: "ck_clinical_documents_token"
  end

  create_table "clinical_record_administrative_reads", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "consultation_id", null: false
    t.datetime "created_at", default: -> { "now()" }, null: false
    t.uuid "patient_id", null: false
    t.uuid "user_id", null: false
    t.index ["consultation_id"], name: "index_clinical_record_administrative_reads_on_consultation_id"
    t.index ["created_at", "id"], name: "idx_clinical_record_administrative_reads_report"
    t.index ["user_id"], name: "index_clinical_record_administrative_reads_on_user_id"
  end

  create_table "clinical_record_openings", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "citizen_id"
    t.datetime "created_at", null: false
    t.datetime "expires_at", null: false
    t.uuid "patient_id"
    t.string "reason_code", null: false
    t.text "reason_note"
    t.uuid "user_id", null: false
    t.index ["created_at"], name: "index_clinical_record_openings_on_created_at"
    t.index ["patient_id"], name: "index_clinical_record_openings_on_patient_id"
    t.index ["user_id", "citizen_id", "expires_at"], name: "idx_clinical_record_openings_valid_citizen"
    t.index ["user_id", "patient_id", "expires_at"], name: "idx_clinical_record_openings_valid"
    t.check_constraint "expires_at > created_at", name: "ck_clinical_record_openings_expiry"
    t.check_constraint "(reason_code::text = 'other'::text) = (reason_note IS NOT NULL)", name: "ck_clinical_record_openings_note"
    t.check_constraint "(patient_id IS NULL) <> (citizen_id IS NULL)", name: "ck_clinical_record_openings_person"
    t.check_constraint "reason_code::text = ANY (ARRAY['case_review'::text, 'active_search'::text, 'continuity_of_care'::text, 'other'::text])", name: "ck_clinical_record_openings_reason"
  end

  create_table "cold_chain_equipments", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.boolean "active", default: true, null: false
    t.datetime "created_at", null: false
    t.string "kind", null: false
    t.decimal "max_c", precision: 4, scale: 1, null: false
    t.decimal "min_c", precision: 4, scale: 1, null: false
    t.string "name", limit: 120, null: false
    t.uuid "stock_location_id", null: false
    t.datetime "updated_at", null: false
    t.index ["stock_location_id"], name: "idx_cold_chain_equipments_location"
    t.check_constraint "kind::text = ANY (ARRAY['refrigerator'::text, 'chamber'::text, 'freezer'::text])", name: "ck_cold_chain_equipments_kind"
    t.check_constraint "min_c < max_c", name: "ck_cold_chain_equipments_range"
  end

  create_table "cold_chain_excursions", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "cold_chain_reading_id", null: false
    t.datetime "created_at", null: false
    t.datetime "decided_at"
    t.uuid "decided_by_user_id"
    t.uuid "stock_location_id", null: false
    t.index ["cold_chain_reading_id"], name: "idx_cold_chain_excursions_reading", unique: true
    t.index ["stock_location_id"], name: "idx_cold_chain_excursions_open", where: "(decided_at IS NULL)"
    t.check_constraint "(decided_at IS NULL) = (decided_by_user_id IS NULL)", name: "ck_cold_chain_excursions_decided"
  end

  create_table "cold_chain_readings", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "cold_chain_equipment_id", null: false
    t.datetime "created_at", null: false
    t.decimal "current_c", precision: 4, scale: 1, null: false
    t.decimal "max_c", precision: 4, scale: 1, null: false
    t.decimal "min_c", precision: 4, scale: 1, null: false
    t.datetime "read_at", null: false
    t.uuid "recorded_by_user_id", null: false
    t.index ["cold_chain_equipment_id", "read_at"], name: "idx_cold_chain_readings_equipment"
    t.check_constraint "min_c <= max_c", name: "ck_cold_chain_readings_range"
  end

  create_table "collars", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "animal_id", null: false
    t.uuid "client_uuid"
    t.datetime "created_at", null: false
    t.date "due_on", null: false
    t.date "placed_on", null: false
    t.string "removal_reason"
    t.date "removed_on"
    t.uuid "vector_product_id", null: false
    t.index ["animal_id", "placed_on"], name: "idx_collars_animal"
    t.index ["animal_id"], name: "idx_collars_active", unique: true, where: "(removed_on IS NULL)"
    t.index ["client_uuid"], name: "idx_collars_client_uuid", unique: true, where: "(client_uuid IS NOT NULL)"
    t.index ["due_on"], name: "idx_collars_due", where: "(removed_on IS NULL)"
    t.check_constraint "(removed_on IS NULL) = (removal_reason IS NULL)", name: "ck_collars_removal"
    t.check_constraint "due_on > placed_on", name: "ck_collars_due"
    t.check_constraint "removal_reason IS NULL OR removal_reason::text = ANY (ARRAY['replaced'::text, 'lost'::text, 'death'::text, 'other'::text])", name: "ck_collars_removal_reason"
  end

  create_table "collective_activities", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.integer "activity_type", null: false
    t.integer "altered_count", default: 0, null: false
    t.string "cbo", limit: 6, null: false
    t.uuid "client_uuid", null: false
    t.datetime "created_at", null: false
    t.uuid "field_device_id"
    t.text "health_practices"
    t.text "health_topics"
    t.uuid "health_unit_id", null: false
    t.date "held_on", null: false
    t.text "meeting_topics"
    t.datetime "mistaken_at"
    t.uuid "mistaken_by_user_id"
    t.text "mistaken_reason"
    t.string "origin", null: false
    t.integer "participants_count", null: false
    t.uuid "place_health_unit_id"
    t.string "place_text", limit: 250
    t.text "procedure_code"
    t.uuid "professional_id", null: false
    t.uuid "recorded_by_user_id", null: false
    t.integer "shift", null: false
    t.text "target_audience"
    t.uuid "team_id", null: false
    t.index ["client_uuid"], name: "idx_collective_activities_client_uuid", unique: true
    t.index ["team_id", "held_on"], name: "idx_collective_activities_team_held_on"
    t.check_constraint "(mistaken_at IS NULL) = (mistaken_by_user_id IS NULL) AND (mistaken_at IS NULL) = (mistaken_reason IS NULL)", name: "ck_collective_activities_mistaken"
    t.check_constraint "(origin)::text = ANY (ARRAY['dashboard'::character varying::text, 'field_app'::character varying::text]) AND ((origin)::text = 'field_app'::text) = (field_device_id IS NOT NULL)", name: "ck_collective_activities_origin"
    t.check_constraint "activity_type BETWEEN 1 AND 7 AND (shift = ANY (ARRAY[1, 2, 3]))", name: "ck_collective_activities_values"
    t.check_constraint "altered_count >= 0 AND altered_count <= participants_count", name: "ck_collective_activities_altered_count"
    t.check_constraint "num_nonnulls(place_health_unit_id, place_text) = 1", name: "ck_collective_activities_place"
    t.check_constraint "participants_count >= 1 AND participants_count <= 999", name: "ck_collective_activities_participants_count"
  end

  create_table "collective_activity_participants", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.text "altered_evaluation"
    t.uuid "collective_activity_id", null: false
    t.datetime "created_at", null: false
    t.text "measurements"
    t.uuid "patient_id", null: false
    t.text "smoking"
    t.index ["collective_activity_id", "patient_id"], name: "idx_collective_activity_participants_unique", unique: true
    t.index ["patient_id"], name: "idx_collective_activity_participants_patient"
  end

  create_table "collective_activity_professionals", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "cbo", limit: 6, null: false
    t.uuid "collective_activity_id", null: false
    t.datetime "created_at", null: false
    t.uuid "professional_id", null: false
    t.index ["collective_activity_id", "professional_id"], name: "idx_collective_activity_professionals_unique", unique: true
  end

  create_table "consent_terms", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.text "body", null: false
    t.datetime "created_at", null: false
    t.datetime "published_at", null: false
    t.datetime "updated_at", null: false
    t.string "version", null: false
    t.index ["version"], name: "index_consent_terms_on_version", unique: true
  end

  create_table "consents", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "channel", null: false
    t.uuid "conversation_id", null: false
    t.datetime "created_at", null: false
    t.text "evidence"
    t.datetime "given_at", null: false
    t.string "policy_text_sha", null: false
    t.datetime "revoked_at"
    t.datetime "updated_at", null: false
    t.integer "version", null: false
    t.index ["conversation_id", "revoked_at"], name: "idx_consents_one_active_per_conversation", unique: true, where: "(revoked_at IS NULL)"
    t.index ["conversation_id"], name: "index_consents_on_conversation_id"
    t.index ["given_at"], name: "index_consents_on_given_at"
  end

  create_table "consultation_addenda", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "author_user_id", null: false
    t.uuid "consultation_id", null: false
    t.datetime "created_at", null: false
    t.jsonb "item_changes", default: {}, null: false
    t.uuid "opening_id"
    t.text "reason", null: false
    t.text "text", null: false
    t.index ["author_user_id"], name: "index_consultation_addenda_on_author_user_id"
    t.index ["consultation_id"], name: "index_consultation_addenda_on_consultation_id"
    t.index ["opening_id"], name: "index_consultation_addenda_on_opening_id"
    t.check_constraint "jsonb_typeof(item_changes) = 'object'::text", name: "ck_consultation_addenda_item_changes"
    t.check_constraint "length(btrim(reason)) >= 10 AND length(btrim(reason)) <= 500", name: "ck_consultation_addenda_reason"
  end

  create_table "consultation_conducts", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "action", default: "add", null: false
    t.uuid "addendum_id"
    t.integer "code", null: false
    t.uuid "consultation_id", null: false
    t.datetime "created_at", null: false
    t.index ["addendum_id"], name: "index_consultation_conducts_on_addendum_id"
    t.index ["consultation_id"], name: "index_consultation_conducts_on_consultation_id"
    t.check_constraint "action::text = ANY (ARRAY['add'::text, 'remove'::text])", name: "ck_consultation_conducts_action"
    t.check_constraint "code = ANY (ARRAY[1, 2, 4, 5, 6, 7, 8, 9, 10, 11, 12, 14])", name: "ck_consultation_conducts_code"
    t.check_constraint "action::text = 'add'::text OR addendum_id IS NOT NULL", name: "ck_consultation_conducts_removal"
  end

  create_table "consultation_draft_actions", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "action", null: false
    t.uuid "attendance_id", null: false
    t.uuid "by_user_id", null: false
    t.uuid "consultation_id", null: false
    t.datetime "created_at", null: false
    t.uuid "new_author_user_id"
    t.uuid "previous_author_user_id", null: false
    t.text "reason", null: false
    t.index ["consultation_id"], name: "index_consultation_draft_actions_on_consultation_id"
    t.index ["created_at"], name: "index_consultation_draft_actions_on_created_at"
    t.check_constraint "action::text = ANY (ARRAY['discarded'::text, 'reassigned'::text])", name: "ck_consultation_draft_actions_action"
    t.check_constraint "(action::text = 'reassigned'::text) = (new_author_user_id IS NOT NULL)", name: "ck_consultation_draft_actions_new_author"
  end

  create_table "consultation_exam_requests", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "addendum_id"
    t.string "cid10_justification", limit: 4
    t.uuid "consultation_id", null: false
    t.datetime "created_at", null: false
    t.string "priority", default: "routine", null: false
    t.string "sigtap_code", limit: 10, null: false
    t.string "sigtap_competence", limit: 6, null: false
    t.string "status", default: "requested", null: false
    t.index ["addendum_id"], name: "index_consultation_exam_requests_on_addendum_id"
    t.index ["consultation_id"], name: "index_consultation_exam_requests_on_consultation_id"
    t.check_constraint "status::text = 'requested'::text OR addendum_id IS NOT NULL", name: "ck_consultation_exam_requests_cancel"
    t.check_constraint "cid10_justification IS NULL OR cid10_justification::text ~ '^[A-Z][0-9]{2}[0-9X]?$'::text", name: "ck_consultation_exam_requests_cid10"
    t.check_constraint "priority::text = ANY (ARRAY['routine'::text, 'urgent'::text])", name: "ck_consultation_exam_requests_priority"
    t.check_constraint "sigtap_competence::text ~ '^[0-9]{4}(0[1-9]|1[0-2])$'::text", name: "ck_consultation_exam_requests_competence"
    t.check_constraint "sigtap_code::text ~ '^02[0-9]{8}$'::text", name: "ck_consultation_exam_requests_sigtap"
    t.check_constraint "status::text = ANY (ARRAY['requested'::text, 'cancelled'::text])", name: "ck_consultation_exam_requests_status"
  end

  create_table "consultation_problems", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "action", null: false
    t.uuid "addendum_id"
    t.string "code", limit: 4, null: false
    t.uuid "consultation_id", null: false
    t.datetime "created_at", null: false
    t.date "onset_on"
    t.string "onset_precision"
    t.uuid "patient_problem_id", null: false
    t.date "resolved_on"
    t.string "status_after", null: false
    t.string "terminology", null: false
    t.uuid "terminology_release_id", null: false
    t.index ["addendum_id"], name: "index_consultation_problems_on_addendum_id"
    t.index ["consultation_id"], name: "index_consultation_problems_on_consultation_id"
    t.index ["patient_problem_id"], name: "index_consultation_problems_on_patient_problem_id"
    t.check_constraint "action::text = ANY (ARRAY['evaluate'::text, 'add'::text, 'resolve'::text, 'correct_onset'::text])", name: "ck_consultation_problems_action"
    t.check_constraint "status_after::text = ANY (ARRAY['active'::text, 'resolved'::text])", name: "ck_consultation_problems_status"
    t.check_constraint "terminology::text = ANY (ARRAY['ciap2'::text, 'cid10'::text])", name: "ck_consultation_problems_terminology"
  end

  create_table "consultations", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.text "assessment"
    t.uuid "attendance_id", null: false
    t.uuid "author_user_id", null: false
    t.boolean "baseline", default: false, null: false
    t.integer "capillary_glucose"
    t.integer "care_type"
    t.string "cbo_code", null: false
    t.datetime "created_at", null: false
    t.integer "dental_consultation_type", limit: 2
    t.integer "dental_outcomes", limit: 2, default: [], null: false, array: true
    t.integer "diastolic"
    t.datetime "discarded_at"
    t.jsonb "draft_items", default: {}, null: false
    t.datetime "finalized_at"
    t.string "glucose_moment"
    t.integer "heart_rate"
    t.integer "height_cm"
    t.string "kind", default: "general", null: false
    t.text "objective"
    t.integer "oral_health_surveillance", limit: 2, default: [], null: false, array: true
    t.integer "pain_score"
    t.uuid "patient_id", null: false
    t.text "plan"
    t.boolean "pregnant"
    t.uuid "professional_link_id", null: false
    t.integer "respiratory_rate"
    t.boolean "special_needs", default: false, null: false
    t.integer "spo2"
    t.datetime "started_at", null: false
    t.string "status", default: "draft", null: false
    t.text "subjective"
    t.integer "supplies", limit: 2, default: [], null: false, array: true
    t.integer "systolic"
    t.decimal "temperature_c", precision: 3, scale: 1
    t.datetime "updated_at", null: false
    t.decimal "weight_kg", precision: 5, scale: 2
    t.index ["attendance_id"], name: "index_consultations_on_attendance_id", unique: true
    t.index ["author_user_id"], name: "index_consultations_on_author_user_id"
    t.index ["kind", "status", "finalized_at"], name: "idx_consultations_kind_status_finalized"
    t.index ["patient_id", "finalized_at"], name: "idx_consultations_patient_finalized", where: "((status)::text = 'finalized'::text)"
    t.index ["patient_id"], name: "index_consultations_on_patient_id"
    t.index ["professional_link_id"], name: "index_consultations_on_professional_link_id"
    t.check_constraint "NOT baseline OR kind::text = 'dental'::text", name: "ck_consultations_baseline"
    t.check_constraint "(systolic IS NULL AND diastolic IS NULL) OR (systolic IS NOT NULL AND diastolic IS NOT NULL AND diastolic < systolic)", name: "ck_consultations_bp"
    t.check_constraint "care_type IS NULL OR (kind::text = 'general'::text AND care_type = ANY (ARRAY[1, 2, 5, 6])) OR (kind::text = 'dental'::text AND care_type = ANY (ARRAY[2, 4, 5, 6]))", name: "ck_consultations_care_type"
    t.check_constraint "cbo_code::text ~ '^[0-9A-Z]{6}$'::text", name: "ck_consultations_cbo_code"
    t.check_constraint "dental_consultation_type IS NULL OR dental_consultation_type = ANY (ARRAY[1, 2, 4])", name: "ck_consultations_dental_consultation_type"
    t.check_constraint "kind::text = 'dental'::text OR (dental_consultation_type IS NULL AND oral_health_surveillance = '{}'::smallint[] AND supplies = '{}'::smallint[] AND dental_outcomes = '{}'::smallint[] AND pregnant IS NULL AND NOT special_needs)", name: "ck_consultations_dental_fields"
    t.check_constraint "dental_outcomes <@ ARRAY[1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 14, 15, 16, 17, 18]::smallint[]", name: "ck_consultations_dental_outcomes"
    t.check_constraint "diastolic IS NULL OR diastolic BETWEEN 20 AND 200", name: "ck_consultations_diastolic"
    t.check_constraint "(status::text = 'discarded'::text) = (discarded_at IS NOT NULL)", name: "ck_consultations_discard"
    t.check_constraint "status::text <> 'discarded'::text OR (subjective IS NULL AND objective IS NULL AND assessment IS NULL AND plan IS NULL AND systolic IS NULL AND diastolic IS NULL AND heart_rate IS NULL AND respiratory_rate IS NULL AND temperature_c IS NULL AND spo2 IS NULL AND capillary_glucose IS NULL AND glucose_moment IS NULL AND weight_kg IS NULL AND height_cm IS NULL AND pain_score IS NULL AND dental_consultation_type IS NULL AND oral_health_surveillance = '{}'::smallint[] AND supplies = '{}'::smallint[] AND dental_outcomes = '{}'::smallint[] AND pregnant IS NULL AND NOT special_needs)", name: "ck_consultations_discarded_empty"
    t.check_constraint "jsonb_typeof(draft_items) = 'object'::text AND (status::text = 'draft'::text OR draft_items = '{}'::jsonb)", name: "ck_consultations_draft_items"
    t.check_constraint "(status::text = 'finalized'::text) = (finalized_at IS NOT NULL)", name: "ck_consultations_finalization"
    t.check_constraint "status::text <> 'finalized'::text OR care_type IS NOT NULL OR baseline OR kind::text = 'urgency'::text", name: "ck_consultations_finalized_care_type"
    t.check_constraint "(capillary_glucose IS NULL AND glucose_moment IS NULL) OR (capillary_glucose BETWEEN 10 AND 800 AND glucose_moment::text = ANY (ARRAY['fasting'::text, 'postprandial'::text, 'random'::text]))", name: "ck_consultations_glucose"
    t.check_constraint "heart_rate IS NULL OR heart_rate BETWEEN 20 AND 250", name: "ck_consultations_heart_rate"
    t.check_constraint "height_cm IS NULL OR height_cm BETWEEN 30 AND 250", name: "ck_consultations_height"
    t.check_constraint "kind::text = ANY (ARRAY['general'::text, 'dental'::text, 'urgency'::text])", name: "ck_consultations_kind"
    t.check_constraint "oral_health_surveillance <@ ARRAY[1, 2, 3, 4, 5, 6, 99]::smallint[] AND cardinality(oral_health_surveillance) <= 7", name: "ck_consultations_oral_health_surveillance"
    t.check_constraint "pain_score IS NULL OR pain_score BETWEEN 0 AND 10", name: "ck_consultations_pain_score"
    t.check_constraint "respiratory_rate IS NULL OR respiratory_rate BETWEEN 4 AND 80", name: "ck_consultations_respiratory_rate"
    t.check_constraint "spo2 IS NULL OR spo2 BETWEEN 50 AND 100", name: "ck_consultations_spo2"
    t.check_constraint "status::text = ANY (ARRAY['draft'::text, 'finalized'::text, 'discarded'::text])", name: "ck_consultations_status"
    t.check_constraint "supplies <@ ARRAY[1, 2, 3]::smallint[]", name: "ck_consultations_supplies"
    t.check_constraint "systolic IS NULL OR systolic BETWEEN 50 AND 300", name: "ck_consultations_systolic"
    t.check_constraint "temperature_c IS NULL OR temperature_c BETWEEN 30 AND 45", name: "ck_consultations_temperature"
    t.check_constraint "weight_kg IS NULL OR weight_kg BETWEEN 0.5 AND 400", name: "ck_consultations_weight"
  end

  create_table "conversations", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "channel", default: "whatsapp", null: false
    t.uuid "citizen_id"
    t.datetime "created_at", null: false
    t.string "last_answer_key"
    t.string "phone", null: false
    t.string "state", default: "greeting", null: false
    t.datetime "updated_at", null: false
    t.index ["citizen_id"], name: "idx_conversations_active_citizen", unique: true, where: "(((channel)::text = 'web'::text) AND ((state)::text = ANY (ARRAY['greeting'::text, 'awaiting_consent'::text, 'consented'::text])))"
    t.index ["citizen_id"], name: "index_conversations_on_citizen_id"
    t.index ["phone"], name: "idx_conversations_active_phone", unique: true, where: "(((channel)::text = 'whatsapp'::text) AND ((state)::text = ANY (ARRAY['greeting'::text, 'awaiting_consent'::text, 'consented'::text])))"
    t.index ["state"], name: "index_conversations_on_state"
    t.check_constraint "(channel)::text = ANY (ARRAY['whatsapp'::text, 'web'::text])", name: "ck_conversations_channel"
  end

  create_table "dashboard_metrics", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "dimension", null: false
    t.string "key", null: false
    t.string "period", null: false
    t.datetime "updated_at", null: false
    t.integer "value", default: 0, null: false
    t.index ["dimension", "period", "key"], name: "idx_dashboard_metrics_dim_period_key", unique: true
    t.index ["dimension", "period"], name: "index_dashboard_metrics_on_dimension_and_period"
  end

  create_table "dental_auxiliary_procedures", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.uuid "created_by_user_id"
    t.string "procedure_code", limit: 10, null: false
    t.index ["procedure_code"], name: "index_dental_auxiliary_procedures_on_procedure_code", unique: true
    t.check_constraint "procedure_code::text ~ '^[0-9]{10}$'::text", name: "ck_dental_auxiliary_procedures_procedure_code"
  end

  create_table "dental_chart_events", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "addendum_id"
    t.uuid "author_user_id", null: false
    t.string "cbo_code", limit: 6, null: false
    t.uuid "consultation_id", null: false
    t.datetime "created_at", null: false
    t.uuid "dental_procedure_id"
    t.string "face", limit: 1
    t.string "part", limit: 5, default: "crown", null: false
    t.uuid "patient_id", null: false
    t.string "procedure_code", limit: 10
    t.datetime "recorded_at", null: false
    t.column "seq", "bigint GENERATED ALWAYS AS IDENTITY", null: false
    t.string "situation", limit: 40
    t.integer "tooth", limit: 2, null: false
    t.index ["consultation_id"], name: "idx_dental_chart_events_consultation"
    t.index ["patient_id", "tooth", "recorded_at", "seq"], name: "idx_dental_chart_events_patient_tooth"
    t.check_constraint "cbo_code::text ~ '^[0-9A-Z]{6}$'::text", name: "ck_dental_chart_events_cbo_code"
    t.check_constraint "face IS NULL OR (face::text = ANY (ARRAY['M'::text, 'D'::text, 'O'::text, 'V'::text, 'L'::text]::text[]) AND part::text = 'crown'::text)", name: "ck_dental_chart_events_face"
    t.check_constraint "num_nonnulls(situation, procedure_code) >= 1", name: "ck_dental_chart_events_finding"
    t.check_constraint "part::text = ANY (ARRAY['crown'::text, 'root'::text]::text[])", name: "ck_dental_chart_events_part"
    t.check_constraint "procedure_code IS NULL OR procedure_code::text ~ '^[0-9]{10}$'::text", name: "ck_dental_chart_events_procedure_code"
    t.check_constraint "tooth = ANY (ARRAY[11, 12, 13, 14, 15, 16, 17, 18, 21, 22, 23, 24, 25, 26, 27, 28, 31, 32, 33, 34, 35, 36, 37, 38, 41, 42, 43, 44, 45, 46, 47, 48, 51, 52, 53, 54, 55, 61, 62, 63, 64, 65, 71, 72, 73, 74, 75, 81, 82, 83, 84, 85])", name: "ck_dental_chart_events_tooth"
  end

  create_table "dental_procedures", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "arch", limit: 5
    t.uuid "consultation_id", null: false
    t.datetime "created_at", null: false
    t.uuid "dental_prosthesis_order_id"
    t.uuid "dental_treatment_plan_item_id"
    t.string "face", limit: 1
    t.string "location_kind", null: false
    t.uuid "patient_id", null: false
    t.string "procedure_code", limit: 10, null: false
    t.integer "quantity", limit: 2, null: false
    t.string "sextant", limit: 2
    t.integer "tooth", limit: 2
    t.index ["consultation_id"], name: "idx_dental_procedures_consultation"
    t.index ["patient_id", "created_at"], name: "idx_dental_procedures_patient"
    t.check_constraint "(face IS NULL OR face::text = ANY (ARRAY['M'::text, 'D'::text, 'O'::text, 'V'::text, 'L'::text]::text[])) AND (sextant IS NULL OR sextant::text = ANY (ARRAY['S1'::text, 'S2'::text, 'S3'::text, 'S4'::text, 'S5'::text, 'S6'::text]::text[])) AND (arch IS NULL OR arch::text = ANY (ARRAY['upper'::text, 'lower'::text]::text[])) AND ((location_kind::text = 'tooth'::text AND tooth IS NOT NULL AND face IS NULL AND sextant IS NULL AND arch IS NULL) OR (location_kind::text = 'face'::text AND tooth IS NOT NULL AND face IS NOT NULL AND sextant IS NULL AND arch IS NULL) OR (location_kind::text = 'sextant'::text AND tooth IS NULL AND face IS NULL AND sextant IS NOT NULL AND arch IS NULL) OR (location_kind::text = 'arch'::text AND tooth IS NULL AND face IS NULL AND sextant IS NULL AND arch IS NOT NULL) OR (location_kind::text = 'mouth'::text AND tooth IS NULL AND face IS NULL AND sextant IS NULL AND arch IS NULL))", name: "ck_dental_procedures_location"
    t.check_constraint "location_kind::text = ANY (ARRAY['tooth'::text, 'face'::text, 'sextant'::text, 'arch'::text, 'mouth'::text]::text[])", name: "ck_dental_procedures_location_kind"
    t.check_constraint "procedure_code::text ~ '^[0-9]{10}$'::text", name: "ck_dental_procedures_procedure_code"
    t.check_constraint "quantity >= 1 AND quantity <= 32", name: "ck_dental_procedures_quantity"
    t.check_constraint "tooth IS NULL OR tooth = ANY (ARRAY[11, 12, 13, 14, 15, 16, 17, 18, 21, 22, 23, 24, 25, 26, 27, 28, 31, 32, 33, 34, 35, 36, 37, 38, 41, 42, 43, 44, 45, 46, 47, 48, 51, 52, 53, 54, 55, 61, 62, 63, 64, 65, 71, 72, 73, 74, 75, 81, 82, 83, 84, 85])", name: "ck_dental_procedures_tooth"
  end

  create_table "dental_prosthesis_orders", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "care_provider_id"
    t.uuid "consultation_id", null: false
    t.datetime "created_at", null: false
    t.uuid "created_by_user_id", null: false
    t.uuid "health_unit_id", null: false
    t.uuid "installed_in_consultation_id"
    t.string "laboratory_name", limit: 120
    t.uuid "patient_id", null: false
    t.string "procedure_code", limit: 10, null: false
    t.string "stage", null: false
    t.datetime "updated_at", null: false
    t.index ["health_unit_id", "stage", "created_at"], name: "idx_dental_prosthesis_orders_unit_stage"
    t.index ["patient_id", "created_at"], name: "idx_dental_prosthesis_orders_patient"
    t.check_constraint "(stage::text = 'installed'::text) = (installed_in_consultation_id IS NOT NULL)", name: "ck_dental_prosthesis_orders_installed"
    t.check_constraint "num_nonnulls(care_provider_id, laboratory_name) = 1", name: "ck_dental_prosthesis_orders_laboratory"
    t.check_constraint "laboratory_name IS NULL OR char_length(btrim(laboratory_name::text)) BETWEEN 3 AND 120", name: "ck_dental_prosthesis_orders_laboratory_name"
    t.check_constraint "procedure_code::text = ANY (ARRAY['0701070099'::text, '0701070102'::text, '0701070129'::text, '0701070137'::text, '0701070145'::text]::text[])", name: "ck_dental_prosthesis_orders_procedure_code"
    t.check_constraint "stage::text = ANY (ARRAY['impression'::text, 'sent'::text, 'received'::text, 'installed'::text, 'cancelled'::text]::text[])", name: "ck_dental_prosthesis_orders_stage"
  end

  create_table "dental_prosthesis_stages", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "by_user_id", null: false
    t.datetime "created_at", null: false
    t.uuid "dental_prosthesis_order_id", null: false
    t.text "reason"
    t.string "stage", null: false
    t.index ["dental_prosthesis_order_id", "created_at"], name: "idx_dental_prosthesis_stages_order"
    t.check_constraint "stage::text <> 'cancelled'::text OR reason IS NOT NULL", name: "ck_dental_prosthesis_stages_reason"
    t.check_constraint "stage::text = ANY (ARRAY['impression'::text, 'sent'::text, 'received'::text, 'installed'::text, 'cancelled'::text]::text[])", name: "ck_dental_prosthesis_stages_stage"
  end

  create_table "dental_treatment_plan_items", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "added_in_consultation_id", null: false
    t.string "arch", limit: 5
    t.text "cancel_reason"
    t.uuid "cancelled_in_addendum_id"
    t.uuid "cancelled_in_consultation_id"
    t.datetime "created_at", null: false
    t.uuid "dental_treatment_plan_id", null: false
    t.uuid "done_in_consultation_id"
    t.string "face", limit: 1
    t.string "location_kind", null: false
    t.string "procedure_code", limit: 10, null: false
    t.string "sextant", limit: 2
    t.string "status", null: false
    t.integer "tooth", limit: 2
    t.datetime "updated_at", null: false
    t.index ["dental_treatment_plan_id"], name: "idx_dental_plan_items_plan"
    t.check_constraint "(status::text = 'cancelled'::text) = (cancel_reason IS NOT NULL)", name: "ck_dental_treatment_plan_items_cancel_reason"
    t.check_constraint "(status::text = 'done'::text) = (done_in_consultation_id IS NOT NULL)", name: "ck_dental_treatment_plan_items_done"
    t.check_constraint "(face IS NULL OR face::text = ANY (ARRAY['M'::text, 'D'::text, 'O'::text, 'V'::text, 'L'::text]::text[])) AND (sextant IS NULL OR sextant::text = ANY (ARRAY['S1'::text, 'S2'::text, 'S3'::text, 'S4'::text, 'S5'::text, 'S6'::text]::text[])) AND (arch IS NULL OR arch::text = ANY (ARRAY['upper'::text, 'lower'::text]::text[])) AND ((location_kind::text = 'tooth'::text AND tooth IS NOT NULL AND face IS NULL AND sextant IS NULL AND arch IS NULL) OR (location_kind::text = 'face'::text AND tooth IS NOT NULL AND face IS NOT NULL AND sextant IS NULL AND arch IS NULL) OR (location_kind::text = 'sextant'::text AND tooth IS NULL AND face IS NULL AND sextant IS NOT NULL AND arch IS NULL) OR (location_kind::text = 'arch'::text AND tooth IS NULL AND face IS NULL AND sextant IS NULL AND arch IS NOT NULL) OR (location_kind::text = 'mouth'::text AND tooth IS NULL AND face IS NULL AND sextant IS NULL AND arch IS NULL))", name: "ck_dental_treatment_plan_items_location"
    t.check_constraint "location_kind::text = ANY (ARRAY['tooth'::text, 'face'::text, 'sextant'::text, 'arch'::text, 'mouth'::text]::text[])", name: "ck_dental_treatment_plan_items_location_kind"
    t.check_constraint "procedure_code::text ~ '^[0-9]{10}$'::text", name: "ck_dental_treatment_plan_items_procedure_code"
    t.check_constraint "status::text = ANY (ARRAY['planned'::text, 'done'::text, 'cancelled'::text]::text[])", name: "ck_dental_treatment_plan_items_status"
    t.check_constraint "tooth IS NULL OR tooth = ANY (ARRAY[11, 12, 13, 14, 15, 16, 17, 18, 21, 22, 23, 24, 25, 26, 27, 28, 31, 32, 33, 34, 35, 36, 37, 38, 41, 42, 43, 44, 45, 46, 47, 48, 51, 52, 53, 54, 55, 61, 62, 63, 64, 65, 71, 72, 73, 74, 75, 81, 82, 83, 84, 85])", name: "ck_dental_treatment_plan_items_tooth"
  end

  create_table "dental_treatment_plans", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.text "cancel_reason"
    t.datetime "closed_at"
    t.uuid "closed_by_user_id"
    t.uuid "closed_in_consultation_id"
    t.datetime "created_at", null: false
    t.uuid "health_unit_id", null: false
    t.uuid "opened_in_consultation_id", null: false
    t.uuid "patient_id", null: false
    t.string "status", null: false
    t.datetime "updated_at", null: false
    t.index ["patient_id", "health_unit_id"], name: "idx_dental_plans_one_open", unique: true, where: "((status)::text = 'open'::text)"
    t.index ["patient_id"], name: "idx_dental_plans_patient"
    t.check_constraint "(status::text = 'cancelled'::text) = (cancel_reason IS NOT NULL)", name: "ck_dental_treatment_plans_cancel_reason"
    t.check_constraint "(status::text = 'open'::text) = (closed_at IS NULL)", name: "ck_dental_treatment_plans_closed"
    t.check_constraint "status::text = ANY (ARRAY['open'::text, 'completed'::text, 'cancelled'::text]::text[])", name: "ck_dental_treatment_plans_status"
  end

  create_table "departments", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.boolean "active", default: true, null: false
    t.datetime "created_at", null: false
    t.string "name", limit: 80, null: false
    t.datetime "updated_at", null: false
    t.uuid "updated_by_user_id", null: false
    t.index "lower((name)::text)", name: "idx_departments_name", unique: true
    t.index ["updated_by_user_id"], name: "index_departments_on_updated_by_user_id"
  end

  create_table "device_loans", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "closed_health_unit_id"
    t.datetime "created_at", null: false
    t.uuid "created_by_user_id", null: false
    t.uuid "device_model_id", null: false
    t.uuid "health_unit_id", null: false
    t.timestamptz "loaned_at", null: false
    t.uuid "patient_id", null: false
    t.text "police_report_number"
    t.uuid "replaced_by_loan_id"
    t.timestamptz "returned_at"
    t.string "serial_number", null: false
    t.string "status", default: "active", null: false
    t.timestamptz "term_accepted_at", null: false
    t.datetime "updated_at", null: false
    t.integer "version", default: 1, null: false
    t.index ["health_unit_id", "loaned_at"], name: "idx_device_loans_unit"
    t.index ["patient_id", "loaned_at"], name: "idx_device_loans_patient"
    t.index ["replaced_by_loan_id"], name: "idx_device_loans_replaced_by", unique: true, where: "(replaced_by_loan_id IS NOT NULL)"
    t.index ["serial_number"], name: "idx_device_loans_active_serial", unique: true, where: "((status)::text = 'active'::text)"
    t.check_constraint "(status::text = 'active'::text) = (closed_health_unit_id IS NULL)", name: "ck_device_loans_closed"
    t.check_constraint "(status::text = 'active'::text) = (returned_at IS NULL)", name: "ck_device_loans_returned"
    t.check_constraint "(status::text = 'lost'::text) = (police_report_number IS NOT NULL)", name: "ck_device_loans_lost"
    t.check_constraint "(status::text = 'replaced'::text) = (replaced_by_loan_id IS NOT NULL) AND replaced_by_loan_id <> id", name: "ck_device_loans_replaced"
    t.check_constraint "(status::text = ANY (ARRAY['active'::text, 'returned'::text, 'replaced'::text, 'lost'::text])) AND version >= 1", name: "ck_device_loans_status"
  end

  create_table "device_models", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.boolean "active", default: true, null: false
    t.uuid "compatible_supply_catalog_item_id"
    t.datetime "created_at", null: false
    t.string "kind", null: false
    t.string "name", null: false
    t.string "supplier"
    t.datetime "updated_at", null: false
    t.integer "version", default: 1, null: false
    t.index "lower((name)::text)", name: "idx_device_models_name", unique: true
    t.check_constraint "char_length(name::text) >= 3 AND char_length(name::text) <= 120 AND (supplier IS NULL OR char_length(supplier::text) <= 120) AND version >= 1", name: "ck_device_models_name"
    t.check_constraint "kind::text = ANY (ARRAY['glucometer'::text, 'cgm_reader'::text])", name: "ck_device_models_kind"
  end

  create_table "disease_notification_events", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "by_user_id"
    t.string "classification"
    t.datetime "created_at", null: false
    t.uuid "notification_id", null: false
    t.text "reason"
    t.string "status", null: false
    t.index ["notification_id"], name: "index_disease_notification_events_on_notification_id"
    t.check_constraint "classification IS NULL OR (classification::text = ANY (ARRAY['confirmed'::text, 'discarded'::text, 'inconclusive'::text]))", name: "ck_disease_notification_events_classification"
    t.check_constraint "status::text = ANY (ARRAY['possible'::text, 'notified'::text, 'investigating'::text, 'closed'::text, 'entered'::text, 'dismissed'::text])", name: "ck_disease_notification_events_status"
  end

  create_table "disease_notifications", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "addendum_id"
    t.string "classification"
    t.datetime "closed_at"
    t.uuid "consultation_id"
    t.datetime "created_at", null: false
    t.string "deadline", null: false
    t.string "disease_code", limit: 48, null: false
    t.integer "disease_list_version"
    t.datetime "dismissed_at"
    t.datetime "due_at", null: false
    t.datetime "entered_at"
    t.text "form", null: false
    t.uuid "health_unit_id", null: false
    t.uuid "immunization_id"
    t.uuid "neighborhood_id"
    t.uuid "notifier_user_id"
    t.string "official_number", limit: 30
    t.string "origin", null: false
    t.uuid "patient_id", null: false
    t.string "residence_ibge", limit: 7
    t.boolean "resident_elsewhere", default: false, null: false
    t.string "status", null: false
    t.date "suspected_on", null: false
    t.date "symptoms_on"
    t.string "unit_cnes", limit: 7
    t.datetime "updated_at", null: false
    t.integer "version", default: 1, null: false
    t.index ["consultation_id"], name: "index_disease_notifications_on_consultation_id"
    t.index ["health_unit_id", "suspected_on"], name: "idx_disease_notifications_unit_suspected"
    t.index ["immunization_id"], name: "idx_disease_notifications_immunization"
    t.index ["patient_id", "disease_code"], name: "idx_disease_notifications_one_open", unique: true, where: "((status)::text = ANY (ARRAY['possible'::text, 'notified'::text, 'investigating'::text]))"
    t.index ["patient_id"], name: "index_disease_notifications_on_patient_id"
    t.index ["status", "due_at"], name: "idx_disease_notifications_status_due"
    t.index ["suspected_on"], name: "idx_disease_notifications_suspected_on"
    t.check_constraint "(classification IS NULL OR (classification::text = ANY (ARRAY['confirmed'::text, 'discarded'::text, 'inconclusive'::text]))) AND ((classification IS NOT NULL) = (status::text = ANY (ARRAY['closed'::text, 'entered'::text])))", name: "ck_disease_notifications_classification"
    t.check_constraint "(official_number IS NOT NULL) = (status::text = 'entered'::text)", name: "ck_disease_notifications_official_number"
    t.check_constraint "deadline::text = ANY (ARRAY['immediate'::text, 'weekly'::text])", name: "ck_disease_notifications_deadline"
    t.check_constraint "origin::text = ANY (ARRAY['consultation'::text, 'manual'::text, 'safety_net'::text])", name: "ck_disease_notifications_origin"
    t.check_constraint "resident_elsewhere = (residence_ibge IS NOT NULL) AND (residence_ibge IS NULL OR residence_ibge::text ~ '^[0-9]{7}$'::text)", name: "ck_disease_notifications_residence"
    t.check_constraint "status::text = ANY (ARRAY['possible'::text, 'notified'::text, 'investigating'::text, 'closed'::text, 'entered'::text, 'dismissed'::text])", name: "ck_disease_notifications_status"
    t.check_constraint "symptoms_on IS NULL OR symptoms_on <= suspected_on", name: "ck_disease_notifications_symptoms_on"
    t.check_constraint "version >= 1", name: "ck_disease_notifications_version"
  end

  create_table "dispensation_items", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "catalog_item_id"
    t.boolean "completes_item", default: false, null: false
    t.datetime "created_at", null: false
    t.uuid "dispensation_id", null: false
    t.uuid "external_prescription_item_id"
    t.boolean "mapped_from_free_text", default: false, null: false
    t.uuid "override_by_user_id"
    t.uuid "prescription_item_id"
    t.decimal "quantity", precision: 12, scale: 2, null: false
    t.text "quota_override_reason"
    t.uuid "stock_lot_id", null: false
    t.uuid "supply_catalog_item_id"
    t.string "supply_group"
    t.index ["dispensation_id"], name: "idx_dispensation_items_dispensation"
    t.index ["external_prescription_item_id"], name: "idx_dispensation_items_external_item"
    t.index ["prescription_item_id"], name: "idx_dispensation_items_prescription_item"
    t.check_constraint "(quota_override_reason IS NULL) = (override_by_user_id IS NULL) AND (quota_override_reason IS NULL OR supply_catalog_item_id IS NOT NULL)", name: "ck_dispensation_items_override"
    t.check_constraint "(supply_catalog_item_id IS NULL) = (supply_group IS NULL) AND (supply_group IS NULL OR supply_group::text = ANY (ARRAY['glucose_strip'::text, 'lancet'::text, 'insulin_syringe'::text, 'pen_needle'::text, 'ostomy_bag'::text, 'ostomy_accessory'::text, 'other'::text]))", name: "ck_dispensation_items_supply_group"
    t.check_constraint "NOT mapped_from_free_text OR prescription_item_id IS NOT NULL", name: "ck_dispensation_items_free_text"
    t.check_constraint "num_nonnulls(catalog_item_id, supply_catalog_item_id) = 1", name: "ck_dispensation_items_item"
    t.check_constraint "supply_catalog_item_id IS NULL AND num_nonnulls(prescription_item_id, external_prescription_item_id) = 1 OR supply_catalog_item_id IS NOT NULL AND prescription_item_id IS NULL AND external_prescription_item_id IS NULL", name: "ck_dispensation_items_source"
    t.check_constraint "quantity > 0::numeric AND quantity <= 99999.99", name: "ck_dispensation_items_quantity"
  end

  create_table "dispensations", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "clinical_document_id"
    t.text "collector_document"
    t.text "collector_name"
    t.datetime "created_at", null: false
    t.datetime "dispensed_at", null: false
    t.string "dispensed_by_role", null: false
    t.uuid "dispensed_by_user_id", null: false
    t.uuid "external_prescription_id"
    t.text "notification_number"
    t.uuid "patient_id", null: false
    t.boolean "retained", default: false, null: false
    t.uuid "stock_location_id", null: false
    t.uuid "supply_enrollment_id"
    t.index ["clinical_document_id"], name: "idx_dispensations_clinical_document"
    t.index ["external_prescription_id"], name: "idx_dispensations_external_prescription"
    t.index ["patient_id", "dispensed_at"], name: "idx_dispensations_patient"
    t.index ["supply_enrollment_id"], name: "idx_dispensations_supply_enrollment"
    t.check_constraint "(collector_name IS NULL) = (collector_document IS NULL) AND (collector_name IS NULL OR supply_enrollment_id IS NOT NULL)", name: "ck_dispensations_collector"
    t.check_constraint "dispensed_by_role::text = ANY (ARRAY['pharmacist'::text, 'pharmacy_assistant'::text])", name: "ck_dispensations_role"
    t.check_constraint "notification_number IS NULL OR retained", name: "ck_dispensations_retention"
    t.check_constraint "num_nonnulls(clinical_document_id, external_prescription_id, supply_enrollment_id) = 1", name: "ck_dispensations_prescription"
  end

  create_table "document_verification_lookups", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "clinical_document_id"
    t.datetime "created_at", null: false
    t.uuid "lab_report_id"
    t.string "outcome", null: false
    t.string "via", null: false
    t.index ["clinical_document_id"], name: "index_document_verification_lookups_on_clinical_document_id"
    t.index ["created_at"], name: "index_document_verification_lookups_on_created_at"
    t.index ["lab_report_id"], name: "index_document_verification_lookups_on_lab_report_id"
    t.check_constraint "(outcome::text = 'found'::text) = (clinical_document_id IS NOT NULL OR lab_report_id IS NOT NULL) AND (clinical_document_id IS NULL OR lab_report_id IS NULL)", name: "ck_document_verification_lookups_document"
    t.check_constraint "outcome::text = ANY (ARRAY['found'::text, 'not_found'::text])", name: "ck_document_verification_lookups_outcome"
    t.check_constraint "via::text = ANY (ARRAY['token'::text, 'short_code'::text])", name: "ck_document_verification_lookups_via"
  end

  create_table "domain_events", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "name", null: false
    t.datetime "occurred_at", null: false
    t.jsonb "payload", default: {}, null: false
    t.datetime "published_at"
    t.datetime "updated_at", null: false
    t.index ["name"], name: "index_domain_events_on_name"
    t.index ["occurred_at"], name: "idx_domain_events_pending", where: "(published_at IS NULL)"
    t.index ["occurred_at"], name: "index_domain_events_on_occurred_at"
  end

  create_table "endodontic_sessions", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.integer "canals", limit: 2, null: false
    t.uuid "consultation_id", null: false
    t.datetime "created_at", null: false
    t.uuid "endodontic_treatment_id", null: false
    t.index ["endodontic_treatment_id", "created_at"], name: "idx_endodontic_sessions_treatment"
    t.check_constraint "canals >= 1 AND canals <= 5", name: "ck_endodontic_sessions_canals"
  end

  create_table "endodontic_treatments", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.integer "canals", limit: 2, null: false
    t.uuid "completed_in_consultation_id"
    t.datetime "created_at", null: false
    t.uuid "health_unit_id", null: false
    t.uuid "opened_in_consultation_id", null: false
    t.uuid "patient_id", null: false
    t.string "status", null: false
    t.integer "tooth", limit: 2, null: false
    t.datetime "updated_at", null: false
    t.index ["patient_id", "tooth"], name: "idx_endodontic_treatments_one_in_progress", unique: true, where: "((status)::text = 'in_progress'::text)"
    t.index ["patient_id"], name: "idx_endodontic_treatments_patient"
    t.check_constraint "canals >= 1 AND canals <= 5", name: "ck_endodontic_treatments_canals"
    t.check_constraint "(status::text = 'completed'::text) = (completed_in_consultation_id IS NOT NULL)", name: "ck_endodontic_treatments_completed"
    t.check_constraint "status::text = ANY (ARRAY['in_progress'::text, 'completed'::text]::text[])", name: "ck_endodontic_treatments_status"
    t.check_constraint "tooth = ANY (ARRAY[11, 12, 13, 14, 15, 16, 17, 18, 21, 22, 23, 24, 25, 26, 27, 28, 31, 32, 33, 34, 35, 36, 37, 38, 41, 42, 43, 44, 45, 46, 47, 48, 51, 52, 53, 54, 55, 61, 62, 63, 64, 65, 71, 72, 73, 74, 75, 81, 82, 83, 84, 85])", name: "ck_endodontic_treatments_tooth"
  end

  create_table "euthanasias", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "animal_id", null: false
    t.uuid "bite_observation_id"
    t.datetime "created_at", null: false
    t.string "legal_basis", null: false, array: true
    t.date "performed_on", null: false
    t.uuid "professional_id", null: false
    t.string "reason", null: false
    t.text "reason_note", null: false
    t.uuid "shelter_stay_id"
    t.index ["animal_id"], name: "idx_euthanasias_animal", unique: true
    t.index ["bite_observation_id"], name: "idx_euthanasias_observation", where: "(bite_observation_id IS NOT NULL)"
    t.index ["performed_on"], name: "idx_euthanasias_day"
    t.index ["shelter_stay_id"], name: "idx_euthanasias_stay", where: "(shelter_stay_id IS NOT NULL)"
    t.check_constraint "cardinality(legal_basis) >= 1 AND legal_basis <@ ARRAY['cfmv_1000_2012'::text::character varying, 'law_14228_2021'::text::character varying]", name: "ck_euthanasias_legal_basis"
    t.check_constraint "reason::text = ANY (ARRAY['leishmaniasis'::text, 'rabies_suspect'::text, 'untreatable_suffering'::text, 'public_health_risk'::text, 'other'::text])", name: "ck_euthanasias_reason"
  end

  create_table "exam_catalog_items", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.integer "acknowledge_days"
    t.boolean "active", default: true, null: false
    t.integer "authorize_days"
    t.integer "collect_days"
    t.datetime "created_at", null: false
    t.string "release_policy", default: "after_acknowledgement", null: false
    t.boolean "requires_authorization", default: false, null: false
    t.integer "result_days"
    t.jsonb "result_fields", default: [], null: false
    t.integer "schedule_days"
    t.string "sigtap_code", limit: 10, null: false
    t.datetime "updated_at", null: false
    t.index ["sigtap_code"], name: "index_exam_catalog_items_on_sigtap_code", unique: true
    t.check_constraint "(authorize_days IS NULL OR authorize_days >= 1 AND authorize_days <= 365) AND (schedule_days IS NULL OR schedule_days >= 1 AND schedule_days <= 365) AND (collect_days IS NULL OR collect_days >= 1 AND collect_days <= 365) AND (result_days IS NULL OR result_days >= 1 AND result_days <= 365) AND (acknowledge_days IS NULL OR acknowledge_days >= 1 AND acknowledge_days <= 365)", name: "ck_exam_catalog_items_days"
    t.check_constraint "release_policy::text = ANY (ARRAY['immediate'::text, 'after_acknowledgement'::text, 'never_citizen'::text])", name: "ck_exam_catalog_items_policy"
    t.check_constraint "sigtap_code::text ~ '^02[0-9]{8}$'::text", name: "ck_exam_catalog_items_sigtap"
  end

  create_table "exam_files", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.integer "byte_size", null: false
    t.datetime "consumed_at"
    t.string "content_type", null: false
    t.datetime "created_at", null: false
    t.text "data", null: false
    t.uuid "exam_provider_id"
    t.string "sha256", limit: 64, null: false
    t.uuid "uploaded_by_user_id"
    t.string "purpose", limit: 30
    t.index ["created_at"], name: "idx_exam_files_orphans", where: "(consumed_at IS NULL)"
    t.index ["exam_provider_id"], name: "index_exam_files_on_exam_provider_id"
    t.index ["uploaded_by_user_id"], name: "index_exam_files_on_uploaded_by_user_id"
    t.check_constraint "byte_size > 0 AND byte_size <= 10485760", name: "ck_exam_files_size"
    t.check_constraint "content_type::text = ANY (ARRAY['application/pdf'::text, 'image/jpeg'::text, 'image/png'::text])", name: "ck_exam_files_content_type"
    t.check_constraint "purpose IS NULL OR purpose::text = ANY (ARRAY['eqa_annual_report'::text, 'tfd_accountability'::text, 'ombudsman_attachment'::text])", name: "ck_exam_files_purpose"
  end

  create_table "exam_order_events", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "actor_provider_id"
    t.uuid "actor_user_id"
    t.date "closed_stage_due_on"
    t.datetime "created_at", null: false
    t.string "escalation_reason"
    t.uuid "exam_order_id", null: false
    t.string "kind", null: false
    t.datetime "occurred_at", null: false
    t.text "reason"
    t.bigint "txid", default: -> { "txid_current()" }, null: false
    t.index ["exam_order_id", "escalation_reason"], name: "idx_exam_order_events_escalation_once", unique: true, where: "((kind)::text = 'escalated'::text)"
    t.index ["exam_order_id", "occurred_at"], name: "idx_exam_order_events_order"
    t.index ["kind", "occurred_at"], name: "idx_exam_order_events_kind"
    t.check_constraint "(kind::text <> ALL (ARRAY['denied'::text, 'cancelled'::text])) OR reason IS NOT NULL", name: "ck_exam_order_events_reason"
    t.check_constraint "(kind::text = 'escalated'::text) = (escalation_reason IS NOT NULL)", name: "ck_exam_order_events_escalation"
    t.check_constraint "actor_user_id IS NOT NULL OR actor_provider_id IS NOT NULL OR kind::text = 'escalated'::text", name: "ck_exam_order_events_actor"
    t.check_constraint "escalation_reason IS NULL OR (escalation_reason::text = ANY (ARRAY['overdue'::text, 'critical'::text, 'unlinked_requester'::text]))", name: "ck_exam_order_events_escalation_reason"
    t.check_constraint "kind::text = ANY (ARRAY['requested'::text, 'authorized'::text, 'denied'::text, 'scheduled'::text, 'collected'::text, 'resulted'::text, 'acknowledged'::text, 'escalated'::text, 'cancelled'::text, 'result_rectified'::text])", name: "ck_exam_order_events_kind"
  end

  create_table "exam_orders", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "cid10_justification", limit: 4
    t.uuid "consultation_exam_request_id"
    t.datetime "created_at", null: false
    t.uuid "created_by_user_id"
    t.datetime "escalated_at"
    t.uuid "exam_provider_id"
    t.string "external_reference", limit: 60
    t.string "gal_requisition", limit: 30
    t.uuid "guide_file_id"
    t.string "origin", null: false
    t.uuid "patient_id", null: false
    t.string "priority", default: "routine", null: false
    t.text "requester_cns"
    t.text "requester_name"
    t.uuid "requester_user_id"
    t.datetime "scheduled_at"
    t.string "scheduled_place", limit: 200
    t.string "short_code", limit: 10, null: false
    t.string "sigtap_code", limit: 10, null: false
    t.string "sigtap_competence", limit: 6, null: false
    t.string "stage"
    t.date "stage_due_on"
    t.datetime "stage_opened_at"
    t.string "status", null: false
    t.datetime "status_changed_at", null: false
    t.uuid "unit_id", null: false
    t.datetime "updated_at", null: false
    t.index ["consultation_exam_request_id"], name: "index_exam_orders_on_consultation_exam_request_id", unique: true
    t.index ["exam_provider_id", "status"], name: "idx_exam_orders_provider_status"
    t.index ["guide_file_id"], name: "index_exam_orders_on_guide_file_id", unique: true
    t.index ["patient_id", "created_at"], name: "idx_exam_orders_patient_created"
    t.index ["requester_user_id", "status"], name: "idx_exam_orders_requester_status"
    t.index ["short_code"], name: "index_exam_orders_on_short_code", unique: true
    t.index ["status", "stage_due_on"], name: "idx_exam_orders_status_due"
    t.index ["unit_id", "status"], name: "idx_exam_orders_unit_status"
    t.check_constraint "(origin::text = 'consultation'::text) = (consultation_exam_request_id IS NOT NULL)", name: "ck_exam_orders_consultation"
    t.check_constraint "cid10_justification IS NULL OR cid10_justification::text ~ '^[A-Z][0-9]{2}[0-9X]?$'::text", name: "ck_exam_orders_cid10"
    t.check_constraint "gal_requisition IS NULL OR gal_requisition::text ~ '^[0-9A-Za-z-]{1,30}$'::text", name: "ck_exam_orders_gal"
    t.check_constraint "origin::text <> 'reception_guide'::text OR guide_file_id IS NOT NULL", name: "ck_exam_orders_guide"
    t.check_constraint "origin::text = ANY (ARRAY['consultation'::text, 'reception_guide'::text, 'pec'::text, 'lab_reception'::text])", name: "ck_exam_orders_origin"
    t.check_constraint "priority::text = ANY (ARRAY['routine'::text, 'urgent'::text])", name: "ck_exam_orders_priority"
    t.check_constraint "requester_user_id IS NOT NULL OR requester_name IS NOT NULL", name: "ck_exam_orders_requester"
    t.check_constraint "short_code::text ~ '^[23456789ABCDEFGHJKMNPQRSTUVWXYZ]{10}$'::text", name: "ck_exam_orders_short_code"
    t.check_constraint "sigtap_code::text ~ '^02[0-9]{8}$'::text", name: "ck_exam_orders_sigtap"
    t.check_constraint "sigtap_competence::text ~ '^[0-9]{4}(0[1-9]|1[0-2])$'::text", name: "ck_exam_orders_competence"
    t.check_constraint "stage IS NULL OR (stage::text = ANY (ARRAY['authorize'::text, 'schedule'::text, 'collect'::text, 'result'::text, 'acknowledge'::text]))", name: "ck_exam_orders_stage"
    t.check_constraint "status::text = ANY (ARRAY['awaiting_authorization'::text, 'denied'::text, 'awaiting_schedule'::text, 'scheduled'::text, 'collected'::text, 'resulted'::text, 'acknowledged'::text, 'cancelled'::text])", name: "ck_exam_orders_status"
  end

  create_table "exam_provider_items", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.integer "acknowledge_days"
    t.integer "authorize_days"
    t.integer "collect_days"
    t.datetime "created_at", null: false
    t.uuid "exam_catalog_item_id", null: false
    t.uuid "exam_provider_id", null: false
    t.integer "result_days"
    t.integer "schedule_days"
    t.datetime "updated_at", null: false
    t.index ["exam_catalog_item_id"], name: "index_exam_provider_items_on_exam_catalog_item_id"
    t.index ["exam_provider_id", "exam_catalog_item_id"], name: "idx_exam_provider_items_pair", unique: true
    t.check_constraint "(authorize_days IS NULL OR authorize_days >= 1 AND authorize_days <= 365) AND (schedule_days IS NULL OR schedule_days >= 1 AND schedule_days <= 365) AND (collect_days IS NULL OR collect_days >= 1 AND collect_days <= 365) AND (result_days IS NULL OR result_days >= 1 AND result_days <= 365) AND (acknowledge_days IS NULL OR acknowledge_days >= 1 AND acknowledge_days <= 365)", name: "ck_exam_provider_items_days"
  end

  create_table "exam_provider_users", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.uuid "exam_provider_id", null: false
    t.uuid "user_id", null: false
    t.index ["exam_provider_id"], name: "index_exam_provider_users_on_exam_provider_id"
    t.index ["user_id"], name: "index_exam_provider_users_on_user_id", unique: true
  end

  create_table "exam_providers", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.boolean "active", default: true, null: false
    t.string "address", limit: 200
    t.string "cnes", limit: 7
    t.datetime "created_at", null: false
    t.string "fhir_token_digest", limit: 64
    t.datetime "fhir_token_revoked_at"
    t.datetime "fhir_token_rotated_at"
    t.string "kind", null: false
    t.string "name", limit: 120, null: false
    t.string "phone", limit: 11
    t.boolean "simulated", default: false, null: false
    t.datetime "updated_at", null: false
    t.boolean "uses_municipal_lab", default: false, null: false
    t.index "lower((name)::text)", name: "idx_exam_providers_name_ci", unique: true
    t.index ["fhir_token_digest"], name: "idx_exam_providers_token", unique: true, where: "(fhir_token_digest IS NOT NULL)"
    t.check_constraint "cnes IS NULL OR cnes::text ~ '^[0-9]{7}$'::text", name: "ck_exam_providers_cnes"
    t.check_constraint "kind::text = ANY (ARRAY['municipal'::text, 'accredited'::text, 'consortium'::text, 'lacen'::text, 'imaging'::text])", name: "ck_exam_providers_kind"
    t.check_constraint "phone IS NULL OR phone::text ~ '^[0-9]{10,11}$'::text", name: "ck_exam_providers_phone"
  end

  create_table "exam_results", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "consultation_id"
    t.datetime "created_at", null: false
    t.boolean "critical", default: false, null: false
    t.uuid "exam_order_id"
    t.uuid "exam_provider_id"
    t.string "fhir_identifier", limit: 128
    t.string "laboratory_name", limit: 160, null: false
    t.string "origin", null: false
    t.uuid "patient_id", null: false
    t.uuid "pdf_file_id", null: false
    t.uuid "registered_by_provider_id"
    t.uuid "registered_by_user_id"
    t.date "released_on", null: false
    t.uuid "replaces_result_id"
    t.string "sigtap_code", limit: 10, null: false
    t.string "source", null: false
    t.text "values", null: false
    t.index ["exam_order_id"], name: "idx_exam_results_order"
    t.index ["exam_order_id"], name: "idx_exam_results_order_original", unique: true, where: "(replaces_result_id IS NULL)"
    t.index ["exam_provider_id", "fhir_identifier"], name: "idx_exam_results_fhir_identifier", unique: true, where: "(fhir_identifier IS NOT NULL)"
    t.index ["patient_id", "created_at"], name: "idx_exam_results_patient_created"
    t.index ["pdf_file_id"], name: "index_exam_results_on_pdf_file_id", unique: true
    t.index ["replaces_result_id"], name: "index_exam_results_on_replaces_result_id", unique: true
    t.check_constraint "(fhir_identifier IS NULL) = (source::text <> 'fhir'::text)", name: "ck_exam_results_fhir"
    t.check_constraint "(origin::text = 'order'::text) = (exam_order_id IS NOT NULL)", name: "ck_exam_results_order"
    t.check_constraint "origin::text = ANY (ARRAY['order'::text, 'external'::text])", name: "ck_exam_results_origin"
    t.check_constraint "registered_by_user_id IS NOT NULL OR registered_by_provider_id IS NOT NULL", name: "ck_exam_results_registrant"
    t.check_constraint "replaces_result_id IS NULL OR origin::text = 'order'::text", name: "ck_exam_results_replaces"
    t.check_constraint "source::text = ANY (ARRAY['unit'::text, 'provider'::text, 'fhir'::text, 'consultation'::text, 'lab'::text])", name: "ck_exam_results_source"
  end

  create_table "external_prescription_items", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "catalog_item_id", null: false
    t.integer "catmat_code", null: false
    t.boolean "continuous", default: false, null: false
    t.string "controlled_list", limit: 3
    t.text "dosage_instructions", null: false
    t.uuid "external_prescription_id", null: false
    t.integer "position", null: false
    t.decimal "quantity", precision: 12, scale: 2, null: false
    t.string "quantity_unit", limit: 30, null: false
    t.index ["external_prescription_id", "position"], name: "idx_external_prescription_items_position", unique: true
    t.check_constraint "position >= 1", name: "ck_external_prescription_items_position"
    t.check_constraint "quantity > 0::numeric AND quantity <= 99999.99", name: "ck_external_prescription_items_quantity"
  end

  create_table "external_prescriptions", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "council", null: false
    t.string "council_number", limit: 10, null: false
    t.string "council_state", limit: 2, null: false
    t.datetime "created_at", null: false
    t.date "issued_on", null: false
    t.text "notification_number"
    t.uuid "patient_id", null: false
    t.string "prescriber_name", limit: 120, null: false
    t.uuid "recorded_by_user_id", null: false
    t.uuid "stock_location_id", null: false
    t.index ["patient_id"], name: "idx_external_prescriptions_patient"
    t.check_constraint "council::text = ANY (ARRAY['CRM'::text, 'CRO'::text, 'COREN'::text])", name: "ck_external_prescriptions_council"
    t.check_constraint "council_number::text ~ '^[0-9]{1,10}$'::text", name: "ck_external_prescriptions_council_number"
    t.check_constraint "council_state::text ~ '^[A-Z]{2}$'::text", name: "ck_external_prescriptions_council_state"
  end

  create_table "families", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.uuid "household_id", null: false
    t.text "income_band"
    t.text "living_since"
    t.integer "members_count"
    t.boolean "moved_out", default: false, null: false
    t.uuid "responsible_patient_id", null: false
    t.datetime "updated_at", null: false
    t.index ["household_id"], name: "idx_families_household"
    t.index ["household_id", "responsible_patient_id"], name: "idx_families_one_responsible", unique: true, where: "(NOT moved_out)"
    t.index ["responsible_patient_id"], name: "idx_families_responsible_patient"
    t.check_constraint "members_count IS NULL OR (members_count >= 1 AND members_count <= 999)", name: "ck_families_members_count"
  end

  create_table "field_devices", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.datetime "last_used_at"
    t.string "name", null: false
    t.uuid "professional_id", null: false
    t.datetime "revoked_at"
    t.uuid "revoked_by_user_id"
    t.string "revoked_reason"
    t.string "token_digest", limit: 64, null: false
    t.uuid "user_id", null: false
    t.index ["token_digest"], name: "index_field_devices_on_token_digest", unique: true
    t.index ["user_id"], name: "idx_field_devices_active_by_user", where: "(revoked_at IS NULL)"
    t.check_constraint "((revoked_at IS NULL) = (revoked_reason IS NULL))", name: "ck_field_devices_revoked"
    t.check_constraint "(revoked_by_user_id IS NULL) OR ((revoked_reason)::text = ANY (ARRAY['admin'::character varying::text, 'user'::character varying::text, 'replaced'::character varying::text]))", name: "ck_field_devices_revoked_by"
    t.check_constraint "(revoked_reason IS NULL) OR ((revoked_reason)::text = ANY (ARRAY['user'::character varying::text, 'admin'::character varying::text, 'replaced'::character varying::text, 'membership_ended'::character varying::text, 'user_disabled'::character varying::text]))", name: "ck_field_devices_revoked_reason"
    t.check_constraint "(token_digest)::text ~ '^[0-9a-f]{64}$'::text", name: "ck_field_devices_token_digest"
    t.check_constraint "length(btrim((name)::text)) >= 1 AND length(btrim((name)::text)) <= 60", name: "ck_field_devices_name"
  end

  create_table "field_sync_receipts", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "client_uuid", null: false
    t.datetime "created_at", null: false
    t.uuid "field_device_id", null: false
    t.string "item_type", null: false
    t.uuid "result_id", null: false
    t.string "result_type", null: false
    t.integer "result_version"
    t.uuid "user_id", null: false
    t.index ["client_uuid"], name: "idx_field_sync_receipts_client_uuid", unique: true
    t.check_constraint "(result_version IS NULL) OR (result_version >= 1)", name: "ck_field_sync_receipts_result_version"
    t.check_constraint "item_type::text = ANY (ARRAY['home_visit'::character varying::text, 'home_visit_withdrawal'::character varying::text, 'collective_activity'::character varying::text, 'patient'::character varying::text, 'household'::character varying::text, 'individual_registration'::character varying::text, 'family'::character varying::text, 'ovitrap_installation'::character varying::text, 'ovitrap_collection'::character varying::text, 'animal'::character varying::text, 'rabies_vaccination'::character varying::text, 'leish_collection'::character varying::text, 'collar'::character varying::text])", name: "ck_field_sync_receipts_item_type"
  end

  create_table "field_sync_tombstones", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.uuid "entity_id", null: false
    t.string "entity_type", null: false
    t.uuid "micro_area_id", null: false
    t.string "reason", null: false
    t.index ["micro_area_id", "created_at"], name: "idx_field_sync_tombstones_micro_area"
    t.check_constraint "entity_type::text = ANY (ARRAY['household'::character varying::text, 'registration'::character varying::text, 'animal'::character varying::text, 'leish_survey'::character varying::text])", name: "ck_field_sync_tombstones_entity_type"
    t.check_constraint "reason::text = ANY (ARRAY['moved'::character varying::text, 'erased'::character varying::text, 'out_of_scope'::character varying::text])", name: "ck_field_sync_tombstones_reason"
  end

  create_table "fpo_imports", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "applied_at"
    t.uuid "applied_by_user_id"
    t.datetime "created_at", null: false
    t.string "file_sha256", limit: 64, null: false
    t.jsonb "report", default: {}, null: false
    t.jsonb "rows", default: [], null: false
    t.string "status", default: "validated", null: false
    t.datetime "updated_at", null: false
    t.uuid "uploaded_by_user_id", null: false
    t.integer "version", default: 1, null: false
    t.check_constraint "(applied_at IS NOT NULL) = (status::text = 'applied'::text) AND (applied_by_user_id IS NOT NULL) = (applied_at IS NOT NULL)", name: "ck_fpo_imports_applied"
    t.check_constraint "file_sha256::text ~ '^[0-9a-f]{64}$'::text", name: "ck_fpo_imports_sha256"
    t.check_constraint "status::text = ANY (ARRAY['validated'::text, 'applied'::text, 'discarded'::text])", name: "ck_fpo_imports_status"
    t.check_constraint "version >= 1", name: "ck_fpo_imports_version"
  end

  create_table "fpo_lines", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.bigint "amount_cents", null: false
    t.uuid "care_provider_id", null: false
    t.string "code", limit: 10, null: false
    t.string "competence", limit: 6, null: false
    t.bigint "complement_cents_per_unit", default: 0, null: false
    t.datetime "created_at", null: false
    t.uuid "created_by_user_id", null: false
    t.string "faec_program", limit: 6
    t.string "financing", null: false
    t.string "level", null: false
    t.integer "quantity", null: false
    t.datetime "updated_at", null: false
    t.uuid "updated_by_user_id", null: false
    t.integer "version", default: 1, null: false
    t.index "competence, care_provider_id, level, code, financing, COALESCE(faec_program, ''::character varying)", name: "idx_fpo_lines_unique", unique: true
    t.check_constraint "(financing::text = 'faec'::text) = (faec_program IS NOT NULL)", name: "ck_fpo_lines_faec_program"
    t.check_constraint "code::text ~ '^[0-9]+$'::text AND length(code::text) =\nCASE level::text\n    WHEN 'procedure'::text THEN 10\n    WHEN 'organization_form'::text THEN 6\n    WHEN 'subgroup'::text THEN 4\n    WHEN 'group'::text THEN 2\n    ELSE NULL::integer\nEND", name: "ck_fpo_lines_code"
    t.check_constraint "competence::text ~ '^[0-9]{4}(0[1-9]|1[0-2])$'::text", name: "ck_fpo_lines_competence"
    t.check_constraint "financing::text <> 'faec'::text OR level::text = 'procedure'::text", name: "ck_fpo_lines_faec_level"
    t.check_constraint "financing::text = ANY (ARRAY['mac'::text, 'faec'::text, 'credits'::text])", name: "ck_fpo_lines_financing"
    t.check_constraint "level::text = ANY (ARRAY['procedure'::text, 'organization_form'::text, 'subgroup'::text, 'group'::text])", name: "ck_fpo_lines_level"
    t.check_constraint "quantity >= 0 AND amount_cents >= 0 AND complement_cents_per_unit >= 0", name: "ck_fpo_lines_amounts"
    t.check_constraint "version >= 1", name: "ck_fpo_lines_version"
  end

  create_table "fpo_reservations", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.bigint "cents", null: false
    t.string "competence", limit: 6, null: false
    t.datetime "created_at", null: false
    t.uuid "fpo_line_id", null: false
    t.uuid "moved_to_reservation_id"
    t.integer "quantity", null: false
    t.uuid "regulation_authorization_id", null: false
    t.datetime "released_at"
    t.index ["fpo_line_id"], name: "idx_fpo_reservations_live", where: "((released_at IS NULL) AND (moved_to_reservation_id IS NULL))"
    t.index ["regulation_authorization_id"], name: "index_fpo_reservations_on_regulation_authorization_id"
    t.check_constraint "cents >= 0 AND quantity >= 1", name: "ck_fpo_reservations_values"
    t.check_constraint "competence::text ~ '^[0-9]{4}(0[1-9]|1[0-2])$'::text", name: "ck_fpo_reservations_competence"
  end

  create_table "health_team_members", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "cbo_code", null: false
    t.datetime "created_at", null: false
    t.date "ended_on"
    t.uuid "health_team_id", null: false
    t.uuid "professional_id", null: false
    t.date "started_on", null: false
    t.datetime "updated_at", null: false
    t.index ["health_team_id"], name: "index_health_team_members_on_health_team_id"
    t.index ["professional_id", "health_team_id"], name: "idx_health_team_members_one_active", unique: true, where: "(ended_on IS NULL)"
    t.index ["professional_id"], name: "index_health_team_members_on_professional_id"
    t.check_constraint "cbo_code::text ~ '^[0-9]{6}$'::text", name: "ck_health_team_members_cbo_code"
    t.check_constraint "ended_on IS NULL OR ended_on >= started_on", name: "ck_health_team_members_order"
  end

  create_table "health_teams", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.boolean "active", default: true, null: false
    t.uuid "associated_team_id"
    t.datetime "created_at", null: false
    t.uuid "health_unit_id", null: false
    t.string "ine", limit: 10, null: false
    t.string "kind", null: false
    t.string "name", limit: 120
    t.datetime "updated_at", null: false
    t.index ["associated_team_id"], name: "index_health_teams_on_associated_team_id"
    t.index ["health_unit_id"], name: "index_health_teams_on_health_unit_id"
    t.index ["ine"], name: "index_health_teams_on_ine", unique: true
    t.check_constraint "associated_team_id IS NULL OR kind::text = '71'::text", name: "ck_health_teams_associated_team"
    t.check_constraint "ine::text ~ '^[0-9]{10}$'::text", name: "ck_health_teams_ine"
    t.check_constraint "kind::text = ANY (ARRAY['70'::text, '71'::text, '76'::text])", name: "ck_health_teams_kind"
  end

  create_table "health_unit_drains", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.integer "appointments_count", null: false
    t.datetime "created_at", null: false
    t.uuid "drained_by_user_id", null: false
    t.uuid "health_unit_id", null: false
    t.text "reason", null: false
    t.integer "requests_count", null: false
    t.uuid "target_unit_id", null: false
    t.index ["drained_by_user_id"], name: "index_health_unit_drains_on_drained_by_user_id"
    t.index ["health_unit_id"], name: "index_health_unit_drains_on_health_unit_id"
    t.index ["target_unit_id"], name: "index_health_unit_drains_on_target_unit_id"
    t.check_constraint "length(btrim(reason)) >= 10", name: "ck_health_unit_drains_reason"
  end

  create_table "health_units", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.boolean "active", default: true, null: false
    t.string "address_complement", limit: 80
    t.string "address_number", limit: 20
    t.string "address_street", limit: 160
    t.string "address_zip", limit: 8
    t.string "caps_modality"
    t.string "cnes", limit: 7
    t.boolean "collects_samples", default: false, null: false
    t.datetime "created_at", null: false
    t.boolean "dispenses", default: false, null: false
    t.string "kind", null: false
    t.string "name", null: false
    t.uuid "neighborhood_id"
    t.boolean "notifying", default: false, null: false
    t.uuid "ostomy_responsible_professional_id"
    t.boolean "ostomy_service", default: false, null: false
    t.string "phone", limit: 11
    t.string "screening_scope", default: "walk_in", null: false
    t.string "service_classification", limit: 3
    t.boolean "show_wait_times", default: false, null: false
    t.string "ticket_prefix", limit: 3, default: "A", null: false
    t.datetime "updated_at", null: false
    t.index ["cnes"], name: "idx_health_units_cnes", unique: true, where: "(cnes IS NOT NULL)"
    t.index "lower((name)::text)", name: "idx_health_units_name_ci", unique: true
    t.index ["neighborhood_id"], name: "index_health_units_on_neighborhood_id"
    t.check_constraint "(kind::text = 'caps'::text) = (caps_modality IS NOT NULL) AND (caps_modality IS NULL OR caps_modality::text = ANY (ARRAY['caps_i'::text, 'caps_ii'::text, 'caps_iii'::text, 'caps_i_child'::text, 'caps_ad'::text, 'caps_ad_iii'::text, 'caps_ad_iv'::text])) AND (service_classification IS NULL OR (kind::text = 'caps'::text AND service_classification::text ~ '^[0-9]{3}$'::text))", name: "ck_health_units_caps"
    t.check_constraint "address_zip IS NULL OR address_zip::text ~ '^[0-9]{8}$'::text", name: "ck_health_units_address_zip"
    t.check_constraint "cnes IS NULL OR cnes::text ~ '^[0-9]{7}$'::text", name: "ck_health_units_cnes"
    t.check_constraint "kind::text = ANY (ARRAY['ubs'::text, 'upa'::text, 'hospital'::text, 'other'::text, 'ceo'::text, 'health_management'::text, 'caps'::text, 'environmental_surveillance'::text])", name: "ck_health_units_kind"
    t.check_constraint "(NOT ostomy_service OR kind::text <> 'ubs'::text) AND (ostomy_responsible_professional_id IS NULL OR ostomy_service)", name: "ck_health_units_ostomy"
    t.check_constraint "phone IS NULL OR phone::text ~ '^[0-9]{10,11}$'::text", name: "ck_health_units_phone"
    t.check_constraint "screening_scope::text = ANY (ARRAY['walk_in'::text, 'all'::text])", name: "ck_health_units_screening_scope"
    t.check_constraint "ticket_prefix::text ~ '^[A-Z]{1,3}$'::text", name: "ck_health_units_ticket_prefix"
  end

  create_table "home_visit_days", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "cbo", limit: 6, null: false
    t.datetime "closed_at"
    t.string "closed_by"
    t.uuid "closed_by_user_id"
    t.datetime "created_at", null: false
    t.date "day", null: false
    t.uuid "professional_id", null: false
    t.integer "sequence", default: 1, null: false
    t.string "state", default: "open", null: false
    t.uuid "team_id", null: false
    t.uuid "user_id", null: false
    t.index ["professional_id", "team_id", "day", "sequence"], name: "idx_home_visit_days_sheet", unique: true
    t.index ["professional_id", "team_id", "day"], name: "idx_home_visit_days_one_open", unique: true, where: "((state)::text = 'open'::text)"
    t.index ["state", "day"], name: "idx_home_visit_days_open_by_day", where: "((state)::text = 'open'::text)"
    t.index ["team_id", "day", "sequence", "id"], name: "idx_home_visit_days_team"
    t.check_constraint "((state)::text = 'closed'::text) = (closed_at IS NOT NULL) AND ((state)::text = 'closed'::text) = (closed_by IS NOT NULL) AND (closed_by_user_id IS NULL OR (closed_by)::text = 'user'::text)", name: "ck_home_visit_days_closed"
    t.check_constraint "(state)::text = ANY (ARRAY['open'::character varying::text, 'closed'::character varying::text]) AND sequence >= 1 AND (closed_by IS NULL OR (closed_by)::text = ANY (ARRAY['user'::character varying::text, 'job'::character varying::text, 'full'::character varying::text]))", name: "ck_home_visit_days_values"
  end

  create_table "home_visits", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "client_uuid", null: false
    t.datetime "created_at", null: false
    t.uuid "family_id"
    t.uuid "field_device_id"
    t.boolean "has_reason", default: false, null: false
    t.uuid "home_visit_day_id", null: false
    t.uuid "household_id"
    t.text "location"
    t.text "measurements"
    t.uuid "micro_area_id"
    t.text "note"
    t.datetime "occurred_at", null: false
    t.string "origin", null: false
    t.integer "outcome", null: false
    t.boolean "out_of_area", default: false, null: false
    t.uuid "patient_id"
    t.string "property_type", null: false
    t.text "reasons"
    t.uuid "recorded_by_user_id", null: false
    t.boolean "shared", default: false, null: false
    t.integer "shift", null: false
    t.string "subject", null: false
    t.text "withdrawal_reason"
    t.datetime "withdrawn_at"
    t.uuid "withdrawn_by_user_id"
    t.index ["client_uuid"], name: "idx_home_visits_client_uuid", unique: true
    t.index ["home_visit_day_id"], name: "idx_home_visits_day"
    t.index ["micro_area_id", "occurred_at"], name: "idx_home_visits_micro_area"
    t.index ["patient_id", "occurred_at"], name: "idx_home_visits_patient_done", where: "((withdrawn_at IS NULL) AND (outcome = 1))"
    t.index ["patient_id"], name: "idx_home_visits_patient"
    t.check_constraint "(micro_area_id IS NULL) = out_of_area", name: "ck_home_visits_area"
    t.check_constraint "(subject)::text <> 'family_responsible'::text OR family_id IS NOT NULL", name: "ck_home_visits_family"
    t.check_constraint "(withdrawn_at IS NULL) = (withdrawn_by_user_id IS NULL) AND (withdrawn_at IS NULL) = (withdrawal_reason IS NULL)", name: "ck_home_visits_withdrawn"
    t.check_constraint "outcome = 1 OR NOT has_reason", name: "ck_home_visits_outcome_reason"
    t.check_constraint "(origin)::text = ANY (ARRAY['dashboard'::character varying::text, 'field_app'::character varying::text]) AND ((origin)::text = 'field_app'::text) = (field_device_id IS NOT NULL)", name: "ck_home_visits_origin"
    t.check_constraint "(property_type)::text <> ALL (ARRAY['2'::character varying::text, '3'::character varying::text, '4'::character varying::text, '5'::character varying::text, '6'::character varying::text, '12'::character varying::text, '13'::character varying::text]) OR patient_id IS NULL AND family_id IS NULL", name: "ck_home_visits_non_residential"
    t.check_constraint "(subject)::text = ANY (ARRAY['resident'::character varying::text, 'family_responsible'::character varying::text, 'none'::character varying::text]) AND ((subject)::text = 'none'::text) = (patient_id IS NULL)", name: "ck_home_visits_subject"
    t.check_constraint "outcome = ANY (ARRAY[1, 2, 3]) AND shift = ANY (ARRAY[1, 2, 3]) AND (property_type)::text = ANY (ARRAY['1'::character varying::text, '2'::character varying::text, '3'::character varying::text, '4'::character varying::text, '5'::character varying::text, '6'::character varying::text, '7'::character varying::text, '8'::character varying::text, '9'::character varying::text, '10'::character varying::text, '11'::character varying::text, '12'::character varying::text, '13'::character varying::text, '99'::character varying::text])", name: "ck_home_visits_values"
  end

  create_table "household_vector_profiles", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "city_block_id"
    t.datetime "created_at", null: false
    t.uuid "household_id", null: false
    t.uuid "last_inspection_id"
    t.string "last_situation"
    t.date "last_worked_on"
    t.date "risk_assessed_on"
    t.string "risk_class"
    t.datetime "updated_at", null: false
    t.uuid "updated_by_user_id"
    t.integer "version", default: 1, null: false
    t.index ["city_block_id"], name: "idx_household_vector_profiles_block"
    t.index ["household_id"], name: "idx_household_vector_profiles_household", unique: true
    t.check_constraint "last_situation IS NULL OR (last_situation)::text = ANY (ARRAY['worked'::character varying::text, 'closed'::character varying::text, 'refused'::character varying::text, 'vacant'::character varying::text])", name: "ck_household_vector_profiles_last_situation"
    t.check_constraint "(risk_assessed_on IS NULL) = (risk_class IS NULL)", name: "ck_household_vector_profiles_risk"
    t.check_constraint "risk_class IS NULL OR (risk_class)::text = ANY (ARRAY['green'::character varying::text, 'yellow'::character varying::text, 'red'::character varying::text, 'gray'::character varying::text, 'purple'::character varying::text])", name: "ck_household_vector_profiles_risk_class"
    t.check_constraint "version >= 1", name: "ck_household_vector_profiles_version"
  end

  create_table "household_versions", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.text "address", null: false
    t.text "contact_phone"
    t.datetime "created_at", null: false
    t.text "families_snapshot", null: false
    t.uuid "household_id", null: false
    t.text "living_conditions", null: false
    t.text "location"
    t.uuid "micro_area_id", null: false
    t.uuid "neighborhood_id"
    t.string "origin", null: false
    t.string "property_type", null: false
    t.text "refused", null: false
    t.uuid "saved_by_professional_id", null: false
    t.uuid "saved_by_user_id", null: false
    t.string "saved_cbo", limit: 6, null: false
    t.string "status", null: false
    t.uuid "team_id", null: false
    t.integer "version", null: false
    t.index ["household_id", "version"], name: "idx_household_versions_household_version", unique: true
    t.check_constraint "property_type::text = ANY (ARRAY['1'::text, '2'::text, '3'::text, '4'::text, '5'::text, '6'::text, '7'::text, '8'::text, '9'::text, '10'::text, '11'::text, '12'::text, '13'::text, '99'::text]) AND status::text = ANY (ARRAY['active'::text, 'inactive'::text]) AND origin::text = 'save'::text AND version >= 1", name: "ck_household_versions_values"
  end

  create_table "households", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.uuid "micro_area_id", null: false
    t.datetime "registered_at", null: false
    t.uuid "registered_by_user_id", null: false
    t.string "status", default: "active", null: false
    t.datetime "updated_at", null: false
    t.integer "version", null: false
    t.index ["micro_area_id", "id"], name: "idx_households_micro_area"
    t.check_constraint "status::text = ANY (ARRAY['active'::text, 'inactive'::text]) AND version >= 1", name: "ck_households_values"
  end

  create_table "identities", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "provider", null: false
    t.string "provider_uid", null: false
    t.datetime "updated_at", null: false
    t.uuid "user_id", null: false
    t.index ["provider", "provider_uid"], name: "index_identities_on_provider_and_provider_uid", unique: true
    t.index ["user_id"], name: "index_identities_on_user_id"
  end

  create_table "immunizations", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.timestamptz "applied_at", null: false
    t.string "calendar_version", limit: 20, null: false
    t.uuid "campaign_id"
    t.text "cancel_reason"
    t.datetime "cancelled_at"
    t.uuid "cancelled_by_user_id"
    t.string "care_group", limit: 10
    t.datetime "created_at", null: false
    t.string "dose_code", limit: 10, null: false
    t.uuid "health_unit_id", null: false
    t.string "immunobiological_code", limit: 10, null: false
    t.text "lot_number_text"
    t.text "manufacturer_text"
    t.string "maternal_condition", limit: 10
    t.text "override_reason"
    t.uuid "patient_id", null: false
    t.text "place_text"
    t.uuid "replaces_id"
    t.string "route", limit: 10
    t.string "site", limit: 10
    t.uuid "stock_lot_id"
    t.string "strategy", limit: 10, null: false
    t.boolean "transcription", default: false, null: false
    t.string "vaccinator_cbo", limit: 6, null: false
    t.uuid "vaccinator_user_id", null: false
    t.uuid "vaccine_room_id"
    t.uuid "vial_opening_id"
    t.index ["campaign_id"], name: "idx_immunizations_campaign"
    t.index ["immunobiological_code", "applied_at"], name: "idx_immunizations_immunobiological"
    t.index ["patient_id", "applied_at"], name: "idx_immunizations_patient"
    t.index ["replaces_id"], name: "idx_immunizations_replaces", unique: true
    t.index ["stock_lot_id"], name: "idx_immunizations_lot"
    t.index ["vaccine_room_id", "applied_at"], name: "idx_immunizations_room"
    t.index ["vial_opening_id"], name: "idx_immunizations_vial"
    t.check_constraint "(cancelled_at IS NULL) = (cancelled_by_user_id IS NULL) AND (cancelled_at IS NULL) = (cancel_reason IS NULL)", name: "ck_immunizations_cancel"
    t.check_constraint "replaces_id IS NULL OR replaces_id <> id", name: "ck_immunizations_replaces"
    t.check_constraint "transcription = (stock_lot_id IS NULL) AND (transcription OR (vaccine_room_id IS NOT NULL AND care_group IS NOT NULL AND route IS NOT NULL AND site IS NOT NULL)) AND (vial_opening_id IS NULL OR stock_lot_id IS NOT NULL) AND (transcription OR (lot_number_text IS NULL AND manufacturer_text IS NULL AND place_text IS NULL))", name: "ck_immunizations_transcription"
    t.check_constraint "vaccinator_cbo::text ~ '^[0-9]{6}$'::text", name: "ck_immunizations_cbo"
  end

  create_table "inbound_messages", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "from", null: false
    t.string "kind", null: false
    t.string "message_id", null: false
    t.timestamptz "processed_at"
    t.text "raw"
    t.datetime "updated_at", null: false
    t.index ["created_at"], name: "idx_inbound_messages_unprocessed", where: "(processed_at IS NULL)"
    t.index ["created_at"], name: "index_inbound_messages_on_created_at"
    t.index ["from"], name: "index_inbound_messages_on_from"
    t.index ["message_id"], name: "index_inbound_messages_on_message_id", unique: true
  end

  create_table "individual_registration_versions", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.text "death_certificate"
    t.date "death_on"
    t.string "exit_reason"
    t.date "exited_on"
    t.uuid "family_id"
    t.text "health_conditions"
    t.uuid "household_id"
    t.text "identification", null: false
    t.text "identity", null: false
    t.boolean "is_responsible", null: false
    t.uuid "micro_area_id"
    t.string "origin", null: false
    t.uuid "patient_id", null: false
    t.text "refused", null: false
    t.uuid "registration_id", null: false
    t.uuid "saved_by_professional_id", null: false
    t.uuid "saved_by_user_id", null: false
    t.string "saved_cbo", limit: 6, null: false
    t.text "sociodemographic"
    t.text "street_situation"
    t.uuid "team_id", null: false
    t.integer "version", null: false
    t.index ["patient_id"], name: "index_individual_registration_versions_on_patient_id"
    t.index ["registration_id", "version"], name: "idx_individual_registration_versions_version", unique: true
    t.check_constraint "version >= 1 AND origin::text = ANY (ARRAY['save'::text, 'identity_refresh'::text, 'exit'::text]) AND ((origin::text = 'exit'::text) = (exit_reason IS NOT NULL)) AND (exit_reason IS NULL OR exit_reason::text = ANY (ARRAY['moved'::text, 'death'::text])) AND ((exit_reason IS NULL) = (exited_on IS NULL)) AND ((exit_reason IS NOT NULL AND exit_reason::text = 'death'::text) = (death_on IS NOT NULL)) AND (death_certificate IS NULL OR death_on IS NOT NULL)", name: "ck_individual_registration_versions_values"
  end

  create_table "individual_registrations", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.text "death_certificate"
    t.date "death_on"
    t.string "exit_reason"
    t.date "exited_on"
    t.uuid "family_id"
    t.uuid "household_id"
    t.datetime "identity_changed_at"
    t.boolean "is_responsible", default: false, null: false
    t.uuid "micro_area_id"
    t.uuid "patient_id", null: false
    t.text "refused", null: false
    t.datetime "registered_at", null: false
    t.uuid "registered_by_user_id", null: false
    t.uuid "team_id", null: false
    t.datetime "updated_at", null: false
    t.integer "version", null: false
    t.index ["patient_id"], name: "idx_individual_registrations_deaths", where: "((exit_reason)::text = 'death'::text)"
    t.index ["household_id"], name: "idx_individual_registrations_household"
    t.index ["micro_area_id"], name: "idx_individual_registrations_micro_area"
    t.index ["patient_id"], name: "idx_individual_registrations_one_active", unique: true, where: "(exit_reason IS NULL)"
    t.index ["patient_id"], name: "idx_individual_registrations_patient"
    t.index ["team_id", "registered_at"], name: "idx_individual_registrations_team"
    t.check_constraint "version >= 1 AND (household_id IS NULL OR micro_area_id IS NOT NULL) AND (exit_reason IS NULL OR exit_reason::text = ANY (ARRAY['moved'::text, 'death'::text])) AND ((exit_reason IS NULL) = (exited_on IS NULL)) AND ((exit_reason IS NOT NULL AND exit_reason::text = 'death'::text) = (death_on IS NOT NULL)) AND (death_certificate IS NULL OR death_on IS NOT NULL)", name: "ck_individual_registrations_values"
  end

  create_table "integration_credentials", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "environment", default: "production", null: false
    t.string "kind", null: false
    t.datetime "last_check_at"
    t.string "last_check_message", limit: 200
    t.string "last_check_status"
    t.text "secret", null: false
    t.datetime "set_at", null: false
    t.uuid "set_by_user_id", null: false
    t.datetime "updated_at", null: false
    t.index ["kind", "environment"], name: "idx_integration_credentials_kind_environment", unique: true
    t.index ["set_by_user_id"], name: "index_integration_credentials_on_set_by_user_id"
    t.check_constraint "environment::text = ANY (ARRAY['homologation'::text, 'production'::text])", name: "ck_integration_credentials_environment"
    t.check_constraint "kind::text = 'bnafar'::text OR environment::text = 'production'::text", name: "ck_integration_credentials_environment_kind"
    t.check_constraint "kind::text = ANY (ARRAY['ledi'::text, 'cadsus'::text, 'rnds'::text, 'bnafar'::text, 'rnds_regulation'::text])", name: "ck_integration_credentials_kind"
    t.check_constraint "last_check_status IS NULL OR last_check_status::text = ANY (ARRAY['ok', 'unauthorized', 'unreachable', 'error']::text[])", name: "ck_integration_credentials_status"
  end

  create_table "invitations", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "accepted_at"
    t.datetime "created_at", null: false
    t.string "email", null: false
    t.uuid "exam_provider_id"
    t.datetime "expires_at", null: false
    t.uuid "invited_by_id"
    t.string "role", null: false
    t.string "token", null: false
    t.datetime "updated_at", null: false
    t.index ["exam_provider_id"], name: "index_invitations_on_exam_provider_id"
    t.index ["invited_by_id"], name: "index_invitations_on_invited_by_id"
    t.index ["token"], name: "index_invitations_on_token", unique: true
  end

  create_table "lab_critical_notices", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "channel", null: false
    t.datetime "created_at", null: false
    t.uuid "lab_result_id", null: false
    t.datetime "notified_at", null: false
    t.text "notified_person", null: false
    t.string "notified_role", limit: 60, null: false
    t.uuid "recorded_by_user_id", null: false
    t.index ["lab_result_id"], name: "index_lab_critical_notices_on_lab_result_id", unique: true
    t.check_constraint "channel::text = ANY (ARRAY['telefone'::text, 'presencial'::text, 'sistema'::text])", name: "ck_lab_critical_notices_channel"
  end

  create_table "lab_eqa_annual_reports", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.uuid "exam_provider_id", null: false
    t.uuid "file_id", null: false
    t.string "program", limit: 60, null: false
    t.uuid "recorded_by_user_id", null: false
    t.integer "year", null: false
    t.index ["exam_provider_id", "program", "year"], name: "idx_lab_eqa_annual_reports_year", unique: true
    t.index ["file_id"], name: "index_lab_eqa_annual_reports_on_file_id", unique: true
    t.check_constraint "year >= 2000 AND year <= 2100", name: "ck_lab_eqa_annual_reports_year"
  end

  create_table "lab_eqa_rounds", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.uuid "exam_provider_id", null: false
    t.jsonb "items", null: false
    t.string "program", limit: 60, null: false
    t.uuid "recorded_by_user_id", null: false
    t.string "round_code", limit: 40, null: false
    t.date "round_date", null: false
    t.index ["exam_provider_id", "program", "round_code"], name: "idx_lab_eqa_rounds_code", unique: true
    t.index ["exam_provider_id", "round_date"], name: "idx_lab_eqa_rounds_date"
    t.check_constraint "jsonb_typeof(items) = 'array'::text AND jsonb_array_length(items) BETWEEN 1 AND 60", name: "ck_lab_eqa_rounds_items"
  end

  create_table "lab_exam_versions", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "analysis_method", limit: 160, null: false
    t.jsonb "analytes", null: false
    t.string "container", limit: 60, null: false
    t.datetime "created_at", null: false
    t.uuid "created_by_user_id", null: false
    t.string "instrument_test_code", limit: 30
    t.uuid "lab_exam_id", null: false
    t.string "material", limit: 60, null: false
    t.integer "version", null: false
    t.uuid "lab_instrument_id"
    t.index ["lab_exam_id", "version"], name: "idx_lab_exam_versions_number", unique: true
    t.index ["lab_instrument_id"], name: "index_lab_exam_versions_on_lab_instrument_id"
    t.check_constraint "instrument_test_code IS NULL OR instrument_test_code::text ~ '^[A-Za-z0-9._-]{1,30}$'::text", name: "ck_lab_exam_versions_instrument"
    t.check_constraint "jsonb_typeof(analytes) = 'array'::text AND (jsonb_array_length(analytes) BETWEEN 1 AND 60)", name: "ck_lab_exam_versions_analytes"
    t.check_constraint "version >= 1", name: "ck_lab_exam_versions_version"
  end

  create_table "lab_exams", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.boolean "active", default: true, null: false
    t.string "bench", limit: 60
    t.datetime "created_at", null: false
    t.uuid "current_version_id"
    t.integer "delivery_days", null: false
    t.uuid "exam_provider_id", null: false
    t.uuid "lab_exam_template_id"
    t.string "name", limit: 120, null: false
    t.string "sector", null: false
    t.string "sigtap_code", limit: 10, null: false
    t.datetime "updated_at", null: false
    t.index ["exam_provider_id", "sigtap_code"], name: "idx_lab_exams_provider_sigtap", unique: true
    t.check_constraint "delivery_days >= 1 AND delivery_days <= 90", name: "ck_lab_exams_delivery_days"
    t.check_constraint "sector::text = ANY (ARRAY['biochemistry'::text, 'hematology'::text, 'immunology'::text, 'urinalysis'::text, 'parasitology'::text, 'microbiology'::text])", name: "ck_lab_exams_sector"
    t.check_constraint "sigtap_code::text ~ '^02[0-9]{8}$'::text", name: "ck_lab_exams_sigtap"
  end

  create_table "lab_hl7_receipts", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "control_id", limit: 64, null: false
    t.datetime "created_at", null: false
    t.uuid "lab_middleware_token_id", null: false
    t.string "message_type", limit: 20, null: false
    t.text "raw"
    t.index ["lab_middleware_token_id", "control_id"], name: "idx_lab_hl7_receipts_control", unique: true
  end

  create_table "lab_instruments", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.boolean "active", default: true, null: false
    t.datetime "created_at", null: false
    t.uuid "exam_provider_id", null: false
    t.string "hl7_equipment_id", limit: 50
    t.string "manufacturer", limit: 80
    t.string "model", limit: 80
    t.string "name", limit: 80, null: false
    t.string "sector", null: false
    t.string "serial_number", limit: 60
    t.datetime "updated_at", null: false
    t.index "exam_provider_id, lower((name)::text)", name: "idx_lab_instruments_name", unique: true
    t.index "exam_provider_id, upper((hl7_equipment_id)::text)", name: "idx_lab_instruments_hl7", unique: true, where: "(hl7_equipment_id IS NOT NULL)"
    t.check_constraint "hl7_equipment_id IS NULL OR hl7_equipment_id::text ~ '^[A-Za-z0-9._-]{1,50}$'::text", name: "ck_lab_instruments_hl7"
    t.check_constraint "sector::text = ANY (ARRAY['biochemistry'::text, 'hematology'::text, 'immunology'::text, 'urinalysis'::text, 'parasitology'::text, 'microbiology'::text])", name: "ck_lab_instruments_sector"
  end

  create_table "lab_middleware_tokens", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.uuid "created_by_user_id"
    t.uuid "exam_provider_id", null: false
    t.datetime "revoked_at"
    t.boolean "simulated", default: false, null: false
    t.string "token_digest", limit: 64, null: false
    t.index ["exam_provider_id"], name: "idx_lab_middleware_tokens_active", unique: true, where: "(revoked_at IS NULL)"
    t.index ["token_digest"], name: "index_lab_middleware_tokens_on_token_digest", unique: true
  end

  create_table "lab_qc_blocks", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "analyte_key", limit: 40, null: false
    t.datetime "closed_at"
    t.uuid "closed_by_run_id"
    t.uuid "closed_by_user_id"
    t.text "corrective_action"
    t.datetime "corrective_action_at"
    t.uuid "corrective_action_by_user_id"
    t.datetime "created_at", null: false
    t.uuid "lab_instrument_id", null: false
    t.datetime "opened_at", null: false
    t.uuid "opened_by_run_id", null: false
    t.datetime "updated_at", null: false
    t.index ["lab_instrument_id", "analyte_key"], name: "idx_lab_qc_blocks_active", unique: true, where: "(closed_at IS NULL)"
    t.index ["lab_instrument_id", "opened_at"], name: "idx_lab_qc_blocks_instrument"
    t.check_constraint "(corrective_action IS NULL) = (corrective_action_at IS NULL)", name: "ck_lab_qc_blocks_action"
    t.check_constraint "closed_at IS NULL OR corrective_action IS NOT NULL AND closed_by_run_id IS NOT NULL", name: "ck_lab_qc_blocks_closed"
  end

  create_table "lab_qc_exceptions", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.datetime "granted_at", null: false
    t.uuid "granted_by_user_id", null: false
    t.text "justification", null: false
    t.uuid "lab_qc_block_id", null: false
    t.uuid "lab_requisition_item_id", null: false
    t.index ["lab_qc_block_id", "lab_requisition_item_id"], name: "idx_lab_qc_exceptions_pair", unique: true
    t.index ["lab_requisition_item_id"], name: "index_lab_qc_exceptions_on_lab_requisition_item_id"
  end

  create_table "lab_qc_lot_barcodes", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "barcode", limit: 30, null: false
    t.datetime "created_at", null: false
    t.uuid "lab_qc_lot_id", null: false
    t.string "level", limit: 40, null: false
    t.index "lower((barcode)::text)", name: "idx_lab_qc_lot_barcodes_barcode_ci", unique: true
    t.index ["lab_qc_lot_id", "level"], name: "idx_lab_qc_lot_barcodes_level", unique: true
    t.check_constraint "barcode::text ~ '^[A-Za-z0-9._-]{3,30}$'::text AND barcode::text !~ '^[0-9]{10}$'::text", name: "ck_lab_qc_lot_barcodes_barcode"
  end

  create_table "lab_qc_lots", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.date "closed_on"
    t.datetime "created_at", null: false
    t.uuid "created_by_user_id"
    t.date "expires_on", null: false
    t.uuid "lab_qc_material_id", null: false
    t.string "lot_number", limit: 40, null: false
    t.date "opened_on", null: false
    t.string "status", default: "in_use", null: false
    t.datetime "updated_at", null: false
    t.index ["lab_qc_material_id", "lot_number"], name: "idx_lab_qc_lots_number", unique: true
    t.check_constraint "(status::text = 'closed'::text) = (closed_on IS NOT NULL)", name: "ck_lab_qc_lots_closed"
    t.check_constraint "status::text = ANY (ARRAY['in_use'::text, 'closed'::text])", name: "ck_lab_qc_lots_status"
  end

  create_table "lab_qc_materials", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.boolean "active", default: true, null: false
    t.jsonb "analytes", null: false
    t.datetime "created_at", null: false
    t.uuid "exam_provider_id", null: false
    t.jsonb "levels", null: false
    t.string "manufacturer", limit: 80
    t.string "name", limit: 80, null: false
    t.datetime "updated_at", null: false
    t.index ["exam_provider_id"], name: "index_lab_qc_materials_on_exam_provider_id"
    t.check_constraint "jsonb_typeof(analytes) = 'array'::text AND jsonb_array_length(analytes) BETWEEN 1 AND 60", name: "ck_lab_qc_materials_analytes"
    t.check_constraint "jsonb_typeof(levels) = 'array'::text AND jsonb_array_length(levels) BETWEEN 1 AND 6", name: "ck_lab_qc_materials_levels"
  end

  create_table "lab_qc_review_items", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.datetime "decided_at"
    t.uuid "decided_by_user_id"
    t.string "decision", default: "pending", null: false
    t.uuid "lab_qc_block_id", null: false
    t.uuid "lab_requisition_item_id", null: false
    t.text "note"
    t.datetime "updated_at", null: false
    t.index ["decision"], name: "idx_lab_qc_review_items_pending", where: "((decision)::text = 'pending'::text)"
    t.index ["lab_qc_block_id", "lab_requisition_item_id"], name: "idx_lab_qc_review_items_pair", unique: true
    t.index ["lab_requisition_item_id"], name: "index_lab_qc_review_items_on_lab_requisition_item_id"
    t.check_constraint "(decision::text = 'pending'::text) = (decided_at IS NULL)", name: "ck_lab_qc_review_items_decided"
    t.check_constraint "decision::text = ANY (ARRAY['pending'::text, 'kept'::text, 'rectify'::text])", name: "ck_lab_qc_review_items_decision"
  end

  create_table "lab_qc_rules", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "analyte_key", limit: 40, null: false
    t.uuid "changed_by_user_id", null: false
    t.datetime "created_at", null: false
    t.text "justification"
    t.uuid "lab_instrument_id", null: false
    t.jsonb "rules", null: false
    t.index ["lab_instrument_id", "analyte_key", "created_at"], name: "idx_lab_qc_rules_pair"
    t.check_constraint "jsonb_typeof(rules) = 'object'::text", name: "ck_lab_qc_rules_rules"
  end

  create_table "lab_qc_runs", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.datetime "evaluated_at"
    t.uuid "lab_instrument_id", null: false
    t.uuid "opened_by_user_id"
    t.string "sector", null: false
    t.datetime "started_at", null: false
    t.string "status", default: "open", null: false
    t.datetime "updated_at", null: false
    t.index ["lab_instrument_id", "started_at"], name: "idx_lab_qc_runs_instrument"
    t.check_constraint "status::text = 'open'::text OR evaluated_at IS NOT NULL", name: "ck_lab_qc_runs_evaluated"
    t.check_constraint "status::text = ANY (ARRAY['open'::text, 'approved'::text, 'warning'::text, 'rejected'::text])", name: "ck_lab_qc_runs_status"
  end

  create_table "lab_qc_targets", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "accepted_at", null: false
    t.uuid "accepted_by_user_id", null: false
    t.string "analyte_key", limit: 40, null: false
    t.integer "based_on_runs"
    t.datetime "created_at", null: false
    t.uuid "lab_instrument_id", null: false
    t.uuid "lab_qc_lot_id", null: false
    t.string "level", limit: 40, null: false
    t.decimal "mean", precision: 14, scale: 4, null: false
    t.text "reason"
    t.decimal "sd", precision: 14, scale: 4, null: false
    t.string "source", null: false
    t.integer "version", null: false
    t.index ["lab_instrument_id"], name: "index_lab_qc_targets_on_lab_instrument_id"
    t.index ["lab_qc_lot_id", "level", "analyte_key", "lab_instrument_id", "version"], name: "idx_lab_qc_targets_version", unique: true
    t.check_constraint "(source::text = 'laboratory'::text) = (based_on_runs IS NOT NULL)", name: "ck_lab_qc_targets_runs"
    t.check_constraint "sd > 0::numeric AND version >= 1", name: "ck_lab_qc_targets_numbers"
    t.check_constraint "source::text = ANY (ARRAY['package_insert'::text, 'laboratory'::text])", name: "ck_lab_qc_targets_source"
  end

  create_table "lab_qc_values", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "analyte_key", limit: 40, null: false
    t.datetime "created_at", null: false
    t.datetime "entered_at", null: false
    t.uuid "entered_by_user_id"
    t.uuid "lab_hl7_receipt_id"
    t.uuid "lab_qc_lot_id", null: false
    t.uuid "lab_qc_run_id", null: false
    t.uuid "lab_qc_target_id", null: false
    t.string "level", limit: 40, null: false
    t.string "outcome", null: false
    t.uuid "reagent_lot_id"
    t.jsonb "rules_fired", default: [], null: false
    t.string "source", null: false
    t.decimal "value", precision: 14, scale: 4, null: false
    t.decimal "z_score", precision: 8, scale: 3, null: false
    t.index ["lab_hl7_receipt_id"], name: "index_lab_qc_values_on_lab_hl7_receipt_id"
    t.index ["lab_qc_lot_id", "level", "analyte_key", "entered_at"], name: "idx_lab_qc_values_series"
    t.index ["lab_qc_run_id"], name: "index_lab_qc_values_on_lab_qc_run_id"
    t.index ["reagent_lot_id"], name: "index_lab_qc_values_on_reagent_lot_id"
    t.check_constraint "entered_by_user_id IS NOT NULL OR lab_hl7_receipt_id IS NOT NULL", name: "ck_lab_qc_values_actor"
    t.check_constraint "jsonb_typeof(rules_fired) = 'array'::text", name: "ck_lab_qc_values_rules"
    t.check_constraint "outcome::text = ANY (ARRAY['ok'::text, 'warning'::text, 'reject'::text])", name: "ck_lab_qc_values_outcome"
    t.check_constraint "source::text = 'typed'::text OR lab_hl7_receipt_id IS NOT NULL", name: "ck_lab_qc_values_hl7"
    t.check_constraint "source::text = ANY (ARRAY['typed'::text, 'hl7'::text])", name: "ck_lab_qc_values_source"
  end

  create_table "lab_rejection_reasons", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.boolean "active", default: true, null: false
    t.datetime "created_at", null: false
    t.uuid "exam_provider_id", null: false
    t.string "name", limit: 80, null: false
    t.datetime "updated_at", null: false
    t.index "exam_provider_id, lower((name)::text)", name: "idx_lab_rejection_reasons_name", unique: true
  end

  create_table "lab_releasers", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.uuid "created_by_user_id"
    t.datetime "ended_at"
    t.uuid "ended_by_user_id"
    t.uuid "exam_provider_id", null: false
    t.boolean "technical_deputy", default: false, null: false
    t.boolean "technical_lead", default: false, null: false
    t.datetime "updated_at", null: false
    t.uuid "user_id", null: false
    t.index ["exam_provider_id"], name: "idx_lab_releasers_deputy", unique: true, where: "((ended_at IS NULL) AND technical_deputy)"
    t.index ["exam_provider_id"], name: "idx_lab_releasers_lead", unique: true, where: "((ended_at IS NULL) AND technical_lead)"
    t.index ["user_id", "exam_provider_id"], name: "idx_lab_releasers_active", unique: true, where: "(ended_at IS NULL)"
    t.check_constraint "NOT (technical_lead AND technical_deputy)", name: "ck_lab_releasers_marks"
  end

  create_table "lab_report_items", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.uuid "lab_report_id", null: false
    t.uuid "lab_requisition_item_id", null: false
    t.index ["lab_report_id", "lab_requisition_item_id"], name: "idx_lab_report_items_pair", unique: true
    t.index ["lab_requisition_item_id"], name: "index_lab_report_items_on_lab_requisition_item_id"
  end

  create_table "lab_reports", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.text "content", null: false
    t.string "content_sha256", limit: 64, null: false
    t.datetime "created_at", null: false
    t.uuid "exam_provider_id", null: false
    t.uuid "lab_requisition_id", null: false
    t.boolean "partial", default: false, null: false
    t.uuid "pdf_file_id"
    t.string "pdf_sha256", limit: 64
    t.text "rectification_contacts"
    t.text "rectification_reason"
    t.datetime "released_at"
    t.uuid "released_by_user_id", null: false
    t.uuid "replaces_report_id"
    t.string "short_code", limit: 10, null: false
    t.string "signature_kind", null: false
    t.string "status", null: false
    t.datetime "updated_at", null: false
    t.string "verification_token", limit: 22, null: false
    t.integer "version", null: false
    t.index ["exam_provider_id", "released_at"], name: "idx_lab_reports_provider_released"
    t.index ["lab_requisition_id", "version"], name: "idx_lab_reports_version", unique: true
    t.index ["pdf_file_id"], name: "index_lab_reports_on_pdf_file_id", unique: true
    t.index ["replaces_report_id"], name: "idx_lab_reports_replaces", unique: true, where: "((status)::text <> 'withdrawn'::text)"
    t.index ["short_code"], name: "index_lab_reports_on_short_code", unique: true
    t.index ["verification_token"], name: "index_lab_reports_on_verification_token", unique: true
    t.check_constraint "(replaces_report_id IS NULL) = (rectification_reason IS NULL)", name: "ck_lab_reports_rectification"
    t.check_constraint "(status::text = ANY (ARRAY['pending_signature'::text, 'withdrawn'::text])) OR released_at IS NOT NULL AND pdf_file_id IS NOT NULL AND pdf_sha256 IS NOT NULL", name: "ck_lab_reports_released"
    t.check_constraint "short_code::text ~ '^[23456789ABCDEFGHJKMNPQRSTUVWXYZ]{10}$'::text", name: "ck_lab_reports_short_code"
    t.check_constraint "signature_kind::text = ANY (ARRAY['icp'::text, 'advanced'::text])", name: "ck_lab_reports_signature"
    t.check_constraint "status::text = ANY (ARRAY['pending_signature'::text, 'released'::text, 'rectified'::text, 'withdrawn'::text])", name: "ck_lab_reports_status"
    t.check_constraint "verification_token::text ~ '^[A-Za-z0-9_-]{22}$'::text", name: "ck_lab_reports_token"
  end

  create_table "lab_requisition_items", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.uuid "exam_order_id", null: false
    t.uuid "lab_exam_version_id", null: false
    t.uuid "lab_requisition_id", null: false
    t.uuid "lab_sample_id", null: false
    t.string "status", default: "pending", null: false
    t.datetime "updated_at", null: false
    t.index ["exam_order_id"], name: "index_lab_requisition_items_on_exam_order_id", unique: true
    t.index ["lab_requisition_id"], name: "index_lab_requisition_items_on_lab_requisition_id"
    t.index ["lab_sample_id"], name: "index_lab_requisition_items_on_lab_sample_id"
    t.check_constraint "status::text = ANY (ARRAY['pending'::text, 'typed'::text, 'released'::text, 'cancelled'::text])", name: "ck_lab_requisition_items_status"
  end

  create_table "lab_requisitions", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "biological_sex", null: false
    t.text "clinical_info"
    t.string "collection_place", null: false
    t.datetime "created_at", null: false
    t.datetime "delivered_at"
    t.uuid "delivered_by_user_id"
    t.text "delivered_to"
    t.uuid "exam_provider_id", null: false
    t.date "expected_delivery_on", null: false
    t.text "mother_name", null: false
    t.string "number", limit: 8, null: false
    t.uuid "opened_by_user_id", null: false
    t.uuid "origin_unit_id", null: false
    t.uuid "patient_id", null: false
    t.string "status", default: "open", null: false
    t.datetime "updated_at", null: false
    t.boolean "urgent", default: false, null: false
    t.index ["exam_provider_id", "status", "created_at"], name: "idx_lab_requisitions_provider_status"
    t.index ["number"], name: "index_lab_requisitions_on_number", unique: true
    t.index ["origin_unit_id", "created_at"], name: "idx_lab_requisitions_origin"
    t.index ["patient_id", "created_at"], name: "idx_lab_requisitions_patient"
    t.check_constraint "(status::text = 'delivered'::text) = (delivered_at IS NOT NULL AND delivered_to IS NOT NULL)", name: "ck_lab_requisitions_delivery"
    t.check_constraint "biological_sex::text = ANY (ARRAY['male'::text, 'female'::text])", name: "ck_lab_requisitions_sex"
    t.check_constraint "collection_place::text = ANY (ARRAY['ubs'::text, 'lab'::text])", name: "ck_lab_requisitions_place"
    t.check_constraint "number::text ~ '^[0-9]{8}$'::text", name: "ck_lab_requisitions_number"
    t.check_constraint "status::text = ANY (ARRAY['open'::text, 'in_analysis'::text, 'typed'::text, 'released'::text, 'delivered'::text])", name: "ck_lab_requisitions_status"
  end

  create_table "lab_results", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "analyte_key", limit: 40, null: false
    t.boolean "chosen", default: false, null: false
    t.uuid "chosen_from_id"
    t.datetime "created_at", null: false
    t.datetime "entered_at", null: false
    t.uuid "entered_by_user_id"
    t.string "flag", null: false
    t.uuid "lab_hl7_receipt_id"
    t.uuid "lab_requisition_item_id", null: false
    t.string "source", null: false
    t.string "unit", limit: 30
    t.text "value", null: false
    t.uuid "reagent_lot_id"
    t.index ["lab_hl7_receipt_id"], name: "index_lab_results_on_lab_hl7_receipt_id"
    t.index ["lab_requisition_item_id"], name: "idx_lab_results_critical", where: "flag::text = ANY (ARRAY['critical_low'::text, 'critical_high'::text])"
    t.index ["lab_requisition_item_id", "analyte_key", "created_at"], name: "idx_lab_results_item_analyte"
    t.index ["reagent_lot_id"], name: "index_lab_results_on_reagent_lot_id"
    t.check_constraint "chosen = (chosen_from_id IS NOT NULL)", name: "ck_lab_results_choice"
    t.check_constraint "entered_by_user_id IS NOT NULL OR lab_hl7_receipt_id IS NOT NULL", name: "ck_lab_results_actor"
    t.check_constraint "flag::text = ANY (ARRAY['normal'::text, 'low'::text, 'high'::text, 'critical_low'::text, 'critical_high'::text])", name: "ck_lab_results_flag"
    t.check_constraint "source::text = 'typed'::text OR lab_hl7_receipt_id IS NOT NULL", name: "ck_lab_results_hl7"
    t.check_constraint "source::text = ANY (ARRAY['typed'::text, 'hl7'::text])", name: "ck_lab_results_source"
  end

  create_table "lab_samples", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "barcode", limit: 10, null: false
    t.datetime "collected_at"
    t.uuid "collected_by_user_id"
    t.string "container", limit: 60, null: false
    t.datetime "created_at", null: false
    t.uuid "lab_rejection_reason_id"
    t.uuid "lab_requisition_id", null: false
    t.uuid "lab_shipment_id"
    t.string "material", limit: 60, null: false
    t.datetime "received_at"
    t.uuid "received_by_user_id"
    t.uuid "recollection_of_id"
    t.string "restriction_note", limit: 300
    t.string "status", default: "awaiting", null: false
    t.datetime "updated_at", null: false
    t.index ["barcode"], name: "index_lab_samples_on_barcode", unique: true
    t.index ["lab_requisition_id"], name: "index_lab_samples_on_lab_requisition_id"
    t.index ["lab_shipment_id"], name: "index_lab_samples_on_lab_shipment_id"
    t.index ["recollection_of_id"], name: "index_lab_samples_on_recollection_of_id", unique: true
    t.index ["status", "received_at"], name: "idx_lab_samples_status_received"
    t.check_constraint "(status::text <> ALL (ARRAY['received'::text, 'rejected'::text, 'accepted_with_restriction'::text])) OR received_at IS NOT NULL", name: "ck_lab_samples_received"
    t.check_constraint "(status::text = 'accepted_with_restriction'::text) = (restriction_note IS NOT NULL)", name: "ck_lab_samples_restriction"
    t.check_constraint "(status::text = 'rejected'::text) = (lab_rejection_reason_id IS NOT NULL)", name: "ck_lab_samples_rejection"
    t.check_constraint "barcode::text ~ '^[0-9]{10}$'::text", name: "ck_lab_samples_barcode"
    t.check_constraint "status::text = 'awaiting'::text OR collected_at IS NOT NULL", name: "ck_lab_samples_collected"
    t.check_constraint "status::text = ANY (ARRAY['awaiting'::text, 'in_transit'::text, 'received'::text, 'rejected'::text, 'accepted_with_restriction'::text, 'not_received'::text])", name: "ck_lab_samples_status"
  end

  create_table "lab_shipments", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.uuid "created_by_user_id", null: false
    t.uuid "exam_provider_id", null: false
    t.uuid "origin_unit_id", null: false
    t.datetime "received_at"
    t.uuid "received_by_user_id"
    t.datetime "sent_at"
    t.uuid "sent_by_user_id"
    t.string "status", default: "open", null: false
    t.decimal "temperature_celsius", precision: 4, scale: 1, null: false
    t.datetime "updated_at", null: false
    t.index ["exam_provider_id", "status"], name: "idx_lab_shipments_provider_status"
    t.index ["origin_unit_id", "status"], name: "idx_lab_shipments_origin_status"
    t.check_constraint "status::text = ANY (ARRAY['open'::text, 'sent'::text, 'received'::text])", name: "ck_lab_shipments_status"
    t.check_constraint "temperature_celsius >= '-30'::integer::numeric AND temperature_celsius <= 60::numeric", name: "ck_lab_shipments_temperature"
  end

  create_table "lab_supplies", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.boolean "active", default: true, null: false
    t.datetime "created_at", null: false
    t.uuid "exam_provider_id", null: false
    t.integer "expiry_alert_days", default: 30, null: false
    t.string "kind", null: false
    t.jsonb "lab_exam_ids", default: [], null: false
    t.integer "minimum_stock", default: 0, null: false
    t.string "name", limit: 120, null: false
    t.integer "tests_per_package"
    t.string "unit", limit: 20, null: false
    t.datetime "updated_at", null: false
    t.index "exam_provider_id, lower((name)::text)", name: "idx_lab_supplies_name", unique: true
    t.check_constraint "(kind::text = 'reagent'::text) = (tests_per_package IS NOT NULL) AND (tests_per_package IS NULL OR tests_per_package >= 1 AND tests_per_package <= 100000)", name: "ck_lab_supplies_tests"
    t.check_constraint "kind::text = ANY (ARRAY['reagent'::text, 'calibrator'::text, 'control'::text, 'consumable'::text])", name: "ck_lab_supplies_kind"
    t.check_constraint "minimum_stock BETWEEN 0 AND 100000 AND expiry_alert_days BETWEEN 1 AND 365 AND jsonb_typeof(lab_exam_ids) = 'array'::text", name: "ck_lab_supplies_numbers"
  end

  create_table "lab_supply_in_use", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.datetime "ended_at"
    t.uuid "ended_by_user_id"
    t.uuid "lab_exam_id", null: false
    t.uuid "lab_instrument_id", null: false
    t.uuid "lab_supply_lot_id", null: false
    t.datetime "started_at", null: false
    t.uuid "started_by_user_id", null: false
    t.datetime "updated_at", null: false
    t.index ["lab_instrument_id", "lab_exam_id"], name: "idx_lab_supply_in_use_current", unique: true, where: "(ended_at IS NULL)"
    t.index ["lab_instrument_id", "started_at"], name: "idx_lab_supply_in_use_instrument"
    t.index ["lab_supply_lot_id"], name: "index_lab_supply_in_use_on_lab_supply_lot_id"
  end

  create_table "lab_supply_lots", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.uuid "created_by_user_id", null: false
    t.date "expires_on", null: false
    t.uuid "lab_supply_id", null: false
    t.string "lot_number", limit: 40, null: false
    t.string "origin", null: false
    t.string "supplier", limit: 120, null: false
    t.index ["lab_supply_id", "lot_number"], name: "idx_lab_supply_lots_number", unique: true
    t.check_constraint "origin::text = ANY (ARRAY['purchase'::text, 'donation'::text, 'loan'::text])", name: "ck_lab_supply_lots_origin"
  end

  create_table "lab_supply_movements", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "document", limit: 60
    t.string "kind", null: false
    t.uuid "lab_supply_lot_id", null: false
    t.integer "quantity", null: false
    t.text "reason"
    t.datetime "recorded_at", null: false
    t.uuid "recorded_by_user_id", null: false
    t.index ["kind", "recorded_at"], name: "idx_lab_supply_movements_kind"
    t.index ["lab_supply_lot_id"], name: "index_lab_supply_movements_on_lab_supply_lot_id"
    t.check_constraint "(kind::text = ANY (ARRAY['receipt'::text, 'opening'::text])) OR reason IS NOT NULL", name: "ck_lab_supply_movements_reason"
    t.check_constraint "kind::text = ANY (ARRAY['receipt'::text, 'opening'::text, 'loss'::text, 'expiry'::text, 'adjustment'::text])", name: "ck_lab_supply_movements_kind"
    t.check_constraint "quantity <> 0 AND abs(quantity) <= 100000 AND (kind::text <> 'receipt'::text OR quantity > 0) AND ((kind::text <> ALL (ARRAY['opening'::text, 'loss'::text, 'expiry'::text])) OR quantity < 0)", name: "ck_lab_supply_movements_sign"
  end

  create_table "ledi_generation_failures", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.jsonb "reason_codes", default: [], null: false
    t.datetime "resolved_at"
    t.uuid "source_id", null: false
    t.string "source_type", null: false
    t.datetime "updated_at", null: false
    t.index ["created_at"], name: "index_ledi_generation_failures_on_created_at"
    t.index ["source_type", "source_id"], name: "idx_ledi_generation_failures_open", unique: true, where: "(resolved_at IS NULL)"
    t.check_constraint "jsonb_typeof(reason_codes) = 'array'::text AND jsonb_array_length(reason_codes) > 0", name: "ck_ledi_generation_failures_reason_codes"
  end

  create_table "ledi_outbox", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "accepted_at"
    t.integer "attempts", default: 0, null: false
    t.string "competence", limit: 6, null: false
    t.datetime "created_at", null: false
    t.string "ficha_type", null: false
    t.datetime "first_attempt_at"
    t.datetime "last_attempted_at"
    t.jsonb "last_error_codes", default: [], null: false
    t.string "ledi_version", null: false
    t.datetime "next_attempt_at", null: false
    t.text "payload"
    t.uuid "replaces_outbox_id"
    t.uuid "source_id", null: false
    t.string "source_type", null: false
    t.string "status", default: "pending", null: false
    t.datetime "updated_at", null: false
    t.string "uuid", limit: 44, null: false
    t.index ["competence", "status"], name: "idx_ledi_outbox_competence"
    t.index ["replaces_outbox_id"], name: "idx_ledi_outbox_replaces", unique: true
    t.index ["source_type", "source_id", "ficha_type"], name: "idx_ledi_outbox_source", unique: true, where: "((status)::text <> ALL (ARRAY['rejected'::text, 'correction_pending'::text]))"
    t.index ["source_type", "source_id"], name: "idx_ledi_outbox_source_lookup"
    t.index ["status", "next_attempt_at"], name: "idx_ledi_outbox_due"
    t.index ["uuid"], name: "idx_ledi_outbox_uuid", unique: true
    t.check_constraint "(status::text = 'accepted'::text) = (accepted_at IS NOT NULL)", name: "ck_ledi_outbox_accepted_at"
    t.check_constraint "competence::text ~ '^[0-9]{4}(0[1-9]|1[0-2])$'::text", name: "ck_ledi_outbox_competence"
    t.check_constraint "ficha_type::text ~ '^[a-z_]+$'::text", name: "ck_ledi_outbox_ficha_type"
    t.check_constraint "jsonb_typeof(last_error_codes) = 'array'::text", name: "ck_ledi_outbox_error_codes"
    t.check_constraint "status::text <> 'accepted'::text OR payload IS NULL", name: "ck_ledi_outbox_accepted_payload"
    t.check_constraint "status::text <> 'correction_pending'::text OR replaces_outbox_id IS NOT NULL", name: "ck_ledi_outbox_correction"
    t.check_constraint "status::text <> 'rejected'::text OR jsonb_array_length(last_error_codes) > 0 OR payload IS NULL", name: "ck_ledi_outbox_rejected_error"
    t.check_constraint "status::text = ANY (ARRAY['pending'::text, 'sending'::text, 'accepted'::text, 'rejected'::text, 'failed'::text, 'correction_pending'::text])", name: "ck_ledi_outbox_status"
  end

  create_table "leish_dog_outcomes", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "animal_id", null: false
    t.datetime "created_at", null: false
    t.date "decided_on", null: false
    t.string "decision", null: false
    t.uuid "euthanasia_id"
    t.uuid "leish_test_id", null: false
    t.text "note"
    t.index ["animal_id"], name: "idx_leish_dog_outcomes_animal"
    t.index ["euthanasia_id"], name: "idx_leish_dog_outcomes_euthanasia", unique: true, where: "(euthanasia_id IS NOT NULL)"
    t.index ["leish_test_id"], name: "idx_leish_dog_outcomes_test", unique: true
    t.check_constraint "(decision::text = 'euthanasia'::text) = (euthanasia_id IS NOT NULL)", name: "ck_leish_dog_outcomes_euthanasia"
    t.check_constraint "decision::text = ANY (ARRAY['tutor_treatment'::text, 'euthanasia'::text, 'refused'::text])", name: "ck_leish_dog_outcomes_decision"
  end

  create_table "leish_surveys", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "city_block_ids", default: [], null: false, array: true
    t.datetime "created_at", null: false
    t.integer "dog_population", null: false
    t.date "ends_on", null: false
    t.string "kind", null: false
    t.string "name", null: false
    t.uuid "neighborhood_id", null: false
    t.integer "parameters_version", null: false
    t.string "stage", default: "draft", null: false
    t.date "starts_on", null: false
    t.integer "target_dogs", null: false
    t.datetime "updated_at", null: false
    t.integer "version", default: 1, null: false
    t.index ["stage", "starts_on"], name: "idx_leish_surveys_stage"
    t.check_constraint "cardinality(city_block_ids) >= 1", name: "ck_leish_surveys_blocks"
    t.check_constraint "char_length(name::text) >= 1 AND char_length(name::text) <= 80", name: "ck_leish_surveys_name"
    t.check_constraint "dog_population > 0", name: "ck_leish_surveys_dog_population"
    t.check_constraint "kind::text = ANY (ARRAY['sample'::text, 'census'::text, 'focus'::text])", name: "ck_leish_surveys_kind"
    t.check_constraint "parameters_version >= 0", name: "ck_leish_surveys_parameters_version"
    t.check_constraint "stage::text = ANY (ARRAY['draft'::text, 'open'::text, 'closed'::text])", name: "ck_leish_surveys_stage"
    t.check_constraint "starts_on <= ends_on", name: "ck_leish_surveys_period"
    t.check_constraint "target_dogs > 0", name: "ck_leish_surveys_target_dogs"
    t.check_constraint "version >= 1", name: "ck_leish_surveys_version"
  end

  create_table "leish_tests", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "animal_id", null: false
    t.uuid "client_uuid"
    t.date "collected_on", null: false
    t.datetime "created_at", null: false
    t.date "dpp_on"
    t.string "dpp_result"
    t.date "elisa_on"
    t.string "elisa_request"
    t.string "elisa_result"
    t.string "label", null: false
    t.uuid "leish_survey_id"
    t.uuid "result_by_user_id"
    t.datetime "updated_at", null: false
    t.integer "version", default: 1, null: false
    t.index ["animal_id", "collected_on"], name: "idx_leish_tests_animal"
    t.index ["client_uuid"], name: "idx_leish_tests_client_uuid", unique: true, where: "(client_uuid IS NOT NULL)"
    t.index ["label"], name: "idx_leish_tests_label", unique: true
    t.index ["leish_survey_id", "collected_on"], name: "idx_leish_tests_survey", where: "(leish_survey_id IS NOT NULL)"
    t.check_constraint "dpp_result IS NULL OR (dpp_result::text = ANY (ARRAY['reactive'::text, 'non_reactive'::text, 'invalid'::text]))", name: "ck_leish_tests_dpp_result"
    t.check_constraint "elisa_request IS NULL OR char_length(elisa_request::text) >= 1 AND char_length(elisa_request::text) <= 30", name: "ck_leish_tests_elisa_request"
    t.check_constraint "elisa_result IS NULL OR (elisa_result::text = ANY (ARRAY['reactive'::text, 'non_reactive'::text, 'inconclusive'::text]))", name: "ck_leish_tests_elisa_result"
    t.check_constraint "elisa_result IS NULL OR COALESCE(dpp_result::text = 'reactive'::text, false)", name: "ck_leish_tests_elisa_after_dpp"
    t.check_constraint "version >= 1", name: "ck_leish_tests_version"
  end

  create_table "liraa_draw_items", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "city_block_id", null: false
    t.datetime "created_at", null: false
    t.uuid "household_id", null: false
    t.uuid "liraa_stratum_id", null: false
    t.integer "position", null: false
    t.string "status", default: "pending", null: false
    t.uuid "substitute_of_id"
    t.datetime "updated_at", null: false
    t.integer "version", default: 1, null: false
    t.index ["household_id"], name: "idx_liraa_draw_items_household_lookup"
    t.index ["liraa_stratum_id", "household_id"], name: "idx_liraa_draw_items_household", unique: true
    t.index ["liraa_stratum_id", "position"], name: "idx_liraa_draw_items_position"
    t.index ["substitute_of_id"], name: "idx_liraa_draw_items_substitute", unique: true, where: "(substitute_of_id IS NOT NULL)"
    t.check_constraint "position >= 1", name: "ck_liraa_draw_items_position"
    t.check_constraint "status::text = ANY (ARRAY['pending'::text, 'inspected'::text, 'substituted'::text])", name: "ck_liraa_draw_items_status"
    t.check_constraint "substitute_of_id IS NULL OR substitute_of_id <> id", name: "ck_liraa_draw_items_substitute"
    t.check_constraint "version >= 1", name: "ck_liraa_draw_items_version"
  end

  create_table "liraa_strata", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.integer "block_interval"
    t.datetime "created_at", null: false
    t.integer "households_count"
    t.uuid "liraa_survey_id", null: false
    t.string "mode", null: false
    t.string "name", limit: 60, null: false
    t.integer "random_start"
    t.integer "sample_target"
    t.datetime "updated_at", null: false
    t.integer "version", default: 1, null: false
    t.index ["liraa_survey_id"], name: "idx_liraa_strata_survey"
    t.check_constraint "(households_count IS NULL OR households_count >= 0) AND (sample_target IS NULL OR sample_target >= 0) AND (block_interval IS NULL OR block_interval >= 1) AND (random_start IS NULL OR (random_start >= 1 AND (block_interval IS NULL OR random_start <= block_interval)))", name: "ck_liraa_strata_draw"
    t.check_constraint "length(btrim((name)::text)) >= 1", name: "ck_liraa_strata_name"
    t.check_constraint "mode::text = ANY (ARRAY['standard'::text, 'half'::text, 'census'::text])", name: "ck_liraa_strata_mode"
    t.check_constraint "version >= 1", name: "ck_liraa_strata_version"
  end

  create_table "liraa_stratum_blocks", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "base_household_ids", array: true
    t.uuid "city_block_id", null: false
    t.datetime "created_at", null: false
    t.boolean "drawn", default: false, null: false
    t.integer "household_start"
    t.uuid "liraa_stratum_id", null: false
    t.uuid "liraa_survey_id", null: false
    t.datetime "updated_at", null: false
    t.integer "version", default: 1, null: false
    t.index ["liraa_stratum_id"], name: "idx_liraa_stratum_blocks_stratum"
    t.index ["liraa_survey_id", "city_block_id"], name: "idx_liraa_stratum_blocks_block", unique: true
    t.check_constraint "drawn = (base_household_ids IS NOT NULL) AND array_position(base_household_ids, NULL::uuid) IS NULL", name: "ck_liraa_stratum_blocks_base"
    t.check_constraint "drawn = (household_start IS NOT NULL)", name: "ck_liraa_stratum_blocks_drawn"
    t.check_constraint "household_start BETWEEN 1 AND 5", name: "ck_liraa_stratum_blocks_household_start"
    t.check_constraint "version >= 1", name: "ck_liraa_stratum_blocks_version"
  end

  create_table "liraa_surveys", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.timestamptz "closed_at"
    t.datetime "created_at", null: false
    t.timestamptz "drawn_at"
    t.date "ends_on", null: false
    t.string "name", limit: 80, null: false
    t.integer "parameters_version"
    t.date "starts_on", null: false
    t.string "status", default: "draft", null: false
    t.datetime "updated_at", null: false
    t.integer "version", default: 1, null: false
    t.index ["status", "starts_on"], name: "idx_liraa_surveys_status"
    t.check_constraint "(status::text = 'draft'::text) = (drawn_at IS NULL) AND (drawn_at IS NULL) = (parameters_version IS NULL) AND (status::text = 'closed'::text) = (closed_at IS NOT NULL)", name: "ck_liraa_surveys_drawn"
    t.check_constraint "ends_on >= starts_on", name: "ck_liraa_surveys_dates"
    t.check_constraint "length(btrim((name)::text)) >= 1", name: "ck_liraa_surveys_name"
    t.check_constraint "parameters_version IS NULL OR parameters_version >= 0", name: "ck_liraa_surveys_parameters_version"
    t.check_constraint "status::text = ANY (ARRAY['draft'::text, 'drawn'::text, 'closed'::text])", name: "ck_liraa_surveys_status"
    t.check_constraint "version >= 1", name: "ck_liraa_surveys_version"
  end

  create_table "local_notifiable_diseases", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.boolean "active", default: true, null: false
    t.jsonb "ciap2", default: [], null: false
    t.jsonb "cid10", default: [], null: false
    t.string "code", limit: 46, null: false
    t.datetime "created_at", null: false
    t.string "deadline", null: false
    t.string "name", limit: 120, null: false
    t.integer "repeat_after_days", null: false
    t.datetime "updated_at", null: false
    t.uuid "updated_by_user_id", null: false
    t.index ["code"], name: "idx_local_notifiable_diseases_code", unique: true
    t.check_constraint "code::text ~ '^local_[a-z0-9_]{1,40}$'::text", name: "ck_local_notifiable_diseases_code"
    t.check_constraint "deadline::text = ANY (ARRAY['immediate'::text, 'weekly'::text])", name: "ck_local_notifiable_diseases_deadline"
    t.check_constraint "repeat_after_days >= 1 AND repeat_after_days <= 36500", name: "ck_local_notifiable_diseases_repeat"
  end

  create_table "memberships", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.datetime "granted_at", null: false
    t.uuid "granted_by_id"
    t.datetime "revoked_at"
    t.string "role", null: false
    t.datetime "updated_at", null: false
    t.uuid "user_id", null: false
    t.index ["granted_by_id"], name: "index_memberships_on_granted_by_id"
    t.index ["user_id", "role"], name: "idx_memberships_unique_active", unique: true, where: "(revoked_at IS NULL)"
    t.index ["user_id"], name: "index_memberships_on_user_id"
    t.check_constraint "role::text = ANY (ARRAY['analyst'::text, 'billing_clerk'::text, 'campaign_manager'::text, 'care_regulator'::text, 'citizen_verifier'::text, 'driver'::text, 'endemic_coordinator'::text, 'exam_provider'::text, 'exam_regulator'::text, 'health_professional'::text, 'lab_releaser'::text, 'lab_staff'::text, 'municipal_admin'::text, 'ombudsman'::text, 'ombudsman_responder'::text, 'ombudsman_staff'::text, 'pharmacist'::text, 'pharmacy_assistant'::text, 'protocol_author'::text, 'protocol_publisher'::text, 'protocol_reviewer'::text, 'psychosocial_lead'::text, 'psychosocial_staff'::text, 'stock_keeper'::text, 'surveillance'::text, 'tfd_committee'::text, 'transport_dispatcher'::text, 'vector_lab'::text, 'viewer'::text, 'zoonoses_team'::text])", name: "ck_memberships_role"
  end

  create_table "micro_area_field_assignments", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "assigned_by_user_id", null: false
    t.datetime "created_at", null: false
    t.datetime "ended_at"
    t.uuid "ended_by_user_id"
    t.uuid "micro_area_id", null: false
    t.uuid "professional_id", null: false
    t.index ["micro_area_id", "professional_id"], name: "idx_micro_area_field_assignments_active", unique: true, where: "(ended_at IS NULL)"
    t.index ["professional_id"], name: "idx_micro_area_field_assignments_professional", where: "(ended_at IS NULL)"
    t.check_constraint "(ended_at IS NULL) = (ended_by_user_id IS NULL)", name: "ck_micro_area_field_assignments_ended"
  end

  create_table "micro_areas", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "acs_professional_id"
    t.boolean "active", default: true, null: false
    t.string "code", limit: 2, null: false
    t.datetime "created_at", null: false
    t.string "name", limit: 60, null: false
    t.uuid "team_id", null: false
    t.datetime "updated_at", null: false
    t.index ["team_id", "code"], name: "idx_micro_areas_team_code", unique: true
    t.check_constraint "code::text ~ '^(0[1-9]|[1-9][0-9])$'::text AND length(btrim(name::text)) > 0", name: "ck_micro_areas_values"
  end

  create_table "neighborhood_coverages", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.uuid "health_unit_id", null: false
    t.uuid "neighborhood_id", null: false
    t.index ["health_unit_id"], name: "index_neighborhood_coverages_on_health_unit_id"
    t.index ["neighborhood_id", "health_unit_id"], name: "idx_neighborhood_coverages_pair", unique: true
  end

  create_table "neighborhoods", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.boolean "active", default: true, null: false
    t.datetime "created_at", null: false
    t.string "name", limit: 120, null: false
    t.string "seed_key"
    t.string "source", null: false
    t.datetime "updated_at", null: false
    t.index "lower((name)::text)", name: "idx_neighborhoods_name_ci", unique: true
    t.index ["seed_key"], name: "idx_neighborhoods_seed_key", unique: true, where: "(seed_key IS NOT NULL)"
    t.check_constraint "length(btrim(name::text)) > 0 AND name::text = btrim(name::text)", name: "ck_neighborhoods_name"
    t.check_constraint "source::text = ANY (ARRAY['seed'::text, 'manual'::text])", name: "ck_neighborhoods_source"
  end

  create_table "neuterings", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "animal_id", null: false
    t.datetime "created_at", null: false
    t.date "performed_on", null: false
    t.uuid "professional_id", null: false
    t.uuid "shelter_stay_id"
    t.index ["animal_id"], name: "idx_neuterings_animal", unique: true
    t.index ["performed_on"], name: "idx_neuterings_day"
  end

  create_table "nurse_requestable_items", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.uuid "created_by_user_id", null: false
    t.string "target_code", limit: 10, null: false
    t.string "target_type", null: false
    t.index ["target_type", "target_code"], name: "idx_nurse_requestable_items_target", unique: true
    t.check_constraint "target_type::text = ANY (ARRAY['specialty'::text, 'procedure'::text])", name: "ck_nurse_requestable_items_target_type"
  end

  create_table "nursing_protocol_version_items", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "catalog_item_id", null: false
    t.datetime "created_at", null: false
    t.decimal "max_quantity", precision: 10, scale: 2
    t.string "max_quantity_unit", limit: 30
    t.uuid "nursing_protocol_version_id", null: false
    t.index ["nursing_protocol_version_id", "catalog_item_id"], name: "idx_nursing_protocol_version_items_unique", unique: true
    t.check_constraint "(max_quantity IS NULL) = (max_quantity_unit IS NULL) AND (max_quantity IS NULL OR max_quantity > 0::numeric)", name: "ck_nursing_protocol_version_items_max"
  end

  create_table "nursing_protocol_versions", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.uuid "created_by_user_id", null: false
    t.uuid "nursing_protocol_id", null: false
    t.bigint "txid", default: -> { "txid_current()" }, null: false
    t.date "valid_from", null: false
    t.date "valid_until"
    t.integer "version", null: false
    t.index ["created_by_user_id"], name: "index_nursing_protocol_versions_on_created_by_user_id"
    t.index ["nursing_protocol_id", "version"], name: "idx_nursing_protocol_versions_unique", unique: true
    t.check_constraint "valid_until IS NULL OR valid_until >= valid_from", name: "ck_nursing_protocol_versions_validity"
    t.check_constraint "version >= 1", name: "ck_nursing_protocol_versions_version"
  end

  create_table "nursing_protocols", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.uuid "created_by_user_id", null: false
    t.string "number", limit: 30, null: false
    t.string "title", null: false
    t.integer "year", null: false
    t.index ["created_by_user_id"], name: "index_nursing_protocols_on_created_by_user_id"
    t.index ["number", "year"], name: "index_nursing_protocols_on_number_and_year", unique: true
    t.check_constraint "length(btrim(number::text)) >= 1", name: "ck_nursing_protocols_number"
    t.check_constraint "length(btrim(title::text)) >= 3 AND length(btrim(title::text)) <= 200", name: "ck_nursing_protocols_title"
    t.check_constraint "year >= 1990 AND year <= 2100", name: "ck_nursing_protocols_year"
  end

  create_table "oci_queue_exports", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "competence", limit: 6, null: false
    t.text "file", null: false
    t.datetime "generated_at", null: false
    t.uuid "generated_by_user_id"
    t.integer "rows", null: false
    t.string "sha256", limit: 64, null: false
    t.integer "version", null: false
    t.index ["competence", "version"], name: "idx_oci_queue_exports_version", unique: true
    t.check_constraint "competence::text ~ '^[0-9]{4}(0[1-9]|1[0-2])$'::text AND sha256::text ~ '^[0-9a-f]{64}$'::text", name: "ck_oci_queue_exports_format"
    t.check_constraint "version >= 1 AND rows >= 0", name: "ck_oci_queue_exports_numbers"
  end

  create_table "ombudsman_annual_reports", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.text "actions_taken"
    t.datetime "created_at", null: false
    t.text "notes"
    t.datetime "published_at"
    t.uuid "published_by_user_id"
    t.text "recurring_problems"
    t.jsonb "snapshot"
    t.string "state", null: false
    t.datetime "updated_at", null: false
    t.integer "year", null: false
    t.index ["year"], name: "idx_ombudsman_annual_reports_year", unique: true
    t.check_constraint "(state::text = 'published'::text) = (published_at IS NOT NULL AND snapshot IS NOT NULL)", name: "ck_ombudsman_annual_reports_published"
    t.check_constraint "state::text = ANY (ARRAY['draft'::text, 'published'::text])", name: "ck_ombudsman_annual_reports_state"
    t.check_constraint "year >= 2000 AND year <= 2999", name: "ck_ombudsman_annual_reports_year"
  end

  create_table "ombudsman_attachments", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "citizen_session_id"
    t.datetime "created_at", null: false
    t.uuid "event_id"
    t.uuid "exam_file_id", null: false
    t.text "filename", null: false
    t.uuid "ombudsman_manifestation_id"
    t.string "uploaded_by", null: false
    t.uuid "uploaded_by_user_id"
    t.index ["exam_file_id"], name: "idx_ombudsman_attachments_file", unique: true
    t.index ["ombudsman_manifestation_id"], name: "idx_ombudsman_attachments_manifestation"
    t.index ["created_at"], name: "idx_ombudsman_attachments_orphans", where: "(ombudsman_manifestation_id IS NULL)"
    t.check_constraint "(uploaded_by::text = 'citizen'::text) = (citizen_session_id IS NOT NULL) AND (uploaded_by::text = 'staff'::text) = (uploaded_by_user_id IS NOT NULL)", name: "ck_ombudsman_attachments_owner"
    t.check_constraint "uploaded_by::text = ANY (ARRAY['citizen'::text, 'staff'::text])", name: "ck_ombudsman_attachments_uploaded_by"
  end

  create_table "ombudsman_daily_runs", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "kind", limit: 30, null: false
    t.date "run_on", null: false
    t.index ["run_on", "kind"], name: "idx_ombudsman_daily_runs_once", unique: true
    t.check_constraint "kind::text = ANY (ARRAY['deadlines'::text, 'anonymous_cap'::text])", name: "ck_ombudsman_daily_runs_kind"
  end

  create_table "ombudsman_events", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "actor", null: false
    t.uuid "actor_user_id"
    t.datetime "created_at", null: false
    t.jsonb "data", default: {}, null: false
    t.string "kind", null: false
    t.uuid "ombudsman_manifestation_id", null: false
    t.text "text"
    t.boolean "visible_to_citizen", default: false, null: false
    t.index ["ombudsman_manifestation_id", "created_at", "id"], name: "idx_ombudsman_events_manifestation"
    t.check_constraint "actor::text = ANY (ARRAY['staff'::text, 'citizen'::text, 'system'::text])", name: "ck_ombudsman_events_actor"
    t.check_constraint "(actor::text = 'staff'::text) = (actor_user_id IS NOT NULL)", name: "ck_ombudsman_events_actor_user"
    t.check_constraint "jsonb_typeof(data) = 'object'::text", name: "ck_ombudsman_events_data"
    t.check_constraint "kind::text = ANY (ARRAY['received'::text, 'classified'::text, 'forwarded'::text, 'forwarding_cancelled'::text, 'forwarding_replied'::text, 'forwarding_declined'::text, 'forwarding_extended'::text, 'complement_requested'::text, 'complement_received'::text, 'extended'::text, 'interim_response'::text, 'final_response'::text, 'archived'::text, 'reopen_requested'::text, 'reopen_rejected'::text, 'reopened'::text, 'resolution_changed'::text, 'identity_consent_recorded'::text])", name: "ck_ombudsman_events_kind"
  end

  create_table "ombudsman_forwardings", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.boolean "created_by_system", default: false, null: false
    t.uuid "created_by_user_id"
    t.uuid "department_id"
    t.date "due_on", null: false
    t.boolean "extended", default: false, null: false
    t.text "extension_reason"
    t.text "extract", null: false
    t.uuid "health_unit_id"
    t.uuid "ombudsman_manifestation_id", null: false
    t.datetime "replied_at"
    t.uuid "replied_by_user_id"
    t.text "reply"
    t.string "state", null: false
    t.datetime "updated_at", null: false
    t.index ["ombudsman_manifestation_id", "created_at"], name: "idx_ombudsman_forwardings_manifestation"
    t.index ["state", "due_on"], name: "idx_ombudsman_forwardings_state"
    t.check_constraint "(created_by_user_id IS NULL) = created_by_system", name: "ck_ombudsman_forwardings_creator"
    t.check_constraint "num_nonnulls(department_id, health_unit_id) = 1", name: "ck_ombudsman_forwardings_destination"
    t.check_constraint "(state::text = ANY (ARRAY['replied'::text, 'declined'::text])) = (reply IS NOT NULL)", name: "ck_ombudsman_forwardings_reply"
    t.check_constraint "state::text = ANY (ARRAY['pending'::text, 'replied'::text, 'declined'::text, 'cancelled'::text])", name: "ck_ombudsman_forwardings_state"
  end

  create_table "ombudsman_identity_accesses", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.uuid "exam_file_id"
    t.text "justification", null: false
    t.uuid "ombudsman_manifestation_id", null: false
    t.string "scope", null: false
    t.uuid "user_id", null: false
    t.index ["ombudsman_manifestation_id", "created_at"], name: "idx_ombudsman_identity_accesses_manifestation"
    t.check_constraint "(scope::text = 'attachment'::text) = (exam_file_id IS NOT NULL)", name: "ck_ombudsman_identity_accesses_file"
    t.check_constraint "scope::text = ANY (ARRAY['identity'::text, 'attachment'::text])", name: "ck_ombudsman_identity_accesses_scope"
  end

  create_table "ombudsman_manifestations", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "archive_reason"
    t.text "body", null: false
    t.string "channel", null: false
    t.uuid "citizen_id"
    t.datetime "complement_requested_at"
    t.boolean "complement_used", default: false, null: false
    t.datetime "concluded_at"
    t.datetime "created_at", null: false
    t.uuid "created_by_user_id"
    t.integer "cycle", default: 1, null: false
    t.date "cycle_started_on", null: false
    t.uuid "duplicate_of_id"
    t.boolean "extended", default: false, null: false
    t.text "extension_reason"
    t.string "external_body_name", limit: 120
    t.string "identification_mode", null: false
    t.string "kind", null: false
    t.text "manifestant_contact"
    t.text "manifestant_cpf"
    t.text "manifestant_name"
    t.text "manifestant_phone"
    t.string "ouvidorsus_number", limit: 40
    t.text "place_address"
    t.string "protocol", limit: 20, null: false
    t.datetime "received_at", null: false
    t.uuid "referred_health_unit_id"
    t.uuid "referred_professional_id"
    t.string "resolution"
    t.string "state", null: false
    t.uuid "subject_id"
    t.integer "suspended_days", default: 0, null: false
    t.datetime "updated_at", null: false
    t.boolean "urgent", default: false, null: false
    t.index ["channel", "identification_mode", "received_at"], name: "idx_ombudsman_manifestations_anonymous_cap"
    t.index ["citizen_id"], name: "idx_ombudsman_manifestations_citizen", where: "(citizen_id IS NOT NULL)"
    t.index ["protocol"], name: "idx_ombudsman_manifestations_protocol", unique: true
    t.index ["state", "received_at"], name: "idx_ombudsman_manifestations_state"
    t.check_constraint "identification_mode::text <> 'anonymous'::text OR (kind::text = 'report'::text AND citizen_id IS NULL AND manifestant_name IS NULL AND manifestant_contact IS NULL AND manifestant_cpf IS NULL AND manifestant_phone IS NULL)", name: "ck_ombudsman_manifestations_anonymous"
    t.check_constraint "archive_reason IS NULL OR archive_reason::text = ANY (ARRAY['duplicate'::text, 'no_complement'::text, 'lack_of_clarity'::text, 'lack_of_civility'::text, 'improper'::text, 'loss_of_object'::text, 'forwarded_elsewhere'::text])", name: "ck_ombudsman_manifestations_archive_reason"
    t.check_constraint "(state::text = 'archived'::text) = (archive_reason IS NOT NULL)", name: "ck_ombudsman_manifestations_archived"
    t.check_constraint "channel::text = ANY (ARRAY['web'::text, 'in_person'::text, 'phone'::text, 'ouvidorsus'::text])", name: "ck_ombudsman_manifestations_channel"
    t.check_constraint "cycle >= 1 AND suspended_days >= 0", name: "ck_ombudsman_manifestations_cycle"
    t.check_constraint "(archive_reason::text IS NOT DISTINCT FROM 'duplicate'::text) = (duplicate_of_id IS NOT NULL)", name: "ck_ombudsman_manifestations_duplicate"
    t.check_constraint "(archive_reason::text IS NOT DISTINCT FROM 'forwarded_elsewhere'::text) = (external_body_name IS NOT NULL)", name: "ck_ombudsman_manifestations_elsewhere"
    t.check_constraint "identification_mode::text = ANY (ARRAY['identified'::text, 'preserved'::text, 'anonymous'::text])", name: "ck_ombudsman_manifestations_identification_mode"
    t.check_constraint "kind::text = ANY (ARRAY['complaint'::text, 'report'::text, 'praise'::text, 'suggestion'::text, 'request'::text])", name: "ck_ombudsman_manifestations_kind"
    t.check_constraint "(channel::text = 'ouvidorsus'::text) = (ouvidorsus_number IS NOT NULL)", name: "ck_ombudsman_manifestations_ouvidorsus"
    t.check_constraint "protocol::text ~ '^[0-9]{4}-[0-9]{6,}$'::text", name: "ck_ombudsman_manifestations_protocol"
    t.check_constraint "resolution IS NULL OR resolution::text = ANY (ARRAY['resolved'::text, 'not_resolved'::text])", name: "ck_ombudsman_manifestations_resolution"
    t.check_constraint "state::text = ANY (ARRAY['received'::text, 'in_analysis'::text, 'forwarded'::text, 'awaiting_complement'::text, 'answered'::text, 'archived'::text])", name: "ck_ombudsman_manifestations_state"
    t.check_constraint "(channel::text = 'web'::text) = (created_by_user_id IS NULL)", name: "ck_ombudsman_manifestations_web_creator"
  end

  create_table "ombudsman_notices", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "citizen_id", null: false
    t.datetime "created_at", null: false
    t.string "kind", null: false
    t.uuid "ombudsman_manifestation_id", null: false
    t.datetime "read_at"
    t.index ["citizen_id", "read_at"], name: "idx_ombudsman_notices_citizen"
    t.index ["ombudsman_manifestation_id"], name: "idx_ombudsman_notices_manifestation"
    t.check_constraint "kind::text = ANY (ARRAY['interim_response'::text, 'complement_requested'::text, 'final_response'::text, 'archived'::text, 'reopen_decided'::text])", name: "ck_ombudsman_notices_kind"
  end

  create_table "ombudsman_reopen_requests", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.integer "cycle", null: false
    t.datetime "decided_at"
    t.uuid "decided_by_user_id"
    t.text "decision_text"
    t.uuid "ombudsman_manifestation_id", null: false
    t.text "reason", null: false
    t.string "state", null: false
    t.datetime "updated_at", null: false
    t.index ["ombudsman_manifestation_id", "cycle"], name: "idx_ombudsman_reopen_requests_cycle", unique: true
    t.index ["ombudsman_manifestation_id"], name: "idx_ombudsman_reopen_requests_pending", unique: true, where: "(state::text = 'pending'::text)"
    t.check_constraint "(state::text = 'pending'::text) = (decided_at IS NULL AND decided_by_user_id IS NULL)", name: "ck_ombudsman_reopen_requests_decided"
    t.check_constraint "state::text = ANY (ARRAY['pending'::text, 'accepted'::text, 'rejected'::text])", name: "ck_ombudsman_reopen_requests_state"
  end

  create_table "ombudsman_responders", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.boolean "active", default: true, null: false
    t.datetime "created_at", null: false
    t.uuid "created_by_user_id", null: false
    t.uuid "department_id"
    t.uuid "health_unit_id"
    t.datetime "updated_at", null: false
    t.uuid "user_id", null: false
    t.index ["user_id", "department_id"], name: "idx_ombudsman_responders_department", unique: true, where: "(department_id IS NOT NULL)"
    t.index ["user_id", "health_unit_id"], name: "idx_ombudsman_responders_health_unit", unique: true, where: "(health_unit_id IS NOT NULL)"
    t.check_constraint "num_nonnulls(department_id, health_unit_id) = 1", name: "ck_ombudsman_responders_destination"
  end

  create_table "ombudsman_satisfaction_responses", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.boolean "clear", null: false
    t.datetime "created_at", null: false
    t.string "met", null: false
    t.uuid "ombudsman_manifestation_id", null: false
    t.integer "score", null: false
    t.index ["ombudsman_manifestation_id"], name: "idx_ombudsman_satisfaction_responses_manifestation", unique: true
    t.check_constraint "met::text = ANY (ARRAY['yes'::text, 'partly'::text, 'no'::text])", name: "ck_ombudsman_satisfaction_responses_met"
    t.check_constraint "score >= 1 AND score <= 5", name: "ck_ombudsman_satisfaction_responses_score"
  end

  create_table "ombudsman_settings", id: :smallint, default: nil, force: :cascade do |t|
    t.integer "anonymous_daily_cap", default: 50, null: false
    t.integer "complement_days", default: 20, null: false
    t.integer "extension_days", default: 30, null: false
    t.integer "forwarding_days", default: 20, null: false
    t.integer "forwarding_extension_days", default: 20, null: false
    t.integer "response_days", default: 30, null: false
    t.datetime "updated_at", null: false
    t.uuid "updated_by_user_id"
    t.integer "urgent_days", default: 15, null: false
    t.integer "warning_days", default: 5, null: false
    t.check_constraint "response_days >= 1 AND response_days <= 120 AND extension_days >= 1 AND extension_days <= 120 AND urgent_days >= 1 AND urgent_days <= 120 AND complement_days >= 1 AND complement_days <= 120 AND forwarding_days >= 1 AND forwarding_days <= 120 AND forwarding_extension_days >= 1 AND forwarding_extension_days <= 120 AND warning_days >= 1 AND warning_days <= 120 AND anonymous_daily_cap >= 1 AND anonymous_daily_cap <= 1000", name: "ck_ombudsman_settings_ranges"
    t.check_constraint "id = 1", name: "ck_ombudsman_settings_singleton"
  end

  create_table "ombudsman_subjects", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.boolean "active", default: true, null: false
    t.string "code"
    t.datetime "created_at", null: false
    t.string "name", limit: 80, null: false
    t.uuid "parent_id"
    t.integer "position", default: 0, null: false
    t.datetime "updated_at", null: false
    t.index "COALESCE(parent_id, '00000000-0000-0000-0000-000000000000'::uuid), lower((name)::text)", name: "idx_ombudsman_subjects_name", unique: true
    t.index ["code"], name: "idx_ombudsman_subjects_code", unique: true, where: "(code IS NOT NULL)"
  end

  create_table "opening_import_rows", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.text "ampp"
    t.uuid "catalog_item_id"
    t.text "cnes"
    t.text "cnpj_fabricante"
    t.text "codigo_produto"
    t.datetime "created_at", null: false
    t.text "error_codes", default: [], null: false, array: true
    t.string "immunobiological_code", limit: 10
    t.string "item_kind"
    t.integer "line", null: false
    t.text "lote"
    t.string "manufacturer_key", limit: 40
    t.uuid "opening_import_id", null: false
    t.text "programa"
    t.text "quantidade"
    t.text "registro_anvisa"
    t.boolean "send_fields_missing", default: false, null: false
    t.string "status", null: false
    t.uuid "stock_entry_id"
    t.uuid "stock_location_id"
    t.uuid "supply_catalog_item_id"
    t.text "tipo_produto"
    t.text "validade"
    t.text "valor_unitario"
    t.uuid "vector_product_id"
    t.index ["opening_import_id", "line"], name: "idx_opening_import_rows_line", unique: true
    t.index ["stock_entry_id"], name: "idx_opening_import_rows_entry", where: "(stock_entry_id IS NOT NULL)"
    t.check_constraint "(item_kind IS NULL OR item_kind::text = ANY (ARRAY['medication'::text, 'immunobiological'::text, 'vector_control'::text, 'supply'::text])) AND num_nonnulls(catalog_item_id, immunobiological_code, vector_product_id, supply_catalog_item_id) <= 1 AND (status::text = 'error'::text OR (stock_location_id IS NOT NULL AND item_kind IS NOT NULL AND (catalog_item_id IS NOT NULL) = (item_kind::text = 'medication'::text) AND (immunobiological_code IS NOT NULL) = (item_kind::text = 'immunobiological'::text) AND (vector_product_id IS NOT NULL) = (item_kind::text = 'vector_control'::text) AND (supply_catalog_item_id IS NOT NULL) = (item_kind::text = 'supply'::text) AND (manufacturer_key IS NOT NULL) = (item_kind::text = 'immunobiological'::text)))", name: "ck_opening_import_rows_item"
    t.check_constraint "array_position(error_codes, NULL::text) IS NULL AND array_to_string(error_codes, ','::text) ~ '^([a-z_]{2,40}(,[a-z_]{2,40})*)?$'::text", name: "ck_opening_import_rows_error_codes"
    t.check_constraint "line >= 2", name: "ck_opening_import_rows_line"
    t.check_constraint "status::text = ANY (ARRAY['valid'::text, 'error'::text]) AND (status::text = 'error'::text) = (cardinality(error_codes) > 0) AND (stock_entry_id IS NULL OR status::text = 'valid'::text)", name: "ck_opening_import_rows_status"
  end

  create_table "opening_imports", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "applied_at"
    t.uuid "applied_by_user_id"
    t.datetime "created_at", null: false
    t.text "file_data"
    t.string "file_sha256", limit: 64, null: false
    t.jsonb "report", default: {}, null: false
    t.datetime "reverted_at"
    t.integer "rows_total", default: 0, null: false
    t.integer "rows_valid", default: 0, null: false
    t.string "status", default: "uploaded", null: false
    t.datetime "updated_at", null: false
    t.uuid "uploaded_by_user_id", null: false
    t.integer "version", default: 1, null: false
    t.index ["created_at", "id"], name: "idx_opening_imports_created"
    t.check_constraint "(applied_at IS NOT NULL) = (status::text = ANY (ARRAY['applied'::text, 'reverted'::text])) AND (applied_by_user_id IS NOT NULL) = (applied_at IS NOT NULL) AND (reverted_at IS NOT NULL) = (status::text = 'reverted'::text)", name: "ck_opening_imports_dates"
    t.check_constraint "(file_data IS NOT NULL) = (status::text = ANY (ARRAY['uploaded'::text, 'validated'::text]))", name: "ck_opening_imports_file"
    t.check_constraint "file_sha256::text ~ '^[0-9a-f]{64}$'::text", name: "ck_opening_imports_sha256"
    t.check_constraint "rows_total >= 0 AND rows_total <= 20000 AND rows_valid >= 0 AND rows_valid <= rows_total", name: "ck_opening_imports_rows"
    t.check_constraint "status::text = ANY (ARRAY['uploaded'::text, 'validated'::text, 'applied'::text, 'discarded'::text, 'reverted'::text])", name: "ck_opening_imports_status"
    t.check_constraint "version >= 1", name: "ck_opening_imports_version"
  end

  create_table "otp_challenges", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.integer "attempts", default: 0, null: false
    t.string "code_digest", null: false
    t.datetime "consumed_at"
    t.datetime "created_at", null: false
    t.datetime "expires_at", null: false
    t.string "phone", null: false
    t.datetime "updated_at", null: false
    t.index ["phone", "created_at"], name: "index_otp_challenges_on_phone_and_created_at"
  end

  create_table "outbound_messages", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.jsonb "context", default: {}, null: false
    t.datetime "created_at", null: false
    t.string "idempotency_key", null: false
    t.text "response"
    t.integer "status", null: false
    t.jsonb "template", null: false
    t.string "to", null: false
    t.datetime "updated_at", null: false
    t.index ["idempotency_key"], name: "index_outbound_messages_on_idempotency_key", unique: true
    t.index ["status", "created_at"], name: "index_outbound_messages_on_status_and_created_at"
    t.index ["to"], name: "index_outbound_messages_on_to"
  end

  create_table "ovitrap_readings", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.date "collected_on"
    t.string "condition"
    t.text "count_note"
    t.timestamptz "counted_at"
    t.uuid "counted_by_user_id"
    t.datetime "created_at", null: false
    t.integer "egg_count"
    t.integer "epi_week", null: false
    t.date "installed_on", null: false
    t.uuid "ovitrap_id", null: false
    t.datetime "updated_at", null: false
    t.integer "version", default: 1, null: false
    t.index ["collected_on"], name: "idx_ovitrap_readings_pending_count", where: "(((condition)::text = 'ok'::text) AND (egg_count IS NULL))"
    t.index ["epi_week"], name: "idx_ovitrap_readings_epi_week"
    t.index ["id", "ovitrap_id"], name: "idx_ovitrap_readings_id_ovitrap", unique: true
    t.index ["ovitrap_id", "installed_on"], name: "idx_ovitrap_readings_ovitrap"
    t.index ["ovitrap_id"], name: "idx_ovitrap_readings_open", unique: true, where: "(collected_on IS NULL)"
    t.check_constraint "(collected_on IS NULL) = (condition IS NULL) AND (collected_on IS NULL OR collected_on >= installed_on)", name: "ck_ovitrap_readings_collection"
    t.check_constraint "(egg_count IS NULL) = (counted_at IS NULL) AND (counted_at IS NULL) = (counted_by_user_id IS NULL) AND (count_note IS NULL OR counted_at IS NOT NULL)", name: "ck_ovitrap_readings_counted"
    t.check_constraint "condition IS NULL OR condition::text = ANY (ARRAY['ok'::text, 'damaged'::text, 'lost'::text, 'dry'::text])", name: "ck_ovitrap_readings_condition"
    t.check_constraint "egg_count BETWEEN 0 AND 9999", name: "ck_ovitrap_readings_eggs"
    t.check_constraint "egg_count IS NULL OR (condition IS NOT NULL AND condition::text = 'ok'::text)", name: "ck_ovitrap_readings_count"
    t.check_constraint "epi_week % 100 BETWEEN 1 AND 53", name: "ck_ovitrap_readings_epi_week"
    t.check_constraint "version >= 1", name: "ck_ovitrap_readings_version"
  end

  create_table "ovitraps", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "city_block_id", null: false
    t.uuid "client_uuid"
    t.timestamptz "consent_at", null: false
    t.datetime "created_at", null: false
    t.uuid "field_device_id"
    t.uuid "household_id", null: false
    t.uuid "installed_by_user_id", null: false
    t.date "installed_on", null: false
    t.string "number", limit: 12, null: false
    t.string "origin", null: false
    t.date "removed_on"
    t.string "status", default: "active", null: false
    t.datetime "updated_at", null: false
    t.integer "version", default: 1, null: false
    t.index "lower((number)::text)", name: "idx_ovitraps_number", unique: true, where: "((status)::text = 'active'::text)"
    t.index ["city_block_id"], name: "idx_ovitraps_city_block"
    t.index ["client_uuid"], name: "idx_ovitraps_client_uuid", unique: true, where: "(client_uuid IS NOT NULL)"
    t.index ["household_id"], name: "idx_ovitraps_household"
    t.check_constraint "(number)::text ~ '^[0-9A-Za-z-]{1,12}$'::text", name: "ck_ovitraps_number"
    t.check_constraint "(status::text = 'active'::text) = (removed_on IS NULL) AND (removed_on IS NULL OR removed_on >= installed_on)", name: "ck_ovitraps_removed"
    t.check_constraint "origin::text = ANY (ARRAY['dashboard'::text, 'field_app'::text]) AND (origin::text = 'field_app'::text) = (field_device_id IS NOT NULL)", name: "ck_ovitraps_origin"
    t.check_constraint "status::text = ANY (ARRAY['active'::text, 'removed'::text, 'lost'::text])", name: "ck_ovitraps_status"
    t.check_constraint "version >= 1", name: "ck_ovitraps_version"
  end

  create_table "patient_medication_events", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "addendum_id"
    t.uuid "clinical_document_id"
    t.uuid "consultation_id"
    t.datetime "created_at", null: false
    t.text "dosage_summary"
    t.string "kind", null: false
    t.uuid "patient_medication_id", null: false
    t.string "status_after", null: false
    t.bigint "txid", default: -> { "txid_current()" }, null: false
    t.uuid "user_id", null: false
    t.index ["addendum_id"], name: "index_patient_medication_events_on_addendum_id"
    t.index ["clinical_document_id"], name: "index_patient_medication_events_on_clinical_document_id"
    t.index ["consultation_id"], name: "index_patient_medication_events_on_consultation_id"
    t.index ["patient_medication_id"], name: "index_patient_medication_events_on_patient_medication_id"
    t.index ["user_id"], name: "index_patient_medication_events_on_user_id"
    t.check_constraint "kind::text = ANY (ARRAY['added'::text, 'suspended'::text, 'reactivated'::text, 'changed'::text])", name: "ck_patient_medication_events_kind"
    t.check_constraint "num_nonnulls(consultation_id, addendum_id, clinical_document_id) = 1", name: "ck_patient_medication_events_source"
    t.check_constraint "status_after::text = ANY (ARRAY['active'::text, 'suspended'::text])", name: "ck_patient_medication_events_status"
  end

  create_table "patient_medications", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "catalog_item_id"
    t.integer "catmat_code"
    t.boolean "continuous", default: true, null: false
    t.datetime "created_at", null: false
    t.text "dosage_summary"
    t.text "free_text"
    t.text "label", null: false
    t.string "origin", null: false
    t.uuid "patient_id", null: false
    t.date "started_on"
    t.string "status", null: false
    t.datetime "updated_at", null: false
    t.index ["patient_id", "catalog_item_id"], name: "idx_patient_medications_one_active", unique: true, where: "(((status)::text = 'active'::text) AND (catalog_item_id IS NOT NULL))"
    t.index ["patient_id"], name: "index_patient_medications_on_patient_id"
    t.check_constraint "(catalog_item_id IS NULL) <> (free_text IS NULL) AND (catalog_item_id IS NULL) = (catmat_code IS NULL)", name: "ck_patient_medications_source"
    t.check_constraint "origin::text = ANY (ARRAY['prescription'::text, 'external'::text])", name: "ck_patient_medications_origin"
    t.check_constraint "status::text = ANY (ARRAY['active'::text, 'suspended'::text])", name: "ck_patient_medications_status"
  end

  create_table "patient_problem_events", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "addendum_id"
    t.uuid "consultation_id"
    t.datetime "created_at", null: false
    t.string "kind", null: false
    t.date "onset_on"
    t.string "onset_precision"
    t.uuid "patient_problem_id", null: false
    t.date "resolved_on"
    t.string "status_after", null: false
    t.uuid "terminology_release_id"
    t.bigint "txid", default: -> { "txid_current()" }, null: false
    t.uuid "user_id", null: false
    t.index ["addendum_id"], name: "index_patient_problem_events_on_addendum_id"
    t.index ["consultation_id"], name: "index_patient_problem_events_on_consultation_id"
    t.index ["patient_problem_id"], name: "index_patient_problem_events_on_patient_problem_id"
    t.index ["user_id"], name: "index_patient_problem_events_on_user_id"
    t.check_constraint "kind::text = ANY (ARRAY['added'::text, 'resolved'::text, 'reactivated'::text, 'onset_corrected'::text])", name: "ck_patient_problem_events_kind"
    t.check_constraint "(consultation_id IS NULL) <> (addendum_id IS NULL)", name: "ck_patient_problem_events_source"
    t.check_constraint "status_after::text = ANY (ARRAY['active'::text, 'resolved'::text])", name: "ck_patient_problem_events_status"
  end

  create_table "patient_problems", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "code", limit: 4, null: false
    t.datetime "created_at", null: false
    t.date "onset_on"
    t.string "onset_precision"
    t.uuid "patient_id", null: false
    t.date "resolved_on"
    t.string "status", null: false
    t.string "terminology", null: false
    t.uuid "terminology_release_id", null: false
    t.datetime "updated_at", null: false
    t.index ["patient_id", "terminology", "code"], name: "idx_patient_problems_one_active", unique: true, where: "((status)::text = 'active'::text)"
    t.index ["patient_id"], name: "index_patient_problems_on_patient_id"
    t.check_constraint "(terminology::text = 'ciap2'::text AND code::text ~ '^[A-Z][0-9]{2}$'::text) OR (terminology::text = 'cid10'::text AND code::text ~ '^[A-Z][0-9]{2}[0-9X]?$'::text)", name: "ck_patient_problems_code"
    t.check_constraint "(onset_on IS NULL) = (onset_precision IS NULL)", name: "ck_patient_problems_onset"
    t.check_constraint "onset_precision IS NULL OR onset_precision::text = ANY (ARRAY['day'::text, 'month'::text, 'year'::text])", name: "ck_patient_problems_onset_precision"
    t.check_constraint "(status::text = 'resolved'::text) = (resolved_on IS NOT NULL)", name: "ck_patient_problems_resolution"
    t.check_constraint "status::text = ANY (ARRAY['active'::text, 'resolved'::text])", name: "ck_patient_problems_status"
    t.check_constraint "terminology::text = ANY (ARRAY['ciap2'::text, 'cid10'::text])", name: "ck_patient_problems_terminology"
  end

  create_table "patient_profile_divergences", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "citizen_id", null: false
    t.datetime "created_at", null: false
    t.text "fields", null: false, array: true
    t.uuid "patient_id", null: false
    t.index ["citizen_id"], name: "index_patient_profile_divergences_on_citizen_id"
    t.index ["patient_id"], name: "index_patient_profile_divergences_on_patient_id"
    t.check_constraint "cardinality(fields) > 0 AND fields <@ ARRAY['birth_date'::text, 'sex'::text]", name: "ck_patient_profile_divergences_fields"
  end

  create_table "patients", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.text "address_complement"
    t.text "address_district"
    t.text "address_number"
    t.text "address_street"
    t.text "address_zip"
    t.text "birth_date"
    t.string "cns"
    t.string "cpf"
    t.datetime "created_at", null: false
    t.text "ethnicity"
    t.text "full_name"
    t.string "match_key"
    t.uuid "merged_into_id"
    t.text "mother_name"
    t.text "no_cpf_reason"
    t.text "race_color"
    t.text "sex"
    t.text "social_name"
    t.boolean "unidentified", default: false, null: false
    t.text "unidentified_description"
    t.datetime "updated_at", null: false
    t.index ["cns"], name: "idx_patients_cns", unique: true, where: "(cns IS NOT NULL)"
    t.index ["cpf"], name: "index_patients_on_cpf", unique: true
    t.index ["match_key"], name: "idx_patients_match_key"
    t.index ["merged_into_id"], name: "index_patients_on_merged_into_id"
    t.index ["unidentified"], name: "idx_patients_unidentified", where: "unidentified"
    t.check_constraint "NOT unidentified OR cpf IS NULL AND cns IS NULL", name: "ck_patients_unidentified"
    t.check_constraint "NOT unidentified OR unidentified_description IS NOT NULL", name: "ck_patients_description"
    t.check_constraint "merged_into_id IS NULL OR unidentified AND merged_into_id <> id", name: "ck_patients_merged"
    t.check_constraint "num_nonnulls(cpf, no_cpf_reason) = 1", name: "ck_patients_cpf_or_reason"
  end

  create_table "pec_settings", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.text "hmac_key"
    t.datetime "hmac_key_updated_at"
    t.string "pec_origin", limit: 255
    t.datetime "pec_origin_updated_at"
    t.boolean "singleton", default: true, null: false
    t.datetime "updated_at", null: false
    t.index ["singleton"], name: "index_pec_settings_singleton", unique: true
    t.check_constraint "(hmac_key IS NULL) = (hmac_key_updated_at IS NULL)", name: "ck_pec_settings_key_updated"
    t.check_constraint "pec_origin IS NULL OR pec_origin::text ~ '^https?://[^/?#@ ]+$'::text", name: "ck_pec_settings_origin"
    t.check_constraint "singleton", name: "ck_pec_settings_singleton"
  end

  create_table "pec_signature_uses", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.datetime "expires_at", null: false
    t.string "signature_digest", limit: 64, null: false
    t.index ["expires_at"], name: "index_pec_signature_uses_on_expires_at"
    t.index ["signature_digest"], name: "index_pec_signature_uses_on_signature_digest", unique: true
  end

  create_table "performed_procedures", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "attendance_id"
    t.string "authorization_number", limit: 13
    t.boolean "billable", null: false
    t.string "billing_competence", limit: 6
    t.uuid "billing_export_id"
    t.uuid "billing_period_id"
    t.string "blocking_reasons", default: [], null: false, array: true
    t.text "cancel_reason"
    t.datetime "cancelled_at"
    t.uuid "cancelled_by_user_id"
    t.string "cbo_code", limit: 6
    t.string "character", default: "elective", null: false
    t.string "cid10", limit: 4
    t.uuid "consultation_id"
    t.datetime "created_at", null: false
    t.uuid "dispensation_item_id"
    t.uuid "exam_provider_id"
    t.uuid "health_unit_id"
    t.string "instrument", null: false
    t.uuid "lab_report_item_id"
    t.boolean "late", default: false, null: false
    t.uuid "patient_id"
    t.date "performed_on", null: false
    t.uuid "professional_user_id", null: false
    t.uuid "psychosocial_action_id"
    t.integer "quantity", null: false
    t.uuid "recorded_by_user_id"
    t.uuid "regulation_authorization_id"
    t.string "sigtap_code", limit: 10, null: false
    t.string "sigtap_competence", limit: 6
    t.boolean "sigtap_fallback", default: false, null: false
    t.string "source", null: false
    t.string "status", default: "recorded", null: false
    t.uuid "tfd_allowance_id"
    t.uuid "tfd_leg_id"
    t.datetime "updated_at", null: false
    t.uuid "urgency_encounter_id"
    t.index ["attendance_id"], name: "index_performed_procedures_on_attendance_id"
    t.index ["billing_export_id"], name: "index_performed_procedures_on_billing_export_id"
    t.index ["billing_period_id", "status"], name: "idx_performed_procedures_period"
    t.index ["consultation_id"], name: "index_performed_procedures_on_consultation_id"
    t.index ["dispensation_item_id"], name: "idx_performed_procedures_dispensation_item", unique: true, where: "(dispensation_item_id IS NOT NULL)"
    t.index ["lab_report_item_id"], name: "idx_performed_procedures_lab_item", unique: true, where: "(lab_report_item_id IS NOT NULL)"
    t.index ["patient_id", "created_at"], name: "idx_performed_procedures_patient"
    t.index ["professional_user_id"], name: "index_performed_procedures_on_professional_user_id"
    t.index ["psychosocial_action_id"], name: "idx_performed_procedures_psychosocial_action", unique: true, where: "(psychosocial_action_id IS NOT NULL)"
    t.index ["regulation_authorization_id"], name: "index_performed_procedures_on_regulation_authorization_id"
    t.index ["tfd_allowance_id"], name: "idx_performed_procedures_tfd_allowance", unique: true, where: "(tfd_allowance_id IS NOT NULL)"
    t.index ["tfd_leg_id"], name: "idx_performed_procedures_tfd_leg", where: "(tfd_leg_id IS NOT NULL)"
    t.index ["urgency_encounter_id", "sigtap_code"], name: "idx_performed_procedures_urgency", unique: true, where: "(urgency_encounter_id IS NOT NULL)"
    t.check_constraint "(billing_period_id IS NULL) = (billing_competence IS NULL) AND (billing_competence IS NULL OR billing_competence::text ~ '^[0-9]{4}(0[1-9]|1[0-2])$'::text) AND (sigtap_competence IS NULL OR sigtap_competence::text ~ '^[0-9]{4}(0[1-9]|1[0-2])$'::text) AND (billing_export_id IS NULL OR billing_period_id IS NOT NULL)", name: "ck_performed_procedures_competences"
    t.check_constraint "(source::text <> 'attendance'::text OR attendance_id IS NOT NULL) AND (source::text <> 'consultation'::text OR consultation_id IS NOT NULL) AND (source::text <> 'lab_report'::text OR lab_report_item_id IS NOT NULL AND exam_provider_id IS NOT NULL) AND (source::text <> 'tfd'::text OR tfd_allowance_id IS NOT NULL) AND (source::text = 'psychosocial'::text) = (psychosocial_action_id IS NOT NULL) AND (source::text = 'urgency'::text) = (urgency_encounter_id IS NOT NULL) AND (source::text = 'supply'::text) = (dispensation_item_id IS NOT NULL)", name: "ck_performed_procedures_source_ref"
    t.check_constraint "patient_id IS NOT NULL OR psychosocial_action_id IS NOT NULL", name: "ck_performed_procedures_patient"
    t.check_constraint "(status::text = 'cancelled'::text) = (cancelled_at IS NOT NULL AND cancel_reason IS NOT NULL AND cancelled_by_user_id IS NOT NULL)", name: "ck_performed_procedures_cancelled"
    t.check_constraint "NOT billable OR cardinality(blocking_reasons) = 0 AND instrument::text <> 'not_bpa'::text", name: "ck_performed_procedures_billable"
    t.check_constraint "num_nonnulls(health_unit_id, exam_provider_id) = 1", name: "ck_performed_procedures_establishment"
    t.check_constraint "quantity >= 1 AND quantity <= 999", name: "ck_performed_procedures_quantity"
    t.check_constraint "sigtap_code::text ~ '^[0-9]{10}$'::text AND (cid10 IS NULL OR cid10::text ~ '^[A-Z][0-9]{2}[0-9X]?$'::text) AND (cbo_code IS NULL OR cbo_code::text ~ '^[0-9]{6}$'::text)", name: "ck_performed_procedures_codes"
    t.check_constraint "source::text = ANY (ARRAY['attendance'::text, 'consultation'::text, 'lab_report'::text, 'manual'::text, 'tfd'::text, 'psychosocial'::text, 'urgency'::text, 'supply'::text]) AND (instrument::text = ANY (ARRAY['bpa_i'::text, 'bpa_c'::text, 'not_bpa'::text])) AND (character::text = ANY (ARRAY['elective'::text, 'urgent'::text])) AND (status::text = ANY (ARRAY['recorded'::text, 'cancelled'::text]))", name: "ck_performed_procedures_domains"
  end

  create_table "periodontal_charts", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "consultation_id", null: false
    t.integer "furcation", limit: 2
    t.integer "mobility", limit: 2
    t.uuid "patient_id", null: false
    t.integer "tooth", limit: 2, null: false
    t.index ["consultation_id", "tooth"], name: "idx_periodontal_charts_tooth", unique: true
    t.check_constraint "furcation IS NULL OR (furcation >= 0 AND furcation <= 3)", name: "ck_periodontal_charts_furcation"
    t.check_constraint "mobility IS NULL OR (mobility >= 0 AND mobility <= 3)", name: "ck_periodontal_charts_mobility"
    t.check_constraint "tooth = ANY (ARRAY[11, 12, 13, 14, 15, 16, 17, 18, 21, 22, 23, 24, 25, 26, 27, 28, 31, 32, 33, 34, 35, 36, 37, 38, 41, 42, 43, 44, 45, 46, 47, 48, 51, 52, 53, 54, 55, 61, 62, 63, 64, 65, 71, 72, 73, 74, 75, 81, 82, 83, 84, 85])", name: "ck_periodontal_charts_tooth"
  end

  create_table "periodontal_screenings", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.integer "code", limit: 2
    t.uuid "consultation_id", null: false
    t.uuid "patient_id", null: false
    t.string "sextant", limit: 2, null: false
    t.boolean "star", default: false, null: false
    t.index ["consultation_id", "sextant"], name: "idx_periodontal_screenings_sextant", unique: true
    t.check_constraint "code IS NULL OR (code >= 0 AND code <= 4)", name: "ck_periodontal_screenings_code"
    t.check_constraint "sextant::text = ANY (ARRAY['S1'::text, 'S2'::text, 'S3'::text, 'S4'::text, 'S5'::text, 'S6'::text]::text[])", name: "ck_periodontal_screenings_sextant"
  end

  create_table "periodontal_sites", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.boolean "bleeding", default: false, null: false
    t.uuid "periodontal_chart_id", null: false
    t.integer "probing_depth_mm", limit: 2, null: false
    t.integer "recession_mm", limit: 2, null: false
    t.string "site", limit: 2, null: false
    t.index ["periodontal_chart_id", "site"], name: "idx_periodontal_sites_site", unique: true
    t.check_constraint "probing_depth_mm >= 0 AND probing_depth_mm <= 20", name: "ck_periodontal_sites_probing"
    t.check_constraint "recession_mm >= -10 AND recession_mm <= 20", name: "ck_periodontal_sites_recession"
    t.check_constraint "site::text = ANY (ARRAY['MV'::text, 'V'::text, 'DV'::text, 'ML'::text, 'L'::text, 'DL'::text]::text[])", name: "ck_periodontal_sites_site"
  end

  create_table "pharmacy_settings", id: :smallint, default: nil, force: :cascade do |t|
    t.integer "adjustment_approval_percent", null: false
    t.integer "common_validity_days", null: false
    t.integer "continuous_interval_days", null: false
    t.integer "continuous_validity_days", null: false
    t.integer "expiry_alert_days", null: false
    t.datetime "updated_at", null: false
    t.uuid "updated_by_user_id"
    t.check_constraint "adjustment_approval_percent >= 0 AND adjustment_approval_percent <= 100", name: "ck_pharmacy_settings_adjustment_approval_percent"
    t.check_constraint "common_validity_days >= 1 AND common_validity_days <= 365", name: "ck_pharmacy_settings_common_validity_days"
    t.check_constraint "continuous_interval_days >= 1 AND continuous_interval_days <= 90", name: "ck_pharmacy_settings_continuous_interval_days"
    t.check_constraint "continuous_validity_days >= 1 AND continuous_validity_days <= 365", name: "ck_pharmacy_settings_continuous_validity_days"
    t.check_constraint "expiry_alert_days >= 1 AND expiry_alert_days <= 365", name: "ck_pharmacy_settings_expiry_alert_days"
    t.check_constraint "id = 1", name: "ck_pharmacy_settings_singleton"
  end

  create_table "prescription_items", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.boolean "antimicrobial", default: false, null: false
    t.uuid "catalog_release_id"
    t.integer "catmat_code"
    t.uuid "clinical_document_id", null: false
    t.boolean "continuous", default: false, null: false
    t.datetime "created_at", null: false
    t.text "dosage_instructions", null: false
    t.integer "duration_days"
    t.text "free_text"
    t.uuid "medication_catalog_item_id"
    t.uuid "nursing_protocol_version_item_id"
    t.integer "position", null: false
    t.text "printed_description", null: false
    t.decimal "quantity", precision: 10, scale: 2, null: false
    t.string "quantity_unit", limit: 30, null: false
    t.uuid "reason_problem_id"
    t.string "route", null: false
    t.index ["clinical_document_id", "position"], name: "idx_prescription_items_position", unique: true
    t.index ["medication_catalog_item_id"], name: "index_prescription_items_on_medication_catalog_item_id"
    t.index ["nursing_protocol_version_item_id"], name: "index_prescription_items_on_nursing_protocol_version_item_id"
    t.index ["reason_problem_id"], name: "index_prescription_items_on_reason_problem_id"
    t.check_constraint "(medication_catalog_item_id IS NULL) <> (free_text IS NULL)", name: "ck_prescription_items_source"
    t.check_constraint "(medication_catalog_item_id IS NULL) = (catmat_code IS NULL) AND (medication_catalog_item_id IS NULL) = (catalog_release_id IS NULL)", name: "ck_prescription_items_catalog"
    t.check_constraint "duration_days IS NULL OR duration_days >= 1 AND duration_days <= 365", name: "ck_prescription_items_duration"
    t.check_constraint "position >= 1", name: "ck_prescription_items_position"
    t.check_constraint "quantity > 0::numeric AND quantity <= 9999::numeric", name: "ck_prescription_items_quantity"
    t.check_constraint "route::text = ANY (ARRAY['oral'::text, 'sublingual'::text, 'topical'::text, 'ophthalmic'::text, 'otic'::text, 'nasal'::text, 'inhalation'::text, 'vaginal'::text, 'rectal'::text, 'intramuscular'::text, 'intravenous'::text, 'subcutaneous'::text, 'other'::text])", name: "ck_prescription_items_route"
  end

  create_table "processed_events", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "consumer", null: false
    t.datetime "created_at", null: false
    t.string "event_id", null: false
    t.datetime "processed_at", null: false
    t.datetime "updated_at", null: false
    t.index ["consumer", "event_id"], name: "index_processed_events_on_consumer_and_event_id", unique: true
    t.index ["processed_at"], name: "index_processed_events_on_processed_at"
  end

  create_table "professional_links", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "cbo_code", null: false
    t.datetime "created_at", null: false
    t.string "default_appointment_type_key"
    t.datetime "ended_at"
    t.uuid "ended_by_user_id"
    t.uuid "health_unit_id", null: false
    t.uuid "professional_id", null: false
    t.datetime "started_at", null: false
    t.uuid "started_by_user_id", null: false
    t.index ["ended_by_user_id"], name: "index_professional_links_on_ended_by_user_id"
    t.index ["health_unit_id"], name: "index_professional_links_on_health_unit_id"
    t.index ["professional_id", "health_unit_id", "cbo_code"], name: "idx_professional_links_one_active", unique: true, where: "(ended_at IS NULL)"
    t.index ["professional_id"], name: "index_professional_links_on_professional_id"
    t.index ["started_by_user_id"], name: "index_professional_links_on_started_by_user_id"
    t.check_constraint "(ended_at IS NULL) = (ended_by_user_id IS NULL)", name: "ck_professional_links_ending"
    t.check_constraint "cbo_code::text ~ '^[0-9]{6}$'::text", name: "ck_professional_links_cbo_code"
    t.check_constraint "ended_at IS NULL OR ended_at >= started_at", name: "ck_professional_links_order"
  end

  create_table "professional_shifts", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "cancel_reason"
    t.datetime "cancelled_at"
    t.uuid "cancelled_by_user_id"
    t.datetime "created_at", null: false
    t.uuid "created_by_user_id", null: false
    t.datetime "ends_at", null: false
    t.uuid "professional_id", null: false
    t.uuid "professional_link_id", null: false
    t.uuid "schedule_template_id"
    t.datetime "starts_at", null: false
    t.index ["cancelled_by_user_id"], name: "index_professional_shifts_on_cancelled_by_user_id"
    t.index ["created_by_user_id"], name: "index_professional_shifts_on_created_by_user_id"
    t.index ["professional_id"], name: "index_professional_shifts_on_professional_id"
    t.index ["professional_link_id", "starts_at"], name: "idx_professional_shifts_link_start"
    t.index ["professional_link_id"], name: "index_professional_shifts_on_professional_link_id"
    t.index ["schedule_template_id"], name: "index_professional_shifts_on_schedule_template_id"
    t.check_constraint "cancelled_at IS NULL AND cancelled_by_user_id IS NULL AND cancel_reason IS NULL OR cancelled_at IS NOT NULL AND cancelled_by_user_id IS NOT NULL AND cancel_reason IS NOT NULL AND length(btrim(cancel_reason::text)) > 0", name: "ck_professional_shifts_cancelling"
    t.check_constraint "ends_at > starts_at AND (ends_at - starts_at) <= 'PT24H'::interval", name: "ck_professional_shifts_window"
    t.exclusion_constraint "professional_id WITH =, tsrange(starts_at, ends_at) WITH &&", where: "cancelled_at IS NULL", using: :gist, name: "excl_professional_shifts_overlap"
  end

  create_table "professionals", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "cns", null: false
    t.string "contact_email"
    t.string "council"
    t.string "council_state"
    t.string "cpf"
    t.datetime "created_at", null: false
    t.string "phone"
    t.text "prescriber_address"
    t.string "professional_name", null: false
    t.string "registration_number"
    t.datetime "updated_at", null: false
    t.uuid "user_id", null: false
    t.index ["cns"], name: "idx_professionals_cns", unique: true
    t.index ["cpf"], name: "idx_professionals_cpf", unique: true, where: "(cpf IS NOT NULL)"
    t.index ["council", "council_state", "registration_number"], name: "idx_professionals_registration", unique: true
    t.index ["user_id"], name: "index_professionals_on_user_id", unique: true
    t.check_constraint "council_state::text ~ '^[A-Z]{2}$'::text", name: "ck_professionals_council_state"
    t.check_constraint "num_nonnulls(council, council_state, registration_number) = ANY (ARRAY[0, 3])", name: "ck_professionals_council_all_or_none"
    t.check_constraint "length(btrim(professional_name::text)) > 0", name: "ck_professionals_name"
    t.check_constraint "registration_number::text ~ '^[0-9]{1,10}$'::text", name: "ck_professionals_registration_number"
  end

  create_table "protocol_activations", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "actor_id"
    t.string "actor_kind", null: false
    t.datetime "created_at", null: false
    t.string "kind", null: false
    t.uuid "protocol_definition_id", null: false
    t.text "reason"
    t.index ["protocol_definition_id"], name: "index_protocol_activations_on_protocol_definition_id"
    t.check_constraint "(kind::text = 'baseline'::text) = (actor_id IS NULL)", name: "ck_protocol_activations_baseline_has_no_actor"
    t.check_constraint "(kind::text = 'baseline'::text) = (actor_kind::text = 'system'::text)", name: "ck_protocol_activations_system_is_baseline"
    t.check_constraint "actor_kind::text = ANY (ARRAY['user'::text, 'maintainer'::text, 'system'::text])", name: "ck_protocol_activations_actor_kind"
    t.check_constraint "kind::text <> 'emergency_revert'::text OR reason IS NOT NULL AND length(btrim(reason)) > 0", name: "ck_protocol_activations_revert_reason"
    t.check_constraint "kind::text = ANY (ARRAY['signed'::text, 'emergency_revert'::text, 'baseline'::text])", name: "ck_protocol_activations_kind"
  end

  create_table "protocol_contributions", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "actor_id", null: false
    t.string "actor_kind", null: false
    t.string "content_digest", null: false
    t.datetime "created_at", null: false
    t.uuid "protocol_definition_id", null: false
    t.index ["protocol_definition_id"], name: "index_protocol_contributions_on_protocol_definition_id"
    t.check_constraint "actor_kind::text = ANY (ARRAY['user'::text, 'maintainer'::text])", name: "ck_protocol_contributions_actor_kind"
  end

  create_table "protocol_definitions", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "activated_at"
    t.datetime "created_at", null: false
    t.jsonb "definition", null: false
    t.string "name", null: false
    t.datetime "retired_at"
    t.string "status", default: "draft", null: false
    t.datetime "updated_at", null: false
    t.integer "version", null: false
    t.index "((definition ->> 'kind'::text))", name: "idx_protocol_definitions_one_active_urgency", unique: true, where: "(((status)::text = 'active'::text) AND ((definition ->> 'kind'::text) = 'urgency_classification'::text))"
    t.index ["name", "version"], name: "idx_protocol_definitions_name_version_muni", unique: true
    t.index ["name"], name: "idx_protocol_definitions_one_active_per_name_muni", unique: true, where: "((status)::text = 'active'::text)"
    t.check_constraint "status::text = ANY (ARRAY['draft'::character varying::text, 'in_review'::character varying::text, 'published'::character varying::text, 'active'::character varying::text, 'retired'::character varying::text])", name: "ck_protocol_definitions_status"
  end

  create_table "protocol_signatures", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "content_digest", null: false
    t.datetime "created_at", null: false
    t.uuid "protocol_definition_id", null: false
    t.string "purpose", null: false
    t.uuid "signer_user_id", null: false
    t.index ["protocol_definition_id"], name: "index_protocol_signatures_on_protocol_definition_id"
    t.index ["signer_user_id"], name: "index_protocol_signatures_on_signer_user_id"
    t.check_constraint "purpose::text = ANY (ARRAY['publication'::text, 'activation'::text])", name: "ck_protocol_signatures_purpose"
  end

  create_table "psychosocial_action_participants", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.text "family_name"
    t.uuid "patient_id"
    t.integer "position", limit: 2, null: false
    t.uuid "psychosocial_action_id", null: false
    t.uuid "psychosocial_enrollment_id"
    t.index ["patient_id"], name: "idx_psychosocial_action_participants_patient"
    t.index ["psychosocial_action_id", "position"], name: "idx_psychosocial_action_participants_position", unique: true
    t.index ["psychosocial_enrollment_id"], name: "idx_psychosocial_action_participants_enrollment"
    t.check_constraint "num_nonnulls(patient_id, family_name) = 1 AND (psychosocial_enrollment_id IS NULL OR patient_id IS NOT NULL) AND position >= 1", name: "ck_psychosocial_action_participants_who"
  end

  create_table "psychosocial_actions", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "authorization_number", limit: 13
    t.text "cancel_reason"
    t.datetime "cancelled_at"
    t.uuid "cancelled_by_user_id"
    t.string "cbo_code", limit: 6, null: false
    t.datetime "created_at", null: false
    t.uuid "health_unit_id", null: false
    t.string "instrument", null: false
    t.date "month", null: false
    t.text "notes"
    t.string "origin", default: "manual", null: false
    t.datetime "performed_at", null: false
    t.string "place", null: false
    t.uuid "professional_user_id", null: false
    t.uuid "psychosocial_group_id"
    t.uuid "psychosocial_night_stay_id"
    t.integer "quantity", default: 1, null: false
    t.string "sigtap_code", limit: 10, null: false
    t.index ["health_unit_id", "month"], name: "idx_psychosocial_actions_unit_month"
    t.index ["health_unit_id", "performed_at"], name: "idx_psychosocial_actions_unit_performed"
    t.index ["psychosocial_night_stay_id"], name: "idx_psychosocial_actions_night_stay", where: "(psychosocial_night_stay_id IS NOT NULL)"
    t.check_constraint "(cancelled_at IS NULL) = (cancel_reason IS NULL) AND (cancelled_at IS NULL) = (cancelled_by_user_id IS NULL)", name: "ck_psychosocial_actions_cancel"
    t.check_constraint "EXTRACT(day FROM month) = 1::numeric", name: "ck_psychosocial_actions_month"
    t.check_constraint "instrument::text = ANY (ARRAY['raas_psi'::text, 'bpa_c'::text, 'bpa_i'::text]) AND place::text = ANY (ARRAY['caps'::text, 'territory'::text]) AND origin::text = ANY (ARRAY['manual'::text, 'reception'::text, 'night_stay'::text, 'matrix_support'::text]) AND sigtap_code::text ~ '^[0-9]{10}$'::text AND cbo_code::text ~ '^[0-9]{6}$'::text AND (authorization_number IS NULL OR authorization_number::text ~ '^[0-9]{13}$'::text) AND quantity >= 1 AND quantity <= 999", name: "ck_psychosocial_actions_domains"
  end

  create_table "psychosocial_beds", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.boolean "active", default: true, null: false
    t.datetime "created_at", null: false
    t.uuid "health_unit_id", null: false
    t.string "label", limit: 20, null: false
    t.datetime "updated_at", null: false
    t.uuid "updated_by_user_id", null: false
    t.index ["health_unit_id", "label"], name: "idx_psychosocial_beds_label", unique: true
  end

  create_table "psychosocial_care_plan_alerts", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.uuid "psychosocial_care_plan_id", null: false
    t.index ["psychosocial_care_plan_id"], name: "idx_psychosocial_care_plan_alerts_plan", unique: true
  end

  create_table "psychosocial_care_plans", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.uuid "created_by_user_id", null: false
    t.text "goals", null: false
    t.string "intensity", null: false
    t.text "needs", null: false
    t.uuid "psychosocial_enrollment_id", null: false
    t.date "review_on", null: false
    t.integer "version", null: false
    t.index ["psychosocial_enrollment_id", "version"], name: "idx_psychosocial_care_plans_version", unique: true
    t.check_constraint "version >= 1 AND intensity::text = ANY (ARRAY['intensive'::text, 'semi_intensive'::text, 'non_intensive'::text])", name: "ck_psychosocial_care_plans_domains"
  end

  create_table "psychosocial_enrollments", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.text "cid_main", null: false
    t.text "cid_secondary"
    t.uuid "closed_by_user_id"
    t.date "closed_on"
    t.datetime "created_at", null: false
    t.string "destination", limit: 2
    t.string "esf_cnes", limit: 7
    t.boolean "esf_covered", default: false, null: false
    t.uuid "health_unit_id", null: false
    t.datetime "next_visit_at"
    t.string "origin", limit: 2, null: false
    t.uuid "patient_id", null: false
    t.uuid "psychosocial_reception_id"
    t.uuid "reference_user_id", null: false
    t.date "started_on", null: false
    t.text "substances"
    t.datetime "updated_at", null: false
    t.index ["health_unit_id", "next_visit_at"], name: "idx_psychosocial_enrollments_next_visit"
    t.index ["patient_id", "health_unit_id"], name: "idx_psychosocial_enrollments_open", unique: true, where: "(closed_on IS NULL)"
    t.index ["patient_id"], name: "idx_psychosocial_enrollments_patient"
    t.check_constraint "(closed_on IS NULL) = (destination IS NULL) AND (closed_on IS NULL) = (closed_by_user_id IS NULL) AND (destination IS NULL OR destination::text <> '00'::text)", name: "ck_psychosocial_enrollments_closing"
    t.check_constraint "esf_covered = (esf_cnes IS NOT NULL)", name: "ck_psychosocial_enrollments_esf"
    t.check_constraint "origin::text ~ '^[0-9]{2}$'::text AND (destination IS NULL OR destination::text ~ '^[0-9]{2}$'::text) AND (esf_cnes IS NULL OR esf_cnes::text ~ '^[0-9]{7}$'::text)", name: "ck_psychosocial_enrollments_domains"
  end

  create_table "psychosocial_groups", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.boolean "active", default: true, null: false
    t.integer "capacity", null: false
    t.datetime "created_at", null: false
    t.time "ends_at", null: false
    t.uuid "health_unit_id", null: false
    t.string "kind", null: false
    t.string "name", limit: 120, null: false
    t.uuid "responsible_user_id", null: false
    t.string "sigtap_code", limit: 10, null: false
    t.time "starts_at", null: false
    t.datetime "updated_at", null: false
    t.uuid "updated_by_user_id", null: false
    t.integer "weekday", limit: 2, null: false
    t.index ["health_unit_id", "weekday"], name: "idx_psychosocial_groups_unit_weekday"
    t.check_constraint "ends_at > starts_at", name: "ck_psychosocial_groups_times"
    t.check_constraint "kind::text = ANY (ARRAY['group'::text, 'workshop'::text, 'assembly'::text]) AND sigtap_code::text ~ '^[0-9]{10}$'::text AND weekday >= 1 AND weekday <= 7 AND capacity >= 1 AND capacity <= 100", name: "ck_psychosocial_groups_domains"
  end

  create_table "psychosocial_matrix_cases", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.uuid "created_by_user_id", null: false
    t.uuid "patient_id", null: false
    t.uuid "psychosocial_matrix_support_id", null: false
    t.text "shared_text", null: false
    t.index ["patient_id"], name: "idx_psychosocial_matrix_cases_patient"
    t.index ["psychosocial_matrix_support_id"], name: "idx_psychosocial_matrix_cases_support"
  end

  create_table "psychosocial_matrix_supports", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.uuid "health_team_id", null: false
    t.uuid "health_unit_id", null: false
    t.date "held_on", null: false
    t.uuid "participant_user_ids", null: false, array: true
    t.uuid "psychosocial_action_id", null: false
    t.uuid "recorded_by_user_id", null: false
    t.string "sigtap_code", limit: 10, null: false
    t.text "topic", null: false
    t.index ["health_team_id"], name: "idx_psychosocial_matrix_supports_team"
    t.index ["health_unit_id", "held_on"], name: "idx_psychosocial_matrix_supports_unit_held"
    t.index ["psychosocial_action_id"], name: "idx_psychosocial_matrix_supports_action", unique: true
    t.check_constraint "cardinality(participant_user_ids) >= 1 AND sigtap_code::text ~ '^[0-9]{10}$'::text", name: "ck_psychosocial_matrix_supports_domains"
  end

  create_table "psychosocial_month_closures", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "closed_at", null: false
    t.uuid "closed_by_user_id", null: false
    t.datetime "created_at", null: false
    t.uuid "health_unit_id", null: false
    t.date "month", null: false
    t.text "reopen_reason"
    t.datetime "reopened_at"
    t.uuid "reopened_by_user_id"
    t.index ["health_unit_id", "month"], name: "idx_psychosocial_month_closures_active", unique: true, where: "(reopened_at IS NULL)"
    t.check_constraint "(reopened_at IS NULL) = (reopened_by_user_id IS NULL) AND (reopened_at IS NULL) = (reopen_reason IS NULL)", name: "ck_psychosocial_month_closures_reopen"
    t.check_constraint "EXTRACT(day FROM month) = 1::numeric", name: "ck_psychosocial_month_closures_month"
  end

  create_table "psychosocial_monthly_records", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "closed_at"
    t.date "concluded_on"
    t.datetime "created_at", null: false
    t.string "destination", limit: 2
    t.uuid "health_unit_id", null: false
    t.boolean "homeless"
    t.date "month", null: false
    t.uuid "psychosocial_enrollment_id", null: false
    t.uuid "psychosocial_raas_export_id"
    t.text "snapshot"
    t.string "status", default: "open", null: false
    t.datetime "updated_at", null: false
    t.index ["health_unit_id", "month"], name: "idx_psychosocial_monthly_records_unit_month"
    t.index ["psychosocial_enrollment_id", "month"], name: "idx_psychosocial_monthly_records_month", unique: true
    t.check_constraint "(status::text = 'open'::text) = (snapshot IS NULL)", name: "ck_psychosocial_monthly_records_snapshot"
    t.check_constraint "EXTRACT(day FROM month) = 1::numeric", name: "ck_psychosocial_monthly_records_month"
    t.check_constraint "status::text = ANY (ARRAY['open'::text, 'closed'::text, 'exported'::text]) AND (destination IS NULL OR destination::text ~ '^[0-9]{2}$'::text)", name: "ck_psychosocial_monthly_records_domains"
  end

  create_table "psychosocial_night_stays", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "closed_by_user_id"
    t.datetime "created_at", null: false
    t.text "end_reason"
    t.datetime "ended_at"
    t.datetime "expected_end_at", null: false
    t.uuid "health_unit_id", null: false
    t.uuid "patient_id", null: false
    t.uuid "psychosocial_bed_id", null: false
    t.uuid "psychosocial_enrollment_id", null: false
    t.text "reassessment_reason"
    t.uuid "reassessed_by_user_id"
    t.datetime "started_at", null: false
    t.uuid "started_by_user_id", null: false
    t.datetime "updated_at", null: false
    t.index ["health_unit_id", "started_at"], name: "idx_psychosocial_night_stays_unit_started"
    t.index ["patient_id", "started_at"], name: "idx_psychosocial_night_stays_patient_started"
    t.index ["patient_id"], name: "idx_psychosocial_night_stays_open_patient", unique: true, where: "(ended_at IS NULL)"
    t.check_constraint "(ended_at IS NULL) = (end_reason IS NULL) AND (ended_at IS NULL) = (closed_by_user_id IS NULL)", name: "ck_psychosocial_night_stays_closing"
    t.check_constraint "(reassessment_reason IS NULL) = (reassessed_by_user_id IS NULL)", name: "ck_psychosocial_night_stays_reassessment"
    t.check_constraint "expected_end_at > started_at AND (ended_at IS NULL OR ended_at > started_at)", name: "ck_psychosocial_night_stays_times"
    t.exclusion_constraint "psychosocial_bed_id WITH =, tsrange(started_at, COALESCE(ended_at, 'infinity'::timestamp without time zone)) WITH &&", using: :gist, name: "excl_psychosocial_night_stays_bed"
  end

  create_table "psychosocial_raas_exports", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "billing_period_id", null: false
    t.string "competence", limit: 6, null: false
    t.datetime "created_at", null: false
    t.uuid "created_by_user_id", null: false
    t.text "file_data", null: false
    t.uuid "health_unit_id", null: false
    t.string "layout_version", limit: 20, null: false
    t.date "month", null: false
    t.integer "records_count", null: false
    t.string "sha256", limit: 64, null: false
    t.index ["health_unit_id", "month"], name: "idx_psychosocial_raas_exports_month", unique: true
    t.check_constraint "EXTRACT(day FROM month) = 1::numeric", name: "ck_psychosocial_raas_exports_month"
    t.check_constraint "competence::text ~ '^[0-9]{4}(0[1-9]|1[0-2])$'::text AND sha256::text ~ '^[0-9a-f]{64}$'::text AND records_count >= 0", name: "ck_psychosocial_raas_exports_domains"
  end

  create_table "psychosocial_receptions", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "anonymized_at"
    t.datetime "at", null: false
    t.datetime "created_at", null: false
    t.uuid "health_unit_id", null: false
    t.text "notes"
    t.string "outcome", null: false
    t.uuid "patient_id", null: false
    t.uuid "psychosocial_referral_id"
    t.uuid "recorded_by_user_id", null: false
    t.string "sigtap_code", limit: 10, null: false
    t.index ["health_unit_id", "at"], name: "idx_psychosocial_receptions_unit_at"
    t.index ["patient_id"], name: "idx_psychosocial_receptions_patient"
    t.index ["psychosocial_referral_id"], name: "idx_psychosocial_receptions_referral", unique: true, where: "(psychosocial_referral_id IS NOT NULL)"
    t.check_constraint "outcome::text = ANY (ARRAY['enrolled'::text, 'referred_elsewhere'::text, 'no_follow_up'::text]) AND sigtap_code::text ~ '^[0-9]{10}$'::text", name: "ck_psychosocial_receptions_domains"
  end

  create_table "psychosocial_referrals", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "anonymized_at"
    t.datetime "created_at", null: false
    t.uuid "from_health_unit_id", null: false
    t.uuid "health_unit_id", null: false
    t.uuid "patient_id", null: false
    t.string "priority", null: false
    t.text "reason"
    t.datetime "received_at"
    t.uuid "referred_by_user_id", null: false
    t.string "status", default: "pending", null: false
    t.datetime "updated_at", null: false
    t.index ["health_unit_id", "status", "created_at"], name: "idx_psychosocial_referrals_queue"
    t.index ["patient_id"], name: "idx_psychosocial_referrals_patient"
    t.check_constraint "priority::text = ANY (ARRAY['routine'::text, 'priority'::text]) AND status::text = ANY (ARRAY['pending'::text, 'received'::text])", name: "ck_psychosocial_referrals_domains"
  end

  create_table "psychosocial_settings", id: :smallint, default: nil, force: :cascade do |t|
    t.integer "care_plan_review_days", default: 90, null: false
    t.jsonb "night_limits", default: {"caps_iii" => {"consecutive" => 7, "alternate" => 10, "window_days" => 30}, "caps_ad_iii" => {"total" => 14, "window_days" => 30}, "caps_ad_iv" => {"total" => 14, "window_days" => 30}}, null: false
    t.datetime "updated_at", null: false
    t.uuid "updated_by_user_id"
    t.check_constraint "care_plan_review_days >= 30 AND care_plan_review_days <= 365", name: "ck_psychosocial_settings_review_days"
    t.check_constraint "id = 1", name: "ck_psychosocial_settings_singleton"
    t.check_constraint "jsonb_typeof(night_limits) = 'object'::text", name: "ck_psychosocial_settings_night_limits"
  end

  create_table "rabies_campaigns", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.date "ends_on", null: false
    t.integer "goal_cats", default: 0, null: false
    t.integer "goal_dogs", default: 0, null: false
    t.string "name", null: false
    t.date "starts_on", null: false
    t.string "stage", default: "planned", null: false
    t.datetime "updated_at", null: false
    t.integer "version", default: 1, null: false
    t.integer "year", null: false
    t.index "((true))", name: "idx_rabies_campaigns_open", unique: true, where: "((stage)::text = 'open'::text)"
    t.check_constraint "char_length(name::text) >= 1 AND char_length(name::text) <= 80", name: "ck_rabies_campaigns_name"
    t.check_constraint "goal_dogs >= 0 AND goal_cats >= 0", name: "ck_rabies_campaigns_goals"
    t.check_constraint "stage::text = ANY (ARRAY['planned'::text, 'open'::text, 'closed'::text])", name: "ck_rabies_campaigns_stage"
    t.check_constraint "starts_on <= ends_on", name: "ck_rabies_campaigns_period"
    t.check_constraint "version >= 1", name: "ck_rabies_campaigns_version"
  end

  create_table "rabies_vaccinations", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.text "adverse_note"
    t.boolean "adverse_event", default: false, null: false
    t.uuid "animal_id"
    t.uuid "campaign_id"
    t.text "cancel_reason"
    t.datetime "cancelled_at"
    t.uuid "client_uuid"
    t.datetime "created_at", null: false
    t.uuid "health_unit_id"
    t.uuid "household_id"
    t.string "modality", null: false
    t.uuid "recorded_by_user_id", null: false
    t.string "species", null: false
    t.uuid "stock_lot_id"
    t.date "vaccinated_on", null: false
    t.uuid "vector_product_id", null: false
    t.index ["animal_id", "campaign_id"], name: "idx_rabies_vaccinations_animal_campaign", unique: true, where: "((cancelled_at IS NULL) AND (animal_id IS NOT NULL) AND (campaign_id IS NOT NULL))"
    t.index ["animal_id", "vaccinated_on"], name: "idx_rabies_vaccinations_animal", where: "(animal_id IS NOT NULL)"
    t.index ["campaign_id", "vaccinated_on"], name: "idx_rabies_vaccinations_campaign", where: "(campaign_id IS NOT NULL)"
    t.index ["client_uuid"], name: "idx_rabies_vaccinations_client_uuid", unique: true, where: "(client_uuid IS NOT NULL)"
    t.index ["vaccinated_on"], name: "idx_rabies_vaccinations_day"
    t.check_constraint "(cancelled_at IS NULL) = (cancel_reason IS NULL)", name: "ck_rabies_vaccinations_cancellation"
    t.check_constraint "(modality::text = 'house'::text) = (household_id IS NOT NULL)", name: "ck_rabies_vaccinations_household"
    t.check_constraint "(modality::text = 'routine'::text) = (campaign_id IS NULL)", name: "ck_rabies_vaccinations_campaign"
    t.check_constraint "animal_id IS NOT NULL OR modality::text = 'fixed_post'::text", name: "ck_rabies_vaccinations_animal"
    t.check_constraint "modality::text <> 'house'::text OR health_unit_id IS NULL", name: "ck_rabies_vaccinations_house_unit"
    t.check_constraint "modality::text = ANY (ARRAY['house'::text, 'fixed_post'::text, 'routine'::text])", name: "ck_rabies_vaccinations_modality"
    t.check_constraint "species::text = ANY (ARRAY['dog'::text, 'cat'::text])", name: "ck_rabies_vaccinations_species"
  end

  create_table "regulation_apac_settings", id: { type: :integer, limit: 2, default: nil }, force: :cascade do |t|
    t.string "authorization_moment", default: "before", null: false
    t.datetime "updated_at", null: false
    t.uuid "updated_by_user_id"
    t.integer "version", default: 1, null: false
    t.check_constraint "authorization_moment::text = ANY (ARRAY['before'::text, 'after'::text])", name: "ck_regulation_apac_settings_moment"
    t.check_constraint "id = 1", name: "ck_regulation_apac_settings_singleton"
  end

  create_table "regulation_authorizations", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "authorization_kind", default: "bpa", null: false
    t.uuid "authorized_by_user_id", null: false
    t.uuid "authorizer_professional_id"
    t.string "budget_source", limit: 2
    t.uuid "care_offer_id", null: false
    t.text "ceiling_override_reason"
    t.datetime "created_at", null: false
    t.string "faec_program", limit: 6
    t.string "financing"
    t.uuid "fpo_line_id"
    t.date "month", null: false
    t.string "number", limit: 13
    t.uuid "regulation_request_id", null: false
    t.string "release_reason"
    t.datetime "released_at"
    t.bigint "reserved_cents"
    t.text "skip_reason"
    t.string "stage"
    t.string "valid_from_competence", limit: 6
    t.string "valid_until_competence", limit: 6
    t.index ["care_offer_id"], name: "idx_regulation_authorizations_used", where: "(released_at IS NULL)"
    t.index ["number"], name: "idx_regulation_authorizations_number", unique: true, where: "(number IS NOT NULL)"
    t.index ["regulation_request_id"], name: "index_regulation_authorizations_on_regulation_request_id"
    t.check_constraint "(financing IS NOT NULL AND financing::text = 'credits'::text) = (budget_source IS NOT NULL) AND (budget_source IS NULL OR (budget_source::text = ANY (ARRAY['01'::text, '02'::text, '03'::text, '04'::text])))", name: "ck_regulation_authorizations_budget_source"
    t.check_constraint "(fpo_line_id IS NULL) = (reserved_cents IS NULL) AND (reserved_cents IS NULL OR reserved_cents >= 0)", name: "ck_regulation_authorizations_reservation"
    t.check_constraint "(released_at IS NULL) = (release_reason IS NULL)", name: "ck_regulation_authorizations_released"
    t.check_constraint "(valid_from_competence IS NULL OR valid_from_competence::text ~ '^[0-9]{4}(0[1-9]|1[0-2])$'::text) AND (valid_until_competence IS NULL OR valid_until_competence::text ~ '^[0-9]{4}(0[1-9]|1[0-2])$'::text)", name: "ck_regulation_authorizations_competences"
    t.check_constraint "authorization_kind::text <> 'bpa'::text OR stage IS NULL AND number IS NULL", name: "ck_regulation_authorizations_bpa"
    t.check_constraint "authorization_kind::text = ANY (ARRAY['bpa'::text, 'apac'::text, 'oci'::text, 'aih'::text])", name: "ck_regulation_authorizations_authorization_kind"
    t.check_constraint "financing IS NULL OR (financing::text = ANY (ARRAY['mac'::text, 'faec'::text, 'credits'::text, 'other'::text]))", name: "ck_regulation_authorizations_financing"
    t.check_constraint "financing IS NULL OR financing::text <> 'faec'::text OR faec_program IS NOT NULL", name: "ck_regulation_authorizations_faec_program"
    t.check_constraint "number IS NULL OR number::text ~ '^[0-9]{13}$'::text", name: "ck_regulation_authorizations_number"
    t.check_constraint "number IS NULL OR stage::text = 'issued'::text", name: "ck_regulation_authorizations_issued"
    t.check_constraint "release_reason IS NULL OR (release_reason::text = ANY (ARRAY['cancelled'::text, 'citizen_cancelled'::text, 'unit_dismissed'::text, 'consent_revoked'::text]))", name: "ck_regulation_authorizations_release_reason"
    t.check_constraint "stage IS NULL OR (stage::text = ANY (ARRAY['issued'::text, 'awaiting_review'::text, 'review_denied'::text]))", name: "ck_regulation_authorizations_stage"
  end

  create_table "regulation_laudos", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.text "character"
    t.text "cid_principal", null: false
    t.text "cid_secondary"
    t.text "clinic"
    t.text "clinical_summary", null: false
    t.datetime "created_at", null: false
    t.text "findings"
    t.uuid "regulation_request_id", null: false
    t.datetime "updated_at", null: false
    t.integer "version", default: 1, null: false
    t.index ["regulation_request_id"], name: "idx_regulation_laudos_request", unique: true
    t.check_constraint "version >= 1", name: "ck_regulation_laudos_version"
  end

  create_table "regulation_request_events", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "by_user_id"
    t.uuid "care_provider_id"
    t.datetime "created_at", null: false
    t.timestamptz "ends_at"
    t.text "reason"
    t.uuid "regulation_request_id", null: false
    t.timestamptz "scheduled_at"
    t.string "status", null: false
    t.index ["regulation_request_id"], name: "index_regulation_request_events_on_regulation_request_id"
    t.check_constraint "status::text = ANY (ARRAY['pending'::text, 'returned'::text, 'authorized'::text, 'scheduled'::text, 'completed'::text, 'missed'::text, 'denied'::text, 'cancelled'::text, 'closed'::text, 'external'::text, 'review_denied'::text])", name: "ck_regulation_request_events_status"
  end

  create_table "regulation_requested_procedures", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.date "performed_at"
    t.uuid "performed_by_user_id"
    t.uuid "performed_procedure_id"
    t.string "performed_source"
    t.integer "quantity", null: false
    t.uuid "regulation_request_id", null: false
    t.string "role", null: false
    t.string "sigtap_code", limit: 10, null: false
    t.datetime "updated_at", null: false
    t.index ["performed_procedure_id"], name: "idx_regulation_requested_procedures_performed", unique: true, where: "(performed_procedure_id IS NOT NULL)"
    t.index ["regulation_request_id", "sigtap_code"], name: "idx_regulation_requested_procedures_code", unique: true
    t.index ["regulation_request_id"], name: "idx_regulation_requested_procedures_principal", unique: true, where: "((role)::text = 'principal'::text)"
    t.check_constraint "(performed_source IS NULL OR (performed_source::text = ANY (ARRAY['performed_procedure'::text, 'manual'::text]))) AND (performed_at IS NULL) = (performed_source IS NULL) AND (performed_source IS NOT NULL AND performed_source::text = 'performed_procedure'::text) = (performed_procedure_id IS NOT NULL)", name: "ck_regulation_requested_procedures_performed"
    t.check_constraint "quantity >= 1 AND quantity <= 999", name: "ck_regulation_requested_procedures_quantity"
    t.check_constraint "role::text = ANY (ARRAY['principal'::text, 'secondary'::text])", name: "ck_regulation_requested_procedures_role"
  end

  create_table "regulation_requests", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "addendum_id"
    t.uuid "appointment_request_id"
    t.string "authorization_kind", default: "bpa", null: false
    t.uuid "care_provider_id"
    t.text "ciap2"
    t.text "cid10"
    t.string "color"
    t.text "color_reason"
    t.uuid "consultation_id", null: false
    t.datetime "created_at", null: false
    t.date "due_on"
    t.string "external_number", limit: 30
    t.string "external_system"
    t.text "justification", null: false
    t.integer "misses", default: 0, null: false
    t.timestamptz "oci_closed_at"
    t.string "oci_exit_reason", limit: 3
    t.string "oci_outcome"
    t.uuid "patient_id", null: false
    t.timestamptz "requested_at"
    t.string "requester_cbo", limit: 6, null: false
    t.uuid "requester_unit_id", null: false
    t.uuid "requester_user_id", null: false
    t.text "schedule_notes"
    t.string "schedule_place", limit: 200
    t.timestamptz "scheduled_at"
    t.boolean "state_regulated", default: false, null: false
    t.string "status", null: false
    t.string "suggested_color", null: false
    t.string "target_code", limit: 10, null: false
    t.string "target_name", limit: 250, null: false
    t.string "target_type", null: false
    t.datetime "updated_at", null: false
    t.integer "version", default: 1, null: false
    t.index ["appointment_request_id"], name: "idx_regulation_requests_appointment_request", unique: true, where: "(appointment_request_id IS NOT NULL)"
    t.index ["care_provider_id"], name: "idx_regulation_requests_care_provider", where: "(care_provider_id IS NOT NULL)"
    t.index ["consultation_id"], name: "index_regulation_requests_on_consultation_id"
    t.index ["patient_id"], name: "index_regulation_requests_on_patient_id"
    t.index ["requester_unit_id", "status"], name: "idx_regulation_requests_unit_status"
    t.index ["status", "target_type", "target_code", "requested_at"], name: "idx_regulation_requests_queue"
    t.check_constraint "(external_system IS NULL) = (external_number IS NULL)", name: "ck_regulation_requests_external_number"
    t.check_constraint "(status::text = 'draft'::text) = (due_on IS NULL)", name: "ck_regulation_requests_due_on"
    t.check_constraint "(status::text = 'draft'::text) = (requested_at IS NULL)", name: "ck_regulation_requests_requested_at"
    t.check_constraint "(oci_outcome IS NULL) = (oci_exit_reason IS NULL) AND (oci_outcome IS NULL) = (oci_closed_at IS NULL) AND (oci_outcome IS NULL OR authorization_kind::text = 'oci'::text)", name: "ck_regulation_requests_oci_close"
    t.check_constraint "authorization_kind::text = 'bpa'::text OR target_type::text = 'procedure'::text", name: "ck_regulation_requests_kind_target"
    t.check_constraint "authorization_kind::text = ANY (ARRAY['bpa'::text, 'apac'::text, 'oci'::text, 'aih'::text])", name: "ck_regulation_requests_authorization_kind"
    t.check_constraint "color IS NULL OR color::text = ANY (ARRAY['red'::text, 'yellow'::text, 'green'::text, 'blue'::text])", name: "ck_regulation_requests_color"
    t.check_constraint "external_system IS NULL OR external_system::text = ANY (ARRAY['sisreg'::text, 'care'::text, 'cross'::text, 'other'::text])", name: "ck_regulation_requests_external_system"
    t.check_constraint "misses >= 0 AND misses <= 2", name: "ck_regulation_requests_misses"
    t.check_constraint "oci_outcome IS NULL OR (oci_outcome::text = ANY (ARRAY['concluded'::text, 'not_concluded'::text]))", name: "ck_regulation_requests_oci_outcome"
    t.check_constraint "status::text = ANY (ARRAY['draft'::text, 'pending'::text, 'returned'::text, 'authorized'::text, 'scheduled'::text, 'completed'::text, 'denied'::text, 'cancelled'::text, 'closed'::text, 'external'::text])", name: "ck_regulation_requests_status"
    t.check_constraint "suggested_color::text = ANY (ARRAY['red'::text, 'yellow'::text, 'green'::text, 'blue'::text])", name: "ck_regulation_requests_suggested_color"
    t.check_constraint "target_type::text = ANY (ARRAY['specialty'::text, 'procedure'::text])", name: "ck_regulation_requests_target_type"
    t.check_constraint "version >= 1", name: "ck_regulation_requests_version"
  end

  create_table "regulation_risk_deadlines", primary_key: "color", id: :string, force: :cascade do |t|
    t.integer "days", null: false
    t.datetime "updated_at", null: false
    t.uuid "updated_by_user_id"
    t.check_constraint "color::text = ANY (ARRAY['red'::text, 'yellow'::text, 'green'::text, 'blue'::text])", name: "ck_regulation_risk_deadlines_color"
    t.check_constraint "days >= 1 AND days <= 365", name: "ck_regulation_risk_deadlines_days"
  end

  create_table "regulation_rnds_deliveries", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "accepted_at"
    t.string "digest", limit: 64
    t.text "error_codes", default: [], null: false, array: true
    t.integer "http_status"
    t.string "kind", null: false
    t.string "mira_status"
    t.text "payload"
    t.uuid "regulation_rnds_sync_id", null: false
    t.string "rnds_id", limit: 100
    t.datetime "sent_at", null: false
    t.timestamptz "unanswered_closed_at"
    t.index ["regulation_rnds_sync_id", "sent_at"], name: "idx_regulation_rnds_deliveries_sync"
    t.check_constraint "kind::text = ANY (ARRAY['create'::text, 'replace'::text, 'delete'::text])", name: "ck_regulation_rnds_deliveries_kind"
    t.check_constraint "mira_status IS NULL OR mira_status::text = ANY (ARRAY['pending'::text, 'booked'::text, 'attended'::text, 'cancelled'::text, 'absence'::text, 'excluded'::text, 'returned-to-requester'::text])", name: "ck_regulation_rnds_deliveries_mira_status"
  end

  create_table "regulation_rnds_settings", id: :smallint, default: nil, force: :cascade do |t|
    t.jsonb "priority_by_color", default: {"red" => "urgent", "yellow" => "routine", "green" => "routine", "blue" => "routine"}, null: false
    t.boolean "send_external", default: false, null: false
    t.jsonb "specialty_sigtap", default: {}, null: false
    t.datetime "updated_at", null: false
    t.uuid "updated_by_user_id"
    t.integer "version", default: 1, null: false
    t.check_constraint "id = 1", name: "ck_regulation_rnds_settings_singleton"
  end

  create_table "regulation_rnds_syncs", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.integer "attempts", default: 0, null: false
    t.text "blocked_reasons", default: [], null: false, array: true
    t.string "bundle_identifier", limit: 64, null: false
    t.datetime "claimed_at"
    t.datetime "created_at", null: false
    t.string "desired_digest", limit: 64
    t.string "desired_status"
    t.datetime "enqueued_at", null: false
    t.boolean "initial_load", default: false, null: false
    t.datetime "last_accepted_at"
    t.text "last_error_codes", default: [], null: false, array: true
    t.string "last_rnds_id", limit: 100
    t.datetime "next_attempt_at"
    t.jsonb "pending_steps", default: [], null: false
    t.uuid "regulation_request_id", null: false
    t.timestamptz "retry_window_started_at"
    t.string "sent_digest", limit: 64
    t.string "sent_status"
    t.string "status", null: false
    t.datetime "updated_at", null: false
    t.index ["bundle_identifier"], name: "idx_regulation_rnds_syncs_bundle_identifier", unique: true
    t.index ["regulation_request_id"], name: "index_regulation_rnds_syncs_on_regulation_request_id", unique: true
    t.index ["status", "next_attempt_at"], name: "idx_regulation_rnds_syncs_due", where: "((status)::text = ANY (ARRAY['queued'::text, 'blocked'::text, 'sending'::text]))"
    t.check_constraint "bundle_identifier::text ~ '^[A-Za-z0-9_-]{1,64}$'::text", name: "ck_regulation_rnds_syncs_bundle_identifier"
    t.check_constraint "desired_status IS NULL OR desired_status::text = ANY (ARRAY['pending'::text, 'booked'::text, 'attended'::text, 'cancelled'::text, 'absence'::text, 'excluded'::text, 'returned-to-requester'::text])", name: "ck_regulation_rnds_syncs_desired_status"
    t.check_constraint "sent_status IS NULL OR sent_status::text = ANY (ARRAY['pending'::text, 'booked'::text, 'attended'::text, 'cancelled'::text, 'absence'::text, 'excluded'::text, 'returned-to-requester'::text])", name: "ck_regulation_rnds_syncs_sent_status"
    t.check_constraint "status::text = ANY (ARRAY['idle'::text, 'queued'::text, 'sending'::text, 'blocked'::text, 'rejected'::text, 'failed'::text, 'excluded'::text, 'erased'::text])", name: "ck_regulation_rnds_syncs_status"
  end

  create_table "report_snapshots", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.datetime "expires_at"
    t.jsonb "outcome", null: false
    t.jsonb "payload", null: false
    t.uuid "protocol_definition_id", null: false
    t.string "signature", null: false
    t.string "token", null: false
    t.uuid "triage_id", null: false
    t.datetime "updated_at", null: false
    t.index ["expires_at"], name: "index_report_snapshots_on_expires_at"
    t.index ["protocol_definition_id"], name: "index_report_snapshots_on_protocol_definition_id"
    t.index ["token"], name: "index_report_snapshots_on_token", unique: true
    t.index ["triage_id"], name: "idx_report_snapshots_one_per_triagem", unique: true
    t.index ["triage_id"], name: "index_report_snapshots_on_triage_id"
  end

  create_table "rnds_outbox", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "accepted_at"
    t.integer "attempts", default: 0, null: false
    t.string "block_reason"
    t.datetime "created_at", null: false
    t.datetime "deadline_at", null: false
    t.string "error", limit: 200
    t.datetime "first_attempt_at"
    t.datetime "identity_checked_at"
    t.uuid "immunization_id", null: false
    t.string "kind", null: false
    t.datetime "last_attempted_at"
    t.datetime "next_attempt_at", null: false
    t.text "payload"
    t.string "rnds_id", limit: 100
    t.datetime "sent_at"
    t.string "status", default: "pending", null: false
    t.datetime "updated_at", null: false
    t.index ["deadline_at"], name: "idx_rnds_outbox_deadline"
    t.index ["immunization_id", "kind"], name: "idx_rnds_outbox_immunization", unique: true
    t.index ["status", "next_attempt_at"], name: "idx_rnds_outbox_due"
    t.check_constraint "(status::text = 'accepted'::text) = (accepted_at IS NOT NULL)", name: "ck_rnds_outbox_accepted_at"
    t.check_constraint "(status::text = 'blocked'::text) = (block_reason IS NOT NULL) AND (block_reason IS NULL OR block_reason::text = ANY (ARRAY['professional_cns_not_in_cnes'::text, 'patient_identity_unverified'::text, 'patient_without_cns_or_cpf'::text]))", name: "ck_rnds_outbox_block"
    t.check_constraint "attempts >= 0", name: "ck_rnds_outbox_attempts"
    t.check_constraint "kind::text = ANY (ARRAY['application'::text, 'cancellation'::text])", name: "ck_rnds_outbox_kind"
    t.check_constraint "status::text <> 'accepted'::text OR payload IS NULL", name: "ck_rnds_outbox_payload_accepted"
    t.check_constraint "status::text = ANY (ARRAY['pending'::text, 'sending'::text, 'accepted'::text, 'rejected'::text, 'failed'::text, 'blocked'::text])", name: "ck_rnds_outbox_status"
  end

  create_table "schedule_templates", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.boolean "active", default: true, null: false
    t.jsonb "blocks", default: [], null: false
    t.datetime "created_at", null: false
    t.integer "fit_in_limit", default: 2, null: false
    t.string "name", null: false
    t.datetime "updated_at", null: false
    t.check_constraint "fit_in_limit >= 0 AND fit_in_limit <= 20", name: "ck_schedule_templates_fit_in_limit"
    t.check_constraint "jsonb_typeof(blocks) = 'array'::text", name: "ck_schedule_templates_blocks"
  end

  create_table "screening_revisions", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "by_user_id", null: false
    t.integer "capillary_glucose"
    t.string "ciap2_code", limit: 3, null: false
    t.uuid "ciap2_release_id", null: false
    t.text "color_change_reason"
    t.text "complaint_note"
    t.datetime "created_at", null: false
    t.integer "diastolic"
    t.string "final_color", null: false
    t.string "glucose_moment"
    t.integer "heart_rate"
    t.integer "height_cm"
    t.integer "matched_rules", default: [], null: false, array: true
    t.integer "pain_score"
    t.integer "respiratory_rate"
    t.uuid "rule_protocol_definition_id"
    t.uuid "screening_id", null: false
    t.integer "spo2"
    t.string "suggested_color"
    t.integer "systolic"
    t.decimal "temperature_c", precision: 3, scale: 1
    t.decimal "weight_kg", precision: 5, scale: 2
    t.index ["by_user_id"], name: "index_screening_revisions_on_by_user_id"
    t.index ["screening_id"], name: "index_screening_revisions_on_screening_id"
    t.check_constraint "(systolic IS NULL AND diastolic IS NULL) OR (systolic IS NOT NULL AND diastolic IS NOT NULL AND diastolic < systolic)", name: "ck_screening_revisions_bp"
    t.check_constraint "ciap2_code::text ~ '^[A-Z][0-9]{2}$'::text", name: "ck_screening_revisions_ciap2"
    t.check_constraint "suggested_color IS NULL OR final_color::text = suggested_color::text OR color_change_reason IS NOT NULL", name: "ck_screening_revisions_color_change"
    t.check_constraint "color_change_reason IS NULL OR length(btrim(color_change_reason)) BETWEEN 10 AND 500", name: "ck_screening_revisions_color_change_reason"
    t.check_constraint "complaint_note IS NULL OR length(complaint_note) <= 500", name: "ck_screening_revisions_complaint_note"
    t.check_constraint "diastolic IS NULL OR diastolic BETWEEN 20 AND 200", name: "ck_screening_revisions_diastolic"
    t.check_constraint "final_color::text = ANY (ARRAY['red'::text, 'yellow'::text, 'green'::text, 'blue'::text])", name: "ck_screening_revisions_final_color"
    t.check_constraint "(capillary_glucose IS NULL AND glucose_moment IS NULL) OR (capillary_glucose IS NOT NULL AND glucose_moment IS NOT NULL AND capillary_glucose BETWEEN 10 AND 800 AND glucose_moment::text = ANY (ARRAY['fasting'::text, 'postprandial'::text, 'random'::text]))", name: "ck_screening_revisions_glucose"
    t.check_constraint "heart_rate IS NULL OR heart_rate BETWEEN 20 AND 250", name: "ck_screening_revisions_heart_rate"
    t.check_constraint "height_cm IS NULL OR height_cm BETWEEN 30 AND 250", name: "ck_screening_revisions_height"
    t.check_constraint "pain_score IS NULL OR pain_score BETWEEN 0 AND 10", name: "ck_screening_revisions_pain_score"
    t.check_constraint "respiratory_rate IS NULL OR respiratory_rate BETWEEN 4 AND 80", name: "ck_screening_revisions_respiratory_rate"
    t.check_constraint "spo2 IS NULL OR spo2 BETWEEN 50 AND 100", name: "ck_screening_revisions_spo2"
    t.check_constraint "suggested_color IS NULL OR suggested_color::text = ANY (ARRAY['red'::text, 'yellow'::text, 'green'::text, 'blue'::text])", name: "ck_screening_revisions_suggested_color"
    t.check_constraint "systolic IS NULL OR systolic BETWEEN 50 AND 300", name: "ck_screening_revisions_systolic"
    t.check_constraint "temperature_c IS NULL OR temperature_c BETWEEN 30 AND 45", name: "ck_screening_revisions_temperature"
    t.check_constraint "weight_kg IS NULL OR weight_kg BETWEEN 0.5 AND 400", name: "ck_screening_revisions_weight"
  end

  create_table "screenings", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "appointment_request_id"
    t.uuid "attendance_id", null: false
    t.string "cbo_code", null: false
    t.datetime "completed_at"
    t.datetime "created_at", null: false
    t.uuid "current_revision_id"
    t.string "destination"
    t.text "orientation_note"
    t.uuid "professional_link_id", null: false
    t.datetime "started_at", null: false
    t.uuid "started_by_user_id", null: false
    t.string "status", default: "in_progress", null: false
    t.datetime "updated_at", null: false
    t.index ["appointment_request_id"], name: "index_screenings_on_appointment_request_id"
    t.index ["attendance_id"], name: "index_screenings_on_attendance_id", unique: true
    t.index ["professional_link_id"], name: "index_screenings_on_professional_link_id"
    t.index ["started_by_user_id"], name: "index_screenings_on_started_by_user_id"
    t.index ["status"], name: "index_screenings_on_status"
    t.check_constraint "cbo_code::text ~ '^[0-9]{6}$'::text", name: "ck_screenings_cbo_code"
    t.check_constraint "(status::text = 'completed'::text) = (completed_at IS NOT NULL AND destination IS NOT NULL AND current_revision_id IS NOT NULL)", name: "ck_screenings_completion"
    t.check_constraint "destination IS NULL OR destination::text = ANY (ARRAY['same_day'::text, 'schedule'::text, 'oriented'::text, 'referred'::text])", name: "ck_screenings_destination"
    t.check_constraint "(destination IS DISTINCT FROM 'oriented' AND orientation_note IS NULL) OR (destination IS NOT DISTINCT FROM 'oriented' AND orientation_note IS NOT NULL AND length(btrim(orientation_note)) BETWEEN 1 AND 500)", name: "ck_screenings_orientation"
    t.check_constraint "(destination IS NOT DISTINCT FROM 'schedule') = (appointment_request_id IS NOT NULL)", name: "ck_screenings_schedule"
    t.check_constraint "status::text = ANY (ARRAY['in_progress'::text, 'completed'::text, 'abandoned'::text])", name: "ck_screenings_status"
  end

  create_table "sessions", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "ip_address"
    t.datetime "mfa_verified_at"
    t.uuid "operator_id"
    t.datetime "updated_at", null: false
    t.string "user_agent"
    t.uuid "user_id"
    t.index ["operator_id"], name: "index_sessions_on_operator_id"
    t.index ["user_id"], name: "index_sessions_on_user_id"
    t.check_constraint "(user_id IS NULL) <> (operator_id IS NULL)", name: "ck_sessions_exactly_one_actor"
  end

  create_table "shelter_stays", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "adopter_patient_id"
    t.uuid "animal_id", null: false
    t.uuid "bite_observation_id"
    t.datetime "created_at", null: false
    t.date "entered_on", null: false
    t.string "entry_kind", null: false
    t.string "exit_kind"
    t.date "exited_on"
    t.uuid "health_unit_id", null: false
    t.datetime "updated_at", null: false
    t.integer "version", default: 1, null: false
    t.index ["animal_id", "entered_on"], name: "idx_shelter_stays_animal"
    t.index ["animal_id"], name: "idx_shelter_stays_open", unique: true, where: "(exited_on IS NULL)"
    t.index ["bite_observation_id"], name: "idx_shelter_stays_observation", where: "(bite_observation_id IS NOT NULL)"
    t.index ["health_unit_id", "entered_on"], name: "idx_shelter_stays_unit"
    t.check_constraint "(exit_kind IS NULL) = (exited_on IS NULL)", name: "ck_shelter_stays_exit"
    t.check_constraint "adopter_patient_id IS NULL OR exit_kind::text = 'adopted'::text", name: "ck_shelter_stays_adopter"
    t.check_constraint "bite_observation_id IS NULL OR entry_kind::text = 'observation'::text", name: "ck_shelter_stays_observation"
    t.check_constraint "entry_kind::text = ANY (ARRAY['collection'::text, 'voluntary_surrender'::text, 'observation'::text, 'other'::text])", name: "ck_shelter_stays_entry_kind"
    t.check_constraint "exit_kind IS NULL OR (exit_kind::text = ANY (ARRAY['returned'::text, 'adopted'::text, 'death'::text, 'euthanasia'::text, 'transferred'::text]))", name: "ck_shelter_stays_exit_kind_list"
    t.check_constraint "exited_on IS NULL OR exited_on >= entered_on", name: "ck_shelter_stays_period"
    t.check_constraint "version >= 1", name: "ck_shelter_stays_version"
  end

  create_table "signature_oauth_states", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.text "code_verifier", null: false
    t.datetime "consumed_at"
    t.datetime "created_at", null: false
    t.datetime "expires_at", null: false
    t.string "provider", null: false
    t.string "purpose", null: false
    t.uuid "request_ids", default: [], null: false, array: true
    t.string "return_to", default: "/", null: false
    t.uuid "user_id", null: false
    t.index ["expires_at"], name: "index_signature_oauth_states_on_expires_at"
    t.index ["user_id"], name: "index_signature_oauth_states_on_user_id"
    t.check_constraint "((purpose)::text = 'batch'::text) = (cardinality(request_ids) > 0) AND cardinality(request_ids) <= 50", name: "ck_signature_oauth_states_batch"
    t.check_constraint "provider::text = ANY (ARRAY['vidaas'::text, 'birdid'::text, 'safeid'::text, 'neoid'::text, 'remoteid'::text, 'simulated'::text, 'sncr'::text, 'sncr_simulated'::text])", name: "ck_signature_oauth_states_provider"
    t.check_constraint "purpose::text = ANY (ARRAY['link'::text, 'session'::text, 'batch'::text, 'sncr_rce'::text, 'sncr_ret'::text])", name: "ck_signature_oauth_states_purpose"
    t.check_constraint "(return_to)::text ~ '^/([^/\\\\][^\\\\]*)?$'::text", name: "ck_signature_oauth_states_return_to"
  end

  create_table "signature_requests", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.integer "attempts", default: 0, null: false
    t.uuid "author_user_id", null: false
    t.uuid "consultation_id"
    t.datetime "created_at", null: false
    t.uuid "document_id", null: false
    t.string "document_type", null: false
    t.string "reason_code"
    t.datetime "resolved_at"
    t.text "return_note"
    t.string "status", default: "pending", null: false
    t.datetime "updated_at", null: false
    t.index ["author_user_id", "status", "created_at"], name: "idx_signature_requests_queue"
    t.index ["consultation_id"], name: "index_signature_requests_on_consultation_id"
    t.index ["document_type", "document_id"], name: "idx_signature_requests_document", unique: true
    t.check_constraint "document_type::text = 'LabReport'::text AND consultation_id IS NULL OR (document_type::text = ANY (ARRAY['Consultation'::text, 'ConsultationAddendum'::text, 'RegulationLaudo'::text])) AND consultation_id IS NOT NULL OR document_type::text = 'ClinicalDocument'::text", name: "ck_signature_requests_consultation"
    t.check_constraint "attempts >= 0", name: "ck_signature_requests_attempts"
    t.check_constraint "document_type::text = ANY (ARRAY['Consultation'::text, 'ConsultationAddendum'::text, 'ClinicalDocument'::text, 'LabReport'::text, 'RegulationLaudo'::text])", name: "ck_signature_requests_document_type"
    t.check_constraint "reason_code IS NULL OR reason_code::text = ANY (ARRAY['no_session'::text, 'session_expired'::text, 'provider_unavailable'::text, 'provider_rejected'::text, 'signer_unavailable'::text, 'verification_failed'::text, 'certificate_expired'::text, 'certificate_revoked'::text, 'certificate_cpf_mismatch'::text, 'feature_disabled'::text, 'user_request'::text, 'document_cancelled'::text])", name: "ck_signature_requests_reason"
    t.check_constraint "(status::text = ANY (ARRAY['signed'::text, 'returned_to_paper'::text])) = (resolved_at IS NOT NULL)", name: "ck_signature_requests_resolution"
    t.check_constraint "(status)::text = 'returned_to_paper'::text OR return_note IS NULL", name: "ck_signature_requests_return_note"
    t.check_constraint "status::text = ANY (ARRAY['pending'::text, 'signed'::text, 'failed'::text, 'returned_to_paper'::text])", name: "ck_signature_requests_status"
  end

  create_table "signature_sessions", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.text "access_token", null: false
    t.datetime "created_at", null: false
    t.datetime "expires_at", null: false
    t.string "provider", null: false
    t.string "scope", null: false
    t.uuid "signer_certificate_id", null: false
    t.datetime "started_at", null: false
    t.string "status", default: "active", null: false
    t.datetime "updated_at", null: false
    t.uuid "user_id", null: false
    t.index ["signer_certificate_id"], name: "index_signature_sessions_on_signer_certificate_id"
    t.index ["user_id"], name: "idx_signature_sessions_one_active", unique: true, where: "((status)::text = 'active'::text)"
    t.check_constraint "expires_at > started_at AND expires_at <= (started_at + '12:00:00'::interval)", name: "ck_signature_sessions_lifetime"
    t.check_constraint "provider::text = ANY (ARRAY['vidaas'::text, 'birdid'::text, 'safeid'::text, 'neoid'::text, 'remoteid'::text, 'simulated'::text])", name: "ck_signature_sessions_provider"
    t.check_constraint "scope::text = 'signature_session'::text", name: "ck_signature_sessions_scope"
    t.check_constraint "status::text = ANY (ARRAY['active'::text, 'expired'::text, 'revoked'::text])", name: "ck_signature_sessions_status"
  end

  create_table "signatures", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.text "cades", null: false
    t.text "canonical_json", null: false
    t.string "canonical_sha256", null: false
    t.datetime "created_at", null: false
    t.uuid "document_id", null: false
    t.string "document_type", null: false
    t.string "last_verification", null: false
    t.datetime "last_verification_at", null: false
    t.string "last_verification_reasons", default: [], null: false, array: true
    t.string "pdf_sha256", null: false
    t.string "policy", default: "AD-RB", null: false
    t.string "policy_oid", null: false
    t.string "provider", null: false
    t.datetime "signed_at", null: false
    t.text "signed_pdf", null: false
    t.uuid "signature_request_id", null: false
    t.uuid "signer_certificate_id", null: false
    t.text "signer_cpf", null: false
    t.text "validation_material", null: false
    t.index ["document_type", "document_id"], name: "idx_signatures_document", unique: true
    t.index ["last_verification"], name: "index_signatures_on_last_verification"
    t.index ["signature_request_id"], name: "index_signatures_on_signature_request_id", unique: true
    t.index ["signer_certificate_id"], name: "index_signatures_on_signer_certificate_id"
    t.check_constraint "document_type::text = ANY (ARRAY['Consultation'::text, 'ConsultationAddendum'::text, 'ClinicalDocument'::text, 'LabReport'::text, 'RegulationLaudo'::text])", name: "ck_signatures_document_type"
    t.check_constraint "last_verification::text = ANY (ARRAY['valid'::text, 'invalid'::text, 'indeterminate'::text])", name: "ck_signatures_verification"
    t.check_constraint "policy::text = ANY (ARRAY['AD-RB'::text, 'AD-RT'::text])", name: "ck_signatures_policy"
    t.check_constraint "provider::text = ANY (ARRAY['vidaas'::text, 'birdid'::text, 'safeid'::text, 'neoid'::text, 'remoteid'::text, 'simulated'::text])", name: "ck_signatures_provider"
    t.check_constraint "(canonical_sha256)::text ~ '^[0-9a-f]{64}$'::text AND (pdf_sha256)::text ~ '^[0-9a-f]{64}$'::text", name: "ck_signatures_sha256"
  end

  create_table "signer_certificates", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "certificate_alias", null: false
    t.text "certificate_der", null: false
    t.datetime "created_at", null: false
    t.text "issuer_dn", null: false
    t.string "link_check_reasons", default: [], null: false, array: true
    t.string "link_check_status", default: "valid", null: false
    t.datetime "not_after", null: false
    t.datetime "not_before", null: false
    t.string "provider", null: false
    t.string "serial_number", null: false
    t.string "status", default: "active", null: false
    t.text "subject_cpf", null: false
    t.datetime "updated_at", null: false
    t.uuid "user_id", null: false
    t.index ["user_id"], name: "idx_signer_certificates_one_active", unique: true, where: "((status)::text = 'active'::text)"
    t.index ["user_id"], name: "index_signer_certificates_on_user_id"
    t.check_constraint "not_after > not_before", name: "ck_signer_certificates_validity"
    t.check_constraint "link_check_status::text = ANY (ARRAY['valid'::text, 'indeterminate'::text])", name: "ck_signer_certificates_link_check"
    t.check_constraint "provider::text = ANY (ARRAY['vidaas'::text, 'birdid'::text, 'safeid'::text, 'neoid'::text, 'remoteid'::text, 'simulated'::text])", name: "ck_signer_certificates_provider"
    t.check_constraint "status::text = ANY (ARRAY['active'::text, 'replaced'::text, 'unlinked'::text, 'revoked'::text, 'expired'::text])", name: "ck_signer_certificates_status"
  end

  create_table "sncr_number_batches", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "first_number", null: false
    t.string "kind", null: false
    t.string "last_number", null: false
    t.date "month", null: false
    t.integer "month_request", null: false
    t.integer "quantity", null: false
    t.datetime "requested_at", null: false
    t.boolean "simulated", null: false
    t.uuid "user_id", null: false
    t.index ["user_id", "kind", "month"], name: "idx_sncr_number_batches_month"
    t.check_constraint "kind::text = ANY (ARRAY['rce'::text, 'ret'::text])", name: "ck_sncr_number_batches_kind"
    t.check_constraint "month = date_trunc('month'::text, month::timestamp with time zone)::date", name: "ck_sncr_number_batches_month"
    t.check_constraint "month_request >= 1", name: "ck_sncr_number_batches_month_request"
    t.check_constraint "quantity >= 1 AND quantity <= 1000", name: "ck_sncr_number_batches_quantity"
  end

  create_table "sncr_numbers", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "batch_id", null: false
    t.datetime "created_at", null: false
    t.uuid "document_id"
    t.string "kind", null: false
    t.string "number", null: false
    t.boolean "simulated", null: false
    t.string "status", default: "free", null: false
    t.datetime "used_at"
    t.uuid "user_id", null: false
    t.datetime "voided_at"
    t.index ["batch_id"], name: "index_sncr_numbers_on_batch_id"
    t.index ["document_id"], name: "idx_sncr_numbers_document", unique: true, where: "(document_id IS NOT NULL)"
    t.index ["kind", "number", "simulated"], name: "idx_sncr_numbers_kind_number_simulated", unique: true
    t.index ["user_id", "kind", "simulated", "number"], name: "idx_sncr_numbers_free", where: "((status)::text = 'free'::text)"
    t.check_constraint "(status::text = 'free'::text) = (document_id IS NULL) AND (status::text = 'free'::text) = (used_at IS NULL) AND (status::text = 'voided'::text) = (voided_at IS NOT NULL)", name: "ck_sncr_numbers_state"
    t.check_constraint "kind::text = ANY (ARRAY['rce'::text, 'ret'::text])", name: "ck_sncr_numbers_kind"
    t.check_constraint "number::text ~ '^[0-9]{4}\\.[0-9]-[0-9]{2}\\.[0-9]{7}$'::text", name: "ck_sncr_numbers_format"
    t.check_constraint "status::text = ANY (ARRAY['free'::text, 'used'::text, 'voided'::text])", name: "ck_sncr_numbers_status"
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

  create_table "stock_adjustments", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.decimal "balance_at_request", precision: 14, scale: 2, null: false
    t.decimal "counted_quantity", precision: 14, scale: 2
    t.datetime "created_at", null: false
    t.datetime "decided_at"
    t.uuid "decided_by_user_id"
    t.text "decision_reason"
    t.string "kind", null: false
    t.string "loss_code", limit: 40
    t.decimal "quantity", precision: 12, scale: 2, null: false
    t.text "reason", null: false
    t.uuid "requested_by_user_id", null: false
    t.string "status", null: false
    t.uuid "stock_location_id", null: false
    t.uuid "stock_lot_id", null: false
    t.index ["stock_location_id", "status"], name: "idx_stock_adjustments_location_status"
    t.index ["stock_location_id", "stock_lot_id"], name: "idx_stock_adjustments_one_pending", unique: true, where: "((status)::text = 'pending'::text)"
    t.check_constraint "(kind::text = 'adjustment'::text) = (counted_quantity IS NOT NULL) AND (counted_quantity IS NULL OR counted_quantity >= 0::numeric)", name: "ck_stock_adjustments_counted"
    t.check_constraint "(status::text = ANY (ARRAY['approved'::text, 'rejected'::text])) = (decided_at IS NOT NULL)", name: "ck_stock_adjustments_decided"
    t.check_constraint "(decided_at IS NULL) = (decided_by_user_id IS NULL)", name: "ck_stock_adjustments_decided_by"
    t.check_constraint "balance_at_request >= 0::numeric", name: "ck_stock_adjustments_balance"
    t.check_constraint "decided_by_user_id IS NULL OR decided_by_user_id <> requested_by_user_id", name: "ck_stock_adjustments_decider"
    t.check_constraint "kind::text = 'adjustment'::text OR status::text = 'applied'::text OR (kind::text = 'loss'::text AND loss_code::text = 'temperature_excursion'::text)", name: "ck_stock_adjustments_approval"
    t.check_constraint "kind::text = 'adjustment'::text OR quantity < 0::numeric", name: "ck_stock_adjustments_sign"
    t.check_constraint "kind::text = ANY (ARRAY['adjustment'::text, 'loss'::text, 'expiry'::text])", name: "ck_stock_adjustments_kind"
    t.check_constraint "loss_code IS NULL OR kind::text = ANY (ARRAY['loss'::text, 'expiry'::text])", name: "ck_stock_adjustments_loss_code"
    t.check_constraint "quantity <> 0::numeric AND abs(quantity) <= 99999.99", name: "ck_stock_adjustments_quantity"
    t.check_constraint "status::text = ANY (ARRAY['applied'::text, 'pending'::text, 'approved'::text, 'rejected'::text])", name: "ck_stock_adjustments_status"
  end

  create_table "stock_entries", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "document_number", limit: 60
    t.string "kind", null: false
    t.uuid "recorded_by_user_id", null: false
    t.uuid "stock_location_id", null: false
    t.string "supplier", limit: 120
    t.check_constraint "kind::text = 'opening'::text OR document_number IS NOT NULL AND supplier IS NOT NULL", name: "ck_stock_entries_document"
    t.check_constraint "kind::text = ANY (ARRAY['invoice'::text, 'donation'::text, 'opening'::text])", name: "ck_stock_entries_kind"
  end

  create_table "stock_external_exit_items", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.integer "quantity", null: false
    t.uuid "stock_external_exit_id", null: false
    t.uuid "stock_lot_id", null: false
    t.index ["stock_external_exit_id", "stock_lot_id"], name: "idx_stock_external_exit_items_once", unique: true
    t.index ["stock_lot_id"], name: "index_stock_external_exit_items_on_stock_lot_id"
    t.check_constraint "quantity > 0 AND quantity <= 99999", name: "ck_stock_external_exit_items_quantity"
  end

  create_table "stock_external_exits", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "destination_code", limit: 14, null: false
    t.string "destination_kind", null: false
    t.string "exit_type", null: false
    t.text "reason", null: false
    t.datetime "recorded_at", null: false
    t.uuid "recorded_by_user_id", null: false
    t.uuid "stock_location_id", null: false
    t.integer "version", default: 1, null: false
    t.index ["stock_location_id", "created_at", "id"], name: "idx_stock_external_exits_location"
    t.check_constraint "destination_kind::text = 'cnes'::text AND destination_code::text ~ '^[0-9]{7}$'::text OR destination_kind::text = 'cnpj'::text AND destination_code::text ~ '^[0-9A-Z]{12}[0-9]{2}$'::text", name: "ck_stock_external_exits_destination"
    t.check_constraint "exit_type::text = ANY (ARRAY['S-DF'::text, 'S-TR'::text, 'S-D'::text, 'S-E'::text])", name: "ck_stock_external_exits_type"
    t.check_constraint "version >= 1", name: "ck_stock_external_exits_version"
  end

  create_table "stock_location_staff", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "granted_at", null: false
    t.uuid "granted_by_user_id", null: false
    t.datetime "revoked_at"
    t.uuid "revoked_by_user_id"
    t.string "role", null: false
    t.uuid "stock_location_id", null: false
    t.uuid "user_id", null: false
    t.index ["stock_location_id", "user_id", "role"], name: "idx_stock_location_staff_active", unique: true, where: "(revoked_at IS NULL)"
    t.index ["user_id"], name: "idx_stock_location_staff_user"
    t.check_constraint "(revoked_at IS NULL) = (revoked_by_user_id IS NULL)", name: "ck_stock_location_staff_revoked"
    t.check_constraint "role::text = ANY (ARRAY['pharmacist'::text, 'pharmacy_assistant'::text, 'stock_keeper'::text])", name: "ck_stock_location_staff_role"
  end

  create_table "stock_locations", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.boolean "active", default: true, null: false
    t.string "cnes", limit: 7
    t.datetime "created_at", null: false
    t.uuid "health_unit_id"
    t.string "kind", null: false
    t.string "name", limit: 120, null: false
    t.datetime "updated_at", null: false
    t.uuid "updated_by_user_id", null: false
    t.index "lower((name)::text)", name: "idx_stock_locations_name_ci", unique: true
    t.index ["health_unit_id", "kind"], name: "idx_stock_locations_unit", unique: true, where: "(health_unit_id IS NOT NULL)"
    t.index ["kind"], name: "idx_stock_locations_one_central", unique: true, where: "((kind)::text = 'central'::text)"
    t.index ["kind"], name: "idx_stock_locations_one_cold_chain_central", unique: true, where: "((kind)::text = 'cold_chain_central'::text)"
    t.check_constraint "cnes IS NULL OR cnes::text ~ '^[0-9]{7}$'::text", name: "ck_stock_locations_cnes"
    t.check_constraint "cnes IS NULL OR kind::text = ANY (ARRAY['central'::text, 'cold_chain_central'::text])", name: "ck_stock_locations_cnes_kind"
    t.check_constraint "(kind::text = ANY (ARRAY['unit'::text, 'vaccine_room'::text, 'vector_control'::text])) = (health_unit_id IS NOT NULL)", name: "ck_stock_locations_unit"
    t.check_constraint "kind::text = ANY (ARRAY['central'::text, 'unit'::text, 'cold_chain_central'::text, 'vaccine_room'::text, 'vector_control'::text])", name: "ck_stock_locations_kind"
  end

  create_table "stock_lot_blocks", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "cold_chain_excursion_id", null: false
    t.uuid "decided_by_user_id"
    t.string "decision"
    t.text "decision_reason"
    t.datetime "released_at"
    t.uuid "stock_adjustment_id"
    t.uuid "stock_location_id", null: false
    t.uuid "stock_lot_id", null: false
    t.index ["cold_chain_excursion_id", "stock_lot_id"], name: "idx_stock_lot_blocks_excursion_lot", unique: true
    t.index ["stock_adjustment_id"], name: "idx_stock_lot_blocks_adjustment", where: "(stock_adjustment_id IS NOT NULL)"
    t.index ["stock_location_id", "stock_lot_id"], name: "idx_stock_lot_blocks_open", where: "(released_at IS NULL)"
    t.check_constraint "(decided_by_user_id IS NULL) = (decision_reason IS NULL) AND (decision IS NULL OR decided_by_user_id IS NOT NULL) AND (stock_adjustment_id IS NULL OR decided_by_user_id IS NOT NULL)", name: "ck_stock_lot_blocks_decided_by"
    t.check_constraint "(released_at IS NULL) = (decision IS NULL) AND (decision IS NULL OR decision::text = ANY (ARRAY['use'::text, 'discard'::text]))", name: "ck_stock_lot_blocks_decision"
  end

  create_table "stock_lots", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "ampp_code", limit: 25
    t.string "anvisa_registration", limit: 13
    t.integer "bnafar_version", default: 0, null: false
    t.uuid "catalog_item_id"
    t.integer "catmat_code"
    t.datetime "created_at", null: false
    t.uuid "created_by_user_id", null: false
    t.string "dispensing_unit", limit: 20, null: false
    t.date "expires_on", null: false
    t.string "health_program", limit: 10
    t.string "immunobiological_code", limit: 10
    t.text "ium", array: true
    t.string "item_kind", default: "medication", null: false
    t.string "lot_number", limit: 40, null: false
    t.string "manufacturer", limit: 120
    t.string "manufacturer_cnpj", limit: 14
    t.boolean "manufacturer_international", default: false, null: false
    t.string "manufacturer_key", limit: 40
    t.uuid "supply_catalog_item_id"
    t.integer "unit_price_cents"
    t.uuid "vector_product_id"
    t.index ["catalog_item_id", "lot_number"], name: "idx_stock_lots_number", unique: true
    t.index ["expires_on"], name: "idx_stock_lots_expires_on"
    t.index ["immunobiological_code", "lot_number"], name: "idx_stock_lots_immunobiological_number", unique: true, where: "(immunobiological_code IS NOT NULL)"
    t.index ["supply_catalog_item_id", "lot_number"], name: "idx_stock_lots_supply_number", unique: true, where: "(supply_catalog_item_id IS NOT NULL)"
    t.index ["vector_product_id", "lot_number"], name: "idx_stock_lots_vector_product_number", unique: true, where: "(vector_product_id IS NOT NULL)"
    t.check_constraint "NOT manufacturer_international OR (manufacturer_cnpj IS NULL AND manufacturer IS NOT NULL)", name: "ck_stock_lots_international"
    t.check_constraint "ampp_code IS NULL OR item_kind::text <> ALL (ARRAY['vector_control'::text, 'supply'::text])", name: "ck_stock_lots_ampp_vector"
    t.check_constraint "anvisa_registration IS NULL OR anvisa_registration::text ~ '^([0-9]{11}|[0-9]{13})$'::text", name: "ck_stock_lots_anvisa"
    t.check_constraint "bnafar_version >= 0", name: "ck_stock_lots_bnafar_version"
    t.check_constraint "manufacturer_cnpj IS NULL OR manufacturer_cnpj::text ~ '^[0-9A-Z]{12}[0-9]{2}$'::text", name: "ck_stock_lots_manufacturer_cnpj"
    t.check_constraint "unit_price_cents IS NULL OR unit_price_cents > 0", name: "ck_stock_lots_unit_price"
    t.check_constraint "item_kind::text = ANY (ARRAY['medication'::text, 'immunobiological'::text, 'vector_control'::text, 'supply'::text]) AND (item_kind::text = 'immunobiological'::text) = (immunobiological_code IS NOT NULL) AND (item_kind::text = 'vector_control'::text) = (vector_product_id IS NOT NULL) AND (item_kind::text = 'medication'::text) = (catalog_item_id IS NOT NULL) AND (item_kind::text = 'supply'::text) = (supply_catalog_item_id IS NOT NULL) AND (item_kind::text = ANY (ARRAY['medication'::text, 'supply'::text])) = (catmat_code IS NOT NULL) AND (item_kind::text = 'immunobiological'::text OR manufacturer_key IS NULL) AND (item_kind::text <> 'immunobiological'::text OR dispensing_unit::text = 'dose'::text)", name: "ck_stock_lots_item"
  end

  create_table "stock_minimums", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "catalog_item_id"
    t.datetime "created_at", null: false
    t.string "immunobiological_code", limit: 10
    t.decimal "minimum", precision: 12, scale: 2, null: false
    t.uuid "stock_location_id", null: false
    t.uuid "supply_catalog_item_id"
    t.datetime "updated_at", null: false
    t.uuid "updated_by_user_id", null: false
    t.uuid "vector_product_id"
    t.index ["stock_location_id", "catalog_item_id"], name: "idx_stock_minimums_item", unique: true
    t.index ["stock_location_id", "immunobiological_code"], name: "idx_stock_minimums_immunobiological", unique: true, where: "(immunobiological_code IS NOT NULL)"
    t.index ["stock_location_id", "supply_catalog_item_id"], name: "idx_stock_minimums_supply", unique: true, where: "(supply_catalog_item_id IS NOT NULL)"
    t.index ["stock_location_id", "vector_product_id"], name: "idx_stock_minimums_vector_product", unique: true, where: "(vector_product_id IS NOT NULL)"
    t.check_constraint "minimum >= 0::numeric AND minimum <= 99999.99", name: "ck_stock_minimums_minimum"
    t.check_constraint "num_nonnulls(catalog_item_id, immunobiological_code, vector_product_id, supply_catalog_item_id) = 1", name: "ck_stock_minimums_item"
  end

  create_table "stock_movements", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "catalog_item_id"
    t.uuid "collar_id"
    t.datetime "created_at", null: false
    t.uuid "dispensation_item_id"
    t.string "immunobiological_code", limit: 10
    t.uuid "immunization_id"
    t.string "kind", null: false
    t.integer "package_units"
    t.integer "packages"
    t.decimal "quantity", precision: 12, scale: 2, null: false
    t.uuid "rabies_vaccination_id"
    t.text "reason"
    t.datetime "recorded_at", null: false
    t.uuid "recorded_by_user_id", null: false
    t.uuid "stock_adjustment_id"
    t.uuid "stock_entry_id"
    t.uuid "stock_external_exit_id"
    t.uuid "stock_location_id", null: false
    t.uuid "stock_lot_id", null: false
    t.uuid "stock_transfer_id"
    t.uuid "supply_catalog_item_id"
    t.uuid "urgency_administration_id"
    t.uuid "vector_inspection_measure_id"
    t.uuid "vector_product_id"
    t.uuid "vial_opening_id"
    t.index ["collar_id"], name: "idx_stock_movements_collar", where: "(collar_id IS NOT NULL)"
    t.index ["dispensation_item_id"], name: "idx_stock_movements_dispensation_item"
    t.index ["immunization_id"], name: "idx_stock_movements_immunization"
    t.index ["stock_external_exit_id"], name: "idx_stock_movements_external_exit", where: "(stock_external_exit_id IS NOT NULL)"
    t.index ["stock_location_id", "stock_lot_id"], name: "idx_stock_movements_balance"
    t.index ["rabies_vaccination_id"], name: "idx_stock_movements_rabies_vaccination", where: "(rabies_vaccination_id IS NOT NULL)"
    t.index ["stock_lot_id", "recorded_at", "id"], name: "idx_stock_movements_lot_time"
    t.index ["urgency_administration_id"], name: "idx_stock_movements_urgency_administration"
    t.index ["vector_inspection_measure_id"], name: "idx_stock_movements_vector_inspection_measure"
    t.index ["vial_opening_id"], name: "idx_stock_movements_vial_opening"
    t.check_constraint "num_nonnulls(catalog_item_id, immunobiological_code, vector_product_id, supply_catalog_item_id) = 1", name: "ck_stock_movements_item"
    t.check_constraint "(package_units IS NULL) = (packages IS NULL) AND (package_units IS NULL OR package_units >= 1 AND package_units <= 10000 AND packages >= 1 AND packages <= 10000)", name: "ck_stock_movements_package"
    t.check_constraint "kind::text <> ALL (ARRAY['loss'::text, 'expiry'::text, 'adjustment'::text, 'return'::text]) OR reason IS NOT NULL", name: "ck_stock_movements_reason"
    t.check_constraint "kind::text = ANY (ARRAY['opening'::text, 'receipt'::text, 'donation'::text, 'transfer_out'::text, 'transfer_in'::text, 'dispensing'::text, 'loss'::text, 'expiry'::text, 'adjustment'::text, 'return'::text, 'vial_opening'::text, 'immunization'::text, 'immunization_reversal'::text, 'administration'::text, 'vector_application'::text, 'vector_application_reversal'::text, 'animal_vaccination'::text, 'animal_vaccination_reversal'::text, 'collar_placement'::text, 'external_exit'::text, 'opening_reversal'::text])", name: "ck_stock_movements_kind"
    t.check_constraint "num_nonnulls(stock_entry_id, stock_transfer_id, dispensation_item_id, stock_adjustment_id, vial_opening_id, immunization_id, urgency_administration_id, vector_inspection_measure_id, rabies_vaccination_id, collar_id, stock_external_exit_id) = 1 AND (stock_entry_id IS NOT NULL) = (kind::text = ANY (ARRAY['opening'::text, 'receipt'::text, 'donation'::text, 'opening_reversal'::text])) AND (dispensation_item_id IS NOT NULL) = (kind::text = ANY (ARRAY['dispensing'::text, 'return'::text])) AND (stock_transfer_id IS NULL OR kind::text = ANY (ARRAY['transfer_out'::text, 'transfer_in'::text, 'loss'::text])) AND (stock_adjustment_id IS NULL OR kind::text = ANY (ARRAY['adjustment'::text, 'expiry'::text, 'loss'::text])) AND (kind::text <> ALL (ARRAY['transfer_out'::text, 'transfer_in'::text]) OR stock_transfer_id IS NOT NULL) AND (kind::text <> ALL (ARRAY['adjustment'::text, 'expiry'::text]) OR stock_adjustment_id IS NOT NULL) AND (vial_opening_id IS NOT NULL) = (kind::text = 'vial_opening'::text) AND (immunization_id IS NOT NULL) = (kind::text = ANY (ARRAY['immunization'::text, 'immunization_reversal'::text])) AND (urgency_administration_id IS NOT NULL) = (kind::text = 'administration'::text) AND (vector_inspection_measure_id IS NOT NULL) = (kind::text = ANY (ARRAY['vector_application'::text, 'vector_application_reversal'::text])) AND (rabies_vaccination_id IS NOT NULL) = (kind::text = ANY (ARRAY['animal_vaccination'::text, 'animal_vaccination_reversal'::text])) AND (collar_id IS NOT NULL) = (kind::text = 'collar_placement'::text) AND (stock_external_exit_id IS NOT NULL) = (kind::text = 'external_exit'::text)", name: "ck_stock_movements_document"
    t.check_constraint "quantity <> 0::numeric AND abs(quantity) <= 99999.99 AND (kind::text <> ALL (ARRAY['opening'::text, 'receipt'::text, 'donation'::text, 'transfer_in'::text, 'return'::text, 'immunization_reversal'::text, 'vector_application_reversal'::text, 'animal_vaccination_reversal'::text]) OR quantity > 0::numeric) AND (kind::text <> ALL (ARRAY['transfer_out'::text, 'dispensing'::text, 'loss'::text, 'expiry'::text, 'vial_opening'::text, 'immunization'::text, 'administration'::text, 'vector_application'::text, 'animal_vaccination'::text, 'collar_placement'::text, 'external_exit'::text, 'opening_reversal'::text]) OR quantity < 0::numeric)", name: "ck_stock_movements_sign"
  end

  create_table "stock_openings", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "catalog_item_id"
    t.datetime "created_at", null: false
    t.string "immunobiological_code", limit: 10
    t.datetime "reverted_at"
    t.uuid "stock_entry_id", null: false
    t.uuid "stock_location_id", null: false
    t.uuid "supply_catalog_item_id"
    t.uuid "vector_product_id"
    t.index ["stock_location_id", "catalog_item_id"], name: "idx_stock_openings_once", unique: true, where: "(reverted_at IS NULL)"
    t.index ["stock_location_id", "immunobiological_code"], name: "idx_stock_openings_immunobiological_once", unique: true, where: "(reverted_at IS NULL)"
    t.index ["stock_location_id", "supply_catalog_item_id"], name: "idx_stock_openings_supply_once", unique: true, where: "((reverted_at IS NULL) AND (supply_catalog_item_id IS NOT NULL))"
    t.index ["stock_location_id", "vector_product_id"], name: "idx_stock_openings_vector_product_once", unique: true, where: "(reverted_at IS NULL)"
    t.check_constraint "num_nonnulls(catalog_item_id, immunobiological_code, vector_product_id, supply_catalog_item_id) = 1", name: "ck_stock_openings_item"
  end

  create_table "stock_transfer_items", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.text "difference_reason"
    t.decimal "quantity_received", precision: 12, scale: 2
    t.decimal "quantity_sent", precision: 12, scale: 2, null: false
    t.uuid "stock_lot_id", null: false
    t.uuid "stock_transfer_id", null: false
    t.index ["stock_transfer_id", "stock_lot_id"], name: "idx_stock_transfer_items_lot", unique: true
    t.check_constraint "quantity_received IS NULL OR quantity_received >= 0::numeric AND quantity_received <= quantity_sent", name: "ck_stock_transfer_items_received"
    t.check_constraint "quantity_sent > 0::numeric AND quantity_sent <= 99999.99", name: "ck_stock_transfer_items_sent"
  end

  create_table "stock_transfers", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.uuid "from_location_id", null: false
    t.datetime "received_at"
    t.uuid "received_by_user_id"
    t.datetime "sent_at", null: false
    t.uuid "sent_by_user_id", null: false
    t.string "status", null: false
    t.uuid "to_location_id", null: false
    t.index ["from_location_id", "created_at"], name: "idx_stock_transfers_from_created"
    t.index ["to_location_id", "status"], name: "idx_stock_transfers_to_status"
    t.check_constraint "(received_at IS NULL) = (received_by_user_id IS NULL)", name: "ck_stock_transfers_receiver"
    t.check_constraint "(status::text = 'sent'::text) = (received_at IS NULL)", name: "ck_stock_transfers_received"
    t.check_constraint "from_location_id <> to_location_id", name: "ck_stock_transfers_locations"
    t.check_constraint "status::text = ANY (ARRAY['sent'::text, 'received'::text, 'received_with_difference'::text])", name: "ck_stock_transfers_status"
  end

  create_table "supply_enrollment_events", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.timestamptz "at", null: false
    t.uuid "consultation_id"
    t.datetime "created_at", null: false
    t.string "kind", null: false
    t.string "origin"
    t.uuid "supply_enrollment_id", null: false
    t.uuid "user_id"
    t.index ["supply_enrollment_id", "at"], name: "idx_supply_enrollment_events_enrollment"
    t.check_constraint "kind::text = ANY (ARRAY['opened'::text, 'renewed'::text, 'closed'::text, 'inactivated'::text]) AND (origin IS NULL OR origin::text = ANY (ARRAY['consultation'::text, 'external_report'::text, 'import'::text])) AND (origin::text IS NOT DISTINCT FROM 'consultation'::text) = (consultation_id IS NOT NULL)", name: "ck_supply_enrollment_events_domains"
  end

  create_table "supply_enrollment_import_rows", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.text "error_codes", default: [], null: false, array: true
    t.integer "line", null: false
    t.string "status", null: false
    t.uuid "supply_enrollment_id"
    t.uuid "supply_enrollment_import_id", null: false
    t.index ["supply_enrollment_id"], name: "idx_supply_enrollment_import_rows_enrollment", unique: true, where: "(supply_enrollment_id IS NOT NULL)"
    t.index ["supply_enrollment_import_id", "line"], name: "idx_supply_enrollment_import_rows_line", unique: true
    t.check_constraint "array_position(error_codes, NULL::text) IS NULL AND array_to_string(error_codes, ','::text) ~ '^([a-z0-9_]{2,40}(,[a-z0-9_]{2,40})*)?$'::text", name: "ck_supply_enrollment_import_rows_error_codes"
    t.check_constraint "line >= 2", name: "ck_supply_enrollment_import_rows_line"
    t.check_constraint "status::text = ANY (ARRAY['valid'::text, 'error'::text, 'applied'::text]) AND (status::text = 'error'::text) = (cardinality(error_codes) > 0) AND (status::text = 'applied'::text) = (supply_enrollment_id IS NOT NULL)", name: "ck_supply_enrollment_import_rows_status"
  end

  create_table "supply_enrollment_imports", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "applied_at"
    t.uuid "applied_by_user_id"
    t.datetime "created_at", null: false
    t.text "file_data"
    t.string "file_sha256", limit: 64, null: false
    t.jsonb "report", default: {}, null: false
    t.integer "rows_total", default: 0, null: false
    t.integer "rows_valid", default: 0, null: false
    t.string "status", default: "uploaded", null: false
    t.datetime "updated_at", null: false
    t.uuid "uploaded_by_user_id", null: false
    t.integer "version", default: 1, null: false
    t.index ["created_at", "id"], name: "idx_supply_enrollment_imports_created"
    t.check_constraint "(applied_at IS NOT NULL) = (status::text = 'applied'::text) AND (applied_by_user_id IS NOT NULL) = (applied_at IS NOT NULL)", name: "ck_supply_enrollment_imports_dates"
    t.check_constraint "(file_data IS NOT NULL) = (status::text = ANY (ARRAY['uploaded'::text, 'validated'::text]))", name: "ck_supply_enrollment_imports_file"
    t.check_constraint "file_sha256::text ~ '^[0-9a-f]{64}$'::text", name: "ck_supply_enrollment_imports_sha256"
    t.check_constraint "rows_total >= 0 AND rows_total <= 5000 AND rows_valid >= 0 AND rows_valid <= rows_total", name: "ck_supply_enrollment_imports_rows"
    t.check_constraint "status::text = ANY (ARRAY['uploaded'::text, 'validated'::text, 'applied'::text, 'discarded'::text])", name: "ck_supply_enrollment_imports_status"
    t.check_constraint "version >= 1", name: "ck_supply_enrollment_imports_version"
  end

  create_table "supply_enrollments", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.timestamptz "activated_at", null: false
    t.text "cid10", null: false
    t.uuid "closed_in_consultation_id"
    t.datetime "created_at", null: false
    t.text "external_report"
    t.timestamptz "last_withdrawal_at"
    t.uuid "opened_by_user_id", null: false
    t.uuid "opened_in_consultation_id"
    t.string "origin", null: false
    t.text "override_reason"
    t.uuid "patient_id", null: false
    t.uuid "preferred_unit_id"
    t.text "profile", null: false
    t.string "program", null: false
    t.jsonb "quotas", default: [], null: false
    t.uuid "renewed_in_consultation_id"
    t.string "status", default: "active", null: false
    t.datetime "updated_at", null: false
    t.date "valid_until", null: false
    t.integer "version", default: 1, null: false
    t.index ["patient_id", "created_at"], name: "idx_supply_enrollments_patient"
    t.index ["patient_id", "program"], name: "idx_supply_enrollments_one_active", unique: true, where: "((status)::text = 'active'::text)"
    t.check_constraint "(origin::text = 'consultation'::text) = (opened_in_consultation_id IS NOT NULL) AND (origin::text <> 'external_report'::text OR external_report IS NOT NULL)", name: "ck_supply_enrollments_origin"
    t.check_constraint "closed_in_consultation_id IS NULL OR status::text = 'closed'::text", name: "ck_supply_enrollments_closed"
    t.check_constraint "jsonb_typeof(quotas) = 'array'::text AND version >= 1", name: "ck_supply_enrollments_quotas"
    t.check_constraint "program::text = ANY (ARRAY['diabetes'::text, 'ostomy'::text]) AND (status::text = ANY (ARRAY['active'::text, 'inactive'::text, 'closed'::text])) AND (origin::text = ANY (ARRAY['consultation'::text, 'external_report'::text, 'import'::text]))", name: "ck_supply_enrollments_domains"
  end

  create_table "supply_quota_rule_sets", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "program", null: false
    t.datetime "updated_at", null: false
    t.uuid "updated_by_user_id"
    t.bigint "version", default: 0, null: false
    t.index ["program"], name: "idx_supply_quota_rule_sets_program", unique: true
    t.check_constraint "program::text = ANY (ARRAY['diabetes'::text, 'ostomy'::text]) AND version >= 0", name: "ck_supply_quota_rule_sets"
  end

  create_table "supply_quota_rules", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.integer "cap"
    t.datetime "created_at", null: false
    t.uuid "created_by_user_id", null: false
    t.string "factor_field"
    t.string "group", null: false
    t.string "kind", null: false
    t.integer "period_days", default: 30, null: false
    t.integer "position", null: false
    t.jsonb "profile_match", default: {}, null: false
    t.string "program", null: false
    t.integer "quantity"
    t.datetime "replaced_at"
    t.uuid "replaced_by_user_id"
    t.integer "version", null: false
    t.index ["program", "position"], name: "idx_supply_quota_rules_active", where: "(replaced_at IS NULL)"
    t.check_constraint "(quantity IS NULL OR quantity >= 1 AND quantity <= 9999) AND (cap IS NULL OR cap >= 1 AND cap <= 9999) AND period_days >= 1 AND period_days <= 365 AND \"position\" >= 1 AND \"position\" <= 100 AND version >= 1 AND jsonb_typeof(profile_match) = 'object'::text", name: "ck_supply_quota_rules_ranges"
    t.check_constraint "(replaced_at IS NULL) = (replaced_by_user_id IS NULL)", name: "ck_supply_quota_rules_replaced"
    t.check_constraint "kind::text = ANY (ARRAY['fixed'::text, 'per_prescription'::text]) AND (factor_field IS NULL OR factor_field::text = ANY (ARRAY['measurements_per_day'::text, 'applications_per_day'::text])) AND (kind::text = 'fixed'::text) = (quantity IS NOT NULL AND factor_field IS NULL AND cap IS NULL) AND (kind::text = 'per_prescription'::text) = (factor_field IS NOT NULL AND quantity IS NULL)", name: "ck_supply_quota_rules_kind"
    t.check_constraint "program::text = ANY (ARRAY['diabetes'::text, 'ostomy'::text]) AND (program::text = 'diabetes'::text AND \"group\"::text = ANY (ARRAY['glucose_strip'::text, 'lancet'::text, 'insulin_syringe'::text, 'pen_needle'::text]) OR program::text = 'ostomy'::text AND \"group\"::text = ANY (ARRAY['ostomy_bag'::text, 'ostomy_accessory'::text]))", name: "ck_supply_quota_rules_program"
  end

  create_table "tfd_accountability", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "closed_at", null: false
    t.uuid "closed_by_user_id", null: false
    t.uuid "exam_file_id", null: false
    t.text "filename", null: false
    t.uuid "tfd_case_id", null: false
    t.index ["exam_file_id"], name: "idx_tfd_accountability_file", unique: true
    t.index ["tfd_case_id"], name: "idx_tfd_accountability_case", unique: true
  end

  create_table "tfd_allowances", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "competence", limit: 6, null: false
    t.integer "complement_cents", null: false
    t.datetime "created_at", null: false
    t.string "kind", null: false
    t.string "person", null: false
    t.integer "quantity", null: false
    t.string "sigtap_code", limit: 10, null: false
    t.integer "table_cents", null: false
    t.uuid "tfd_case_id", null: false
    t.uuid "tfd_leg_id", null: false
    t.integer "total_cents", null: false
    t.index ["tfd_case_id"], name: "idx_tfd_allowances_case"
    t.index ["tfd_leg_id", "person", "kind"], name: "idx_tfd_allowances_once", unique: true
    t.check_constraint "person::text = ANY (ARRAY['patient'::text, 'companion'::text]::text[]) AND kind::text = ANY (ARRAY['meal_overnight'::text, 'meal_day'::text, 'ground_km'::text, 'air_miles'::text, 'river_miles'::text]::text[]) AND sigtap_code::text ~ '^[0-9]{10}$'::text AND competence::text ~ '^[0-9]{4}(0[1-9]|1[0-2])$'::text", name: "ck_tfd_allowances_domains"
    t.check_constraint "quantity >= 1 AND table_cents >= 0 AND complement_cents >= 0 AND total_cents = ((table_cents + complement_cents) * quantity)", name: "ck_tfd_allowances_amounts"
  end

  create_table "tfd_case_events", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "by_user_id"
    t.datetime "created_at", null: false
    t.string "kind", null: false
    t.text "reason"
    t.uuid "tfd_case_id", null: false
    t.index ["tfd_case_id", "created_at"], name: "idx_tfd_case_events_case"
    t.check_constraint "kind::text = ANY (ARRAY['submitted'::text, 'returned'::text, 'authorized'::text, 'denied'::text, 'scheduled'::text, 'travelling'::text, 'completed'::text, 'cancelled'::text, 'created'::text, 'appointment_set'::text, 'inpatient_recorded'::text]::text[])", name: "ck_tfd_case_events_kind"
  end

  create_table "tfd_cases", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "appointment_at"
    t.uuid "care_provider_id"
    t.uuid "consultation_id"
    t.datetime "created_at", null: false
    t.datetime "decided_at"
    t.jsonb "inpatient_stays", default: [], null: false
    t.uuid "patient_id", null: false
    t.uuid "regulation_request_id"
    t.text "report", null: false
    t.string "requester_cbo", limit: 6, null: false
    t.uuid "requester_user_id", null: false
    t.string "status", default: "draft", null: false
    t.datetime "submitted_at"
    t.uuid "transport_destination_id", null: false
    t.datetime "updated_at", null: false
    t.integer "version", default: 1, null: false
    t.index ["patient_id"], name: "idx_tfd_cases_patient"
    t.index ["requester_user_id", "updated_at"], name: "idx_tfd_cases_requester"
    t.index ["status", "submitted_at"], name: "idx_tfd_cases_queue"
    t.check_constraint "(status::text = 'draft'::text) = (submitted_at IS NULL)", name: "ck_tfd_cases_submitted"
    t.check_constraint "num_nonnulls(consultation_id, regulation_request_id) >= 1", name: "ck_tfd_cases_origin"
    t.check_constraint "requester_cbo::text ~ '^[0-9]{6}$'::text AND version >= 1 AND jsonb_typeof(inpatient_stays) = 'array'::text", name: "ck_tfd_cases_domains"
    t.check_constraint "status::text = ANY (ARRAY['draft'::text, 'submitted'::text, 'returned'::text, 'authorized'::text, 'denied'::text, 'scheduled'::text, 'travelling'::text, 'completed'::text, 'cancelled'::text]::text[])", name: "ck_tfd_cases_status"
  end

  create_table "tfd_legs", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.boolean "companion", default: false, null: false
    t.datetime "created_at", null: false
    t.uuid "created_by_user_id", null: false
    t.date "date", null: false
    t.string "direction", null: false
    t.integer "distance_km", null: false
    t.datetime "done_at"
    t.string "mode", null: false
    t.uuid "outbound_leg_id"
    t.uuid "tfd_case_id", null: false
    t.integer "ticket_amount_cents"
    t.string "ticket_carrier", limit: 120
    t.uuid "transport_trip_passenger_id"
    t.datetime "updated_at", null: false
    t.string "void_reason"
    t.datetime "voided_at"
    t.index ["outbound_leg_id"], name: "idx_tfd_legs_outbound", unique: true, where: "((outbound_leg_id IS NOT NULL) AND (voided_at IS NULL))"
    t.index ["tfd_case_id", "date"], name: "idx_tfd_legs_case"
    t.index ["transport_trip_passenger_id", "direction"], name: "idx_tfd_legs_trip_passenger", unique: true, where: "((transport_trip_passenger_id IS NOT NULL) AND (voided_at IS NULL))"
    t.check_constraint "(mode::text = 'fleet'::text) = (transport_trip_passenger_id IS NOT NULL) AND (mode::text = 'fleet'::text) = (ticket_amount_cents IS NULL) AND (direction::text = 'return'::text) = (outbound_leg_id IS NOT NULL) AND (mode::text <> 'fleet'::text OR NOT companion) AND (outbound_leg_id IS NULL OR outbound_leg_id <> id)", name: "ck_tfd_legs_mode"
    t.check_constraint "(voided_at IS NULL) = (void_reason IS NULL) AND (void_reason IS NULL OR void_reason::text = ANY (ARRAY['passenger_removed'::text, 'trip_cancelled'::text, 'no_show'::text]::text[])) AND (voided_at IS NULL OR (done_at IS NULL AND mode::text = 'fleet'::text))", name: "ck_tfd_legs_void"
    t.check_constraint "direction::text = ANY (ARRAY['outbound'::text, 'return'::text]::text[]) AND mode::text = ANY (ARRAY['fleet'::text, 'bus_ticket'::text, 'air'::text, 'river'::text]::text[]) AND distance_km >= 0 AND (ticket_amount_cents IS NULL OR (ticket_amount_cents >= 1 AND ticket_amount_cents <= 10000000))", name: "ck_tfd_legs_domains"
  end

  create_table "tfd_payments", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.integer "amount_cents", null: false
    t.uuid "by_user_id", null: false
    t.datetime "created_at", null: false
    t.date "paid_on", null: false
    t.string "payment_method", null: false
    t.string "receipt_number", limit: 40, null: false
    t.uuid "tfd_case_id", null: false
    t.index ["tfd_case_id", "receipt_number"], name: "idx_tfd_payments_receipt", unique: true
    t.check_constraint "amount_cents >= 1 AND amount_cents <= 10000000 AND payment_method::text = ANY (ARRAY['cash'::text, 'transfer'::text, 'pix'::text, 'check'::text]::text[]) AND char_length(btrim(receipt_number::text)) >= 1", name: "ck_tfd_payments_domains"
  end

  create_table "transmission_block_areas", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "city_block_id", null: false
    t.datetime "created_at", null: false
    t.uuid "transmission_block_id", null: false
    t.index ["city_block_id"], name: "idx_transmission_block_areas_city_block"
    t.index ["transmission_block_id", "city_block_id"], name: "idx_transmission_block_areas_pair", unique: true
  end

  create_table "transmission_block_cases", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "added_by", null: false
    t.date "case_on", null: false
    t.datetime "created_at", null: false
    t.uuid "disease_notification_id", null: false
    t.integer "number", null: false
    t.uuid "transmission_block_id", null: false
    t.datetime "updated_at", null: false
    t.integer "version", default: 1, null: false
    t.index ["disease_notification_id"], name: "idx_transmission_block_cases_notification", unique: true
    t.index ["number"], name: "idx_transmission_block_cases_number", unique: true
    t.index ["transmission_block_id", "case_on"], name: "idx_transmission_block_cases_block"
    t.check_constraint "added_by::text = ANY (ARRAY['job'::text, 'user'::text])", name: "ck_transmission_block_cases_added_by"
    t.check_constraint "number >= 1", name: "ck_transmission_block_cases_number"
    t.check_constraint "version >= 1", name: "ck_transmission_block_cases_version"
  end

  create_table "transmission_block_cycles", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.date "ends_on", null: false
    t.integer "number", null: false
    t.date "starts_on", null: false
    t.uuid "transmission_block_id", null: false
    t.datetime "updated_at", null: false
    t.integer "version", default: 1, null: false
    t.index ["transmission_block_id", "number"], name: "idx_transmission_block_cycles_number", unique: true
    t.check_constraint "ends_on >= starts_on", name: "ck_transmission_block_cycles_dates"
    t.check_constraint "number BETWEEN 1 AND 3", name: "ck_transmission_block_cycles_number"
    t.check_constraint "version >= 1", name: "ck_transmission_block_cycles_version"
  end

  create_table "transmission_blocks", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "center_block_id"
    t.timestamptz "closed_at"
    t.timestamptz "confirmed_at"
    t.uuid "confirmed_by_user_id"
    t.datetime "created_at", null: false
    t.string "disease_group", null: false
    t.text "dismissed_reason"
    t.string "status", default: "proposed", null: false
    t.datetime "updated_at", null: false
    t.integer "version", default: 1, null: false
    t.index ["status", "created_at"], name: "idx_transmission_blocks_status"
    t.check_constraint "(status::text = 'closed'::text) = (closed_at IS NOT NULL)", name: "ck_transmission_blocks_closed"
    t.check_constraint "(status::text = 'dismissed'::text) = (dismissed_reason IS NOT NULL)", name: "ck_transmission_blocks_dismissed"
    t.check_constraint "(status::text = ANY (ARRAY['active'::text, 'closed'::text])) = (confirmed_at IS NOT NULL) AND (confirmed_at IS NULL) = (confirmed_by_user_id IS NULL)", name: "ck_transmission_blocks_confirmed"
    t.check_constraint "disease_group::text = ANY (ARRAY['arbovirus'::text])", name: "ck_transmission_blocks_disease_group"
    t.check_constraint "status::text = ANY (ARRAY['proposed'::text, 'active'::text, 'closed'::text, 'dismissed'::text])", name: "ck_transmission_blocks_status"
    t.check_constraint "version >= 1", name: "ck_transmission_blocks_version"
  end

  create_table "transport_attendance_corrections", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "by_user_id", null: false
    t.datetime "created_at", null: false
    t.string "field", null: false
    t.string "from_value", null: false
    t.text "reason", null: false
    t.string "to_value", null: false
    t.uuid "transport_trip_passenger_id", null: false
    t.index ["transport_trip_passenger_id"], name: "idx_transport_attendance_corrections_passenger"
    t.check_constraint "field::text = ANY (ARRAY['attendance'::text, 'companion_attendance'::text]::text[]) AND from_value::text = ANY (ARRAY['pending'::text, 'boarded'::text, 'no_show'::text]::text[]) AND to_value::text = ANY (ARRAY['pending'::text, 'boarded'::text, 'no_show'::text]::text[]) AND from_value::text <> to_value::text", name: "ck_transport_attendance_corrections_values"
  end

  create_table "transport_destinations", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.boolean "active", default: true, null: false
    t.datetime "created_at", null: false
    t.integer "distance_km", null: false
    t.string "ibge_code", limit: 7, null: false
    t.boolean "metropolitan", default: false, null: false
    t.string "name", limit: 120, null: false
    t.datetime "updated_at", null: false
    t.uuid "updated_by_user_id", null: false
    t.index ["ibge_code"], name: "idx_transport_destinations_ibge", unique: true
    t.check_constraint "ibge_code::text ~ '^[0-9]{7}$'::text AND distance_km >= 0", name: "ck_transport_destinations_domains"
  end

  create_table "transport_drivers", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.boolean "active", default: true, null: false
    t.datetime "created_at", null: false
    t.string "license_category", null: false
    t.date "license_expires_on", null: false
    t.text "license_number", null: false
    t.datetime "updated_at", null: false
    t.uuid "updated_by_user_id", null: false
    t.uuid "user_id", null: false
    t.index ["user_id"], name: "idx_transport_drivers_user", unique: true
    t.check_constraint "license_category::text = ANY (ARRAY['B'::text, 'C'::text, 'D'::text, 'E'::text]::text[])", name: "ck_transport_drivers_category"
  end

  create_table "transport_pending_items", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.date "date", null: false
    t.string "reason", null: false
    t.datetime "resolved_at"
    t.uuid "transport_series_id", null: false
    t.index ["transport_series_id", "date"], name: "idx_transport_pending_items_series_date", unique: true
    t.check_constraint "reason::text = ANY (ARRAY['no_seat'::text, 'no_wheelchair_spot'::text, 'refused'::text]::text[])", name: "ck_transport_pending_items_reason"
  end

  create_table "transport_series", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.text "address"
    t.time "appointment_time", null: false
    t.string "boarding_label", limit: 120, null: false
    t.text "companion_document"
    t.text "companion_name"
    t.text "companion_reason"
    t.datetime "created_at", null: false
    t.uuid "created_by_user_id", null: false
    t.time "departure_time", null: false
    t.date "ends_on"
    t.uuid "patient_id", null: false
    t.text "provider_name"
    t.time "return_time", null: false
    t.date "starts_on", null: false
    t.text "suspend_reason"
    t.date "suspended_from"
    t.uuid "transport_destination_id", null: false
    t.datetime "updated_at", null: false
    t.integer "weekdays", limit: 2, null: false, array: true
    t.boolean "wheelchair", default: false, null: false
    t.index ["patient_id"], name: "idx_transport_series_patient"
    t.index ["transport_destination_id"], name: "idx_transport_series_destination"
    t.check_constraint "(suspended_from IS NULL) = (suspend_reason IS NULL)", name: "ck_transport_series_suspend"
    t.check_constraint "cardinality(weekdays) >= 1 AND weekdays <@ ARRAY[1, 2, 3, 4, 5, 6, 7]::smallint[]", name: "ck_transport_series_weekdays"
    t.check_constraint "ends_on IS NULL OR ends_on >= starts_on", name: "ck_transport_series_dates"
    t.check_constraint "return_time > departure_time", name: "ck_transport_series_times"
  end

  create_table "transport_settings", id: :smallint, default: nil, force: :cascade do |t|
    t.jsonb "allowance_complements", default: {}, null: false
    t.integer "companion_max_age_child", default: 15, null: false
    t.integer "companion_min_age_elderly", default: 60, null: false
    t.uuid "tfd_billing_health_unit_id"
    t.integer "tfd_min_distance_km", default: 50, null: false
    t.datetime "updated_at", null: false
    t.uuid "updated_by_user_id"
    t.check_constraint "id = 1", name: "ck_transport_settings_singleton"
    t.check_constraint "jsonb_typeof(allowance_complements) = 'object'::text", name: "ck_transport_settings_complements"
    t.check_constraint "tfd_min_distance_km >= 1 AND tfd_min_distance_km <= 1000 AND companion_max_age_child >= 0 AND companion_max_age_child <= 17 AND companion_min_age_elderly >= 50 AND companion_min_age_elderly <= 100", name: "ck_transport_settings_ranges"
  end

  create_table "transport_trip_logs", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "closed_at", null: false
    t.uuid "closed_by_user_id", null: false
    t.jsonb "expenses", default: [], null: false
    t.jsonb "fuel", default: [], null: false
    t.integer "odometer_end", null: false
    t.integer "odometer_start", null: false
    t.uuid "transport_trip_id", null: false
    t.index ["transport_trip_id"], name: "idx_transport_trip_logs_trip", unique: true
    t.check_constraint "jsonb_typeof(fuel) = 'array'::text AND jsonb_typeof(expenses) = 'array'::text", name: "ck_transport_trip_logs_lists"
    t.check_constraint "odometer_start >= 0 AND odometer_end <= 9999999 AND odometer_end >= odometer_start", name: "ck_transport_trip_logs_odometer"
  end

  create_table "transport_trip_notices", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "boarding_label", limit: 120, null: false
    t.uuid "citizen_id", null: false
    t.datetime "created_at", null: false
    t.datetime "departure_at", null: false
    t.string "event_key", limit: 80, null: false
    t.string "kind", null: false
    t.datetime "read_at"
    t.boolean "sms", default: false, null: false
    t.uuid "transport_trip_passenger_id", null: false
    t.index ["citizen_id", "created_at"], name: "idx_transport_trip_notices_citizen"
    t.index ["transport_trip_passenger_id", "citizen_id", "kind", "event_key"], name: "idx_transport_trip_notices_once", unique: true
    t.check_constraint "kind::text = ANY (ARRAY['added'::text, 'departure_changed'::text, 'boarding_changed'::text, 'cancelled'::text, 'removed'::text, 'reminder'::text]::text[])", name: "ck_transport_trip_notices_kind"
  end

  create_table "transport_trip_passengers", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "added_by_user_id"
    t.text "address"
    t.datetime "anonymized_at"
    t.datetime "appointment_at"
    t.uuid "appointment_id"
    t.string "attendance", default: "pending", null: false
    t.string "companion_attendance"
    t.text "companion_document"
    t.text "companion_name"
    t.text "companion_reason"
    t.datetime "created_at", null: false
    t.text "exception_note"
    t.string "exception_reason"
    t.string "origin", null: false
    t.uuid "patient_id", null: false
    t.text "provider_name"
    t.uuid "regulation_request_id"
    t.text "remove_reason"
    t.datetime "removed_at"
    t.uuid "removed_by_user_id"
    t.boolean "takes_seat", default: true, null: false
    t.uuid "tfd_case_id"
    t.uuid "transport_destination_id", null: false
    t.uuid "transport_series_id"
    t.uuid "transport_trip_id", null: false
    t.uuid "transport_trip_stop_id", null: false
    t.datetime "updated_at", null: false
    t.boolean "wheelchair", default: false, null: false
    t.index ["patient_id"], name: "idx_transport_trip_passengers_patient"
    t.index ["tfd_case_id"], name: "idx_transport_trip_passengers_tfd_case", where: "(tfd_case_id IS NOT NULL)"
    t.index ["transport_trip_id", "patient_id"], name: "idx_transport_trip_passengers_active", unique: true, where: "(removed_at IS NULL)"
    t.index ["transport_trip_id"], name: "idx_transport_trip_passengers_trip"
    t.index ["transport_trip_stop_id"], name: "idx_transport_trip_passengers_stop"
    t.check_constraint "anonymized_at IS NOT NULL OR (companion_name IS NULL) = (companion_attendance IS NULL)", name: "ck_transport_trip_passengers_companion"
    t.check_constraint "num_nonnulls(regulation_request_id, appointment_id, tfd_case_id, transport_series_id) = ((origin::text <> 'exception'::text))::integer AND (regulation_request_id IS NOT NULL) = (origin::text = 'regulation'::text) AND (appointment_id IS NOT NULL) = (origin::text = 'appointment'::text) AND (tfd_case_id IS NOT NULL) = (origin::text = 'tfd'::text) AND (transport_series_id IS NOT NULL) = (origin::text = 'series'::text) AND (origin::text = 'exception'::text) = (exception_reason IS NOT NULL)", name: "ck_transport_trip_passengers_origin"
    t.check_constraint "origin::text = ANY (ARRAY['regulation'::text, 'appointment'::text, 'tfd'::text, 'series'::text, 'exception'::text]::text[]) AND (exception_reason IS NULL OR exception_reason::text = ANY (ARRAY['follow_up_return'::text, 'legacy_patient'::text, 'scheduling_pending'::text, 'other'::text]::text[])) AND attendance::text = ANY (ARRAY['pending'::text, 'boarded'::text, 'no_show'::text]::text[]) AND (companion_attendance IS NULL OR companion_attendance::text = ANY (ARRAY['pending'::text, 'boarded'::text, 'no_show'::text]::text[]))", name: "ck_transport_trip_passengers_domains"
  end

  create_table "transport_trip_stops", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "kind", null: false
    t.string "label", limit: 120, null: false
    t.integer "position", limit: 2, null: false
    t.uuid "transport_destination_id"
    t.uuid "transport_trip_id", null: false
    t.index ["transport_trip_id", "position"], name: "idx_transport_trip_stops_position", unique: true
    t.check_constraint "kind::text = ANY (ARRAY['boarding'::text, 'destination'::text]::text[]) AND position >= 1 AND (kind::text = 'destination'::text) = (transport_destination_id IS NOT NULL)", name: "ck_transport_trip_stops_kind"
  end

  create_table "transport_trips", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.text "cancel_reason"
    t.datetime "cancelled_at"
    t.uuid "cancelled_by_user_id"
    t.datetime "confirmed_at"
    t.datetime "created_at", null: false
    t.uuid "created_by_user_id", null: false
    t.date "date", null: false
    t.datetime "departure_at", null: false
    t.datetime "return_at", null: false
    t.datetime "started_at"
    t.string "status", default: "planned", null: false
    t.uuid "transport_driver_id"
    t.uuid "transport_series_id"
    t.uuid "transport_vehicle_id"
    t.datetime "updated_at", null: false
    t.index ["date", "status"], name: "idx_transport_trips_date_status"
    t.index ["transport_driver_id"], name: "idx_transport_trips_driver", where: "(transport_driver_id IS NOT NULL)"
    t.index ["transport_series_id"], name: "idx_transport_trips_series", where: "(transport_series_id IS NOT NULL)"
    t.check_constraint "(status::text <> ALL (ARRAY['confirmed'::text, 'in_progress'::text, 'done'::text])) OR (transport_vehicle_id IS NOT NULL AND transport_driver_id IS NOT NULL)", name: "ck_transport_trips_staffed"
    t.check_constraint "(status::text = 'cancelled'::text) = (cancelled_at IS NOT NULL)", name: "ck_transport_trips_cancel"
    t.check_constraint "return_at > departure_at AND return_at <= (departure_at + '72 hours'::interval)", name: "ck_transport_trips_range"
    t.check_constraint "status::text = ANY (ARRAY['planned'::text, 'confirmed'::text, 'in_progress'::text, 'done'::text, 'cancelled'::text]::text[])", name: "ck_transport_trips_status"
    t.exclusion_constraint "transport_vehicle_id WITH =, tsrange(departure_at, return_at) WITH &&", where: "status::text <> 'cancelled'::text AND transport_vehicle_id IS NOT NULL", using: :gist, name: "excl_transport_trips_vehicle"
    t.exclusion_constraint "transport_driver_id WITH =, tsrange(departure_at, return_at) WITH &&", where: "status::text <> 'cancelled'::text AND transport_driver_id IS NOT NULL", using: :gist, name: "excl_transport_trips_driver"
  end

  create_table "transport_vehicles", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.boolean "active", default: true, null: false
    t.string "cnes", limit: 7
    t.datetime "created_at", null: false
    t.string "kind", null: false
    t.string "model", limit: 80, null: false
    t.string "plate", limit: 7, null: false
    t.string "renavam", limit: 11, null: false
    t.string "renem_code", limit: 20
    t.integer "seats", null: false
    t.datetime "updated_at", null: false
    t.uuid "updated_by_user_id", null: false
    t.integer "wheelchair_spots", default: 0, null: false
    t.index ["plate"], name: "idx_transport_vehicles_plate", unique: true
    t.index ["renavam"], name: "idx_transport_vehicles_renavam", unique: true
    t.check_constraint "kind::text = ANY (ARRAY['van'::text, 'minibus'::text, 'bus'::text, 'car'::text, 'ambulance_a'::text]::text[]) AND plate::text ~ '^[A-Z]{3}[0-9][A-Z0-9][0-9]{2}$'::text AND renavam::text ~ '^[0-9]{11}$'::text AND (cnes IS NULL OR cnes::text ~ '^[0-9]{7}$'::text)", name: "ck_transport_vehicles_domains"
    t.check_constraint "seats >= 1 AND seats <= 60 AND wheelchair_spots >= 0 AND wheelchair_spots <= 10", name: "ck_transport_vehicles_ranges"
  end

  create_table "triage_offer_daily_counts", force: :cascade do |t|
    t.date "day", null: false
    t.integer "offered", null: false
    t.string "protocol_name", null: false
    t.index ["day", "protocol_name"], name: "idx_triage_offer_daily_counts_cell", unique: true
    t.check_constraint "offered >= 1", name: "ck_triage_offer_daily_counts_offered"
  end

  create_table "triage_offers", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.date "available_from"
    t.date "available_until"
    t.datetime "created_at", null: false
    t.boolean "enabled", default: true, null: false
    t.integer "position", default: 1, null: false
    t.string "protocol_name", null: false
    t.jsonb "restriction"
    t.boolean "suggestion_only", default: false, null: false
    t.datetime "updated_at", null: false
    t.uuid "updated_by_user_id", null: false
    t.index ["protocol_name"], name: "index_triage_offers_on_protocol_name", unique: true
    t.index ["updated_by_user_id"], name: "index_triage_offers_on_updated_by_user_id"
    t.check_constraint "available_from IS NULL OR available_until IS NULL OR available_until >= available_from", name: "ck_triage_offers_period"
    t.check_constraint "position >= 1 AND position <= 10000", name: "ck_triage_offers_position"
  end

  create_table "triage_suggestions", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "citizen_id", null: false
    t.timestamptz "created_at", null: false
    t.string "protocol_name", null: false
    t.timestamptz "resolved_at"
    t.uuid "source_triage_id", null: false
    t.string "status", default: "pending", null: false
    t.uuid "taken_triage_id"
    t.index ["citizen_id", "protocol_name"], name: "idx_triage_suggestions_one_pending", unique: true, where: "((status)::text = 'pending'::text)"
    t.index ["citizen_id", "status"], name: "idx_triage_suggestions_citizen_status"
    t.index ["source_triage_id"], name: "index_triage_suggestions_on_source_triage_id"
    t.index ["taken_triage_id"], name: "index_triage_suggestions_on_taken_triage_id"
    t.check_constraint "status::text = ANY (ARRAY['pending', 'taken', 'expired']::text[])", name: "ck_triage_suggestions_status"
    t.check_constraint "(status::text = 'pending'::text) = (resolved_at IS NULL)", name: "ck_triage_suggestions_resolved"
    t.check_constraint "(status::text = 'taken'::text) = (taken_triage_id IS NOT NULL)", name: "ck_triage_suggestions_taken"
  end

  create_table "triages", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.timestamptz "anonymized_at"
    t.jsonb "answers", default: {}, null: false
    t.datetime "completed_at"
    t.uuid "conversation_id", null: false
    t.datetime "created_at", null: false
    t.string "current_step"
    t.uuid "neighborhood_id"
    t.jsonb "outcome"
    t.integer "priority"
    t.uuid "protocol_definition_id", null: false
    t.string "protocol_name", null: false
    t.string "status", default: "in_progress", null: false
    t.string "tier"
    t.datetime "updated_at", null: false
    t.index ["conversation_id", "created_at"], name: "index_triages_on_conversation_id_and_created_at"
    t.index ["conversation_id", "status"], name: "index_triages_on_conversation_id_and_status"
    t.index ["conversation_id"], name: "idx_triagens_one_in_progress_per_conversation", unique: true, where: "((status)::text = 'in_progress'::text)"
    t.index ["conversation_id"], name: "index_triages_on_conversation_id"
    t.index ["neighborhood_id", "created_at"], name: "idx_triages_neighborhood_created"
    t.index ["protocol_definition_id"], name: "index_triages_on_protocol_definition_id"
    t.index ["status"], name: "index_triages_on_status"
    t.index ["tier"], name: "index_triages_on_tier"
    t.check_constraint "status::text = ANY (ARRAY['in_progress'::character varying::text, 'completed'::character varying::text, 'aborted_by_revocation'::character varying::text, 'aborted_by_timeout'::character varying::text, 'aborted_by_cancellation'::character varying::text])", name: "ck_triagens_status"
  end

  create_table "urgency_administrations", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "administered_at"
    t.string "cbo_code", limit: 6, null: false
    t.datetime "created_at", null: false
    t.uuid "professional_link_id", null: false
    t.text "reason"
    t.datetime "recorded_at", null: false
    t.uuid "recorded_by_user_id", null: false
    t.datetime "scheduled_at"
    t.string "status", null: false
    t.uuid "stock_lot_id"
    t.decimal "stock_quantity", precision: 12, scale: 2
    t.uuid "urgency_encounter_id", null: false
    t.uuid "urgency_prescription_item_id", null: false
    t.index ["urgency_encounter_id", "recorded_at"], name: "idx_urgency_administrations_encounter"
    t.index ["urgency_prescription_item_id", "administered_at"], name: "idx_urgency_administrations_item"
    t.index ["urgency_prescription_item_id", "scheduled_at"], name: "idx_urgency_administrations_slot", unique: true, where: "(scheduled_at IS NOT NULL)"
    t.check_constraint "(status::text = 'administered'::text) = (administered_at IS NOT NULL)", name: "ck_urgency_administrations_administered_at"
    t.check_constraint "(status::text = 'administered'::text) = (reason IS NULL)", name: "ck_urgency_administrations_reason"
    t.check_constraint "status::text = ANY (ARRAY['administered'::text, 'not_administered'::text, 'refused'::text])", name: "ck_urgency_administrations_status"
    t.check_constraint "(stock_lot_id IS NULL) = (stock_quantity IS NULL)", name: "ck_urgency_administrations_stock_pair"
    t.check_constraint "stock_lot_id IS NULL OR status::text = 'administered'::text", name: "ck_urgency_administrations_stock_status"
    t.check_constraint "stock_quantity IS NULL OR stock_quantity > 0::numeric", name: "ck_urgency_administrations_stock_quantity"
  end

  create_table "urgency_bed_stays", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "end_kind"
    t.datetime "ended_at"
    t.uuid "ended_by_user_id"
    t.uuid "health_unit_id", null: false
    t.datetime "started_at", null: false
    t.uuid "started_by_user_id", null: false
    t.datetime "updated_at", null: false
    t.uuid "urgency_bed_id", null: false
    t.uuid "urgency_encounter_id", null: false
    t.index ["health_unit_id", "started_at"], name: "idx_urgency_bed_stays_unit_started"
    t.index ["urgency_encounter_id", "started_at"], name: "idx_urgency_bed_stays_encounter_started"
    t.index ["urgency_encounter_id"], name: "idx_urgency_bed_stays_open_encounter", unique: true, where: "(ended_at IS NULL)"
    t.check_constraint "(ended_at IS NULL) = (end_kind IS NULL) AND (ended_at IS NULL) = (ended_by_user_id IS NULL)", name: "ck_urgency_bed_stays_closing"
    t.check_constraint "end_kind IS NULL OR (end_kind::text = ANY (ARRAY['bed_change'::text, 'observation_ended'::text, 'outcome'::text]))", name: "ck_urgency_bed_stays_end_kind"
    t.check_constraint "ended_at IS NULL OR ended_at >= started_at", name: "ck_urgency_bed_stays_times"
    t.exclusion_constraint "urgency_bed_id WITH =, tsrange(started_at, COALESCE(ended_at, 'infinity'::timestamp without time zone)) WITH &&", using: :gist, name: "excl_urgency_bed_stays_bed"
  end

  create_table "urgency_beds", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.boolean "active", default: true, null: false
    t.datetime "created_at", null: false
    t.uuid "health_unit_id", null: false
    t.string "label", limit: 20, null: false
    t.datetime "updated_at", null: false
    t.uuid "updated_by_user_id", null: false
    t.index ["health_unit_id", "label"], name: "idx_urgency_beds_label", unique: true
    t.check_constraint "char_length(btrim(label::text)) >= 1 AND char_length(btrim(label::text)) <= 20", name: "ck_urgency_beds_label"
  end

  create_table "urgency_classifications", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "cbo_code", limit: 6, null: false
    t.uuid "classified_by_user_id", null: false
    t.string "color", null: false
    t.text "complaint", null: false
    t.datetime "created_at", null: false
    t.text "criterion"
    t.text "justification"
    t.integer "max_wait_minutes", null: false
    t.integer "pain_scale", limit: 2, null: false
    t.integer "position", limit: 2, null: false
    t.uuid "professional_link_id", null: false
    t.uuid "protocol_definition_id"
    t.string "suggested_color"
    t.string "suggested_rule_id", limit: 40
    t.uuid "urgency_encounter_id", null: false
    t.text "vital_signs", null: false
    t.index ["urgency_encounter_id", "position"], name: "idx_urgency_classifications_position", unique: true
    t.check_constraint "(suggested_color IS NULL) = (suggested_rule_id IS NULL)", name: "ck_urgency_classifications_suggestion"
    t.check_constraint "NOT suggested_color::text IS DISTINCT FROM color::text OR justification IS NOT NULL", name: "ck_urgency_classifications_justification"
    t.check_constraint "\"position\" >= 1 AND (color::text = ANY (ARRAY['red'::text, 'orange'::text, 'yellow'::text, 'green'::text, 'blue'::text])) AND (suggested_color IS NULL OR (suggested_color::text = ANY (ARRAY['red'::text, 'orange'::text, 'yellow'::text, 'green'::text, 'blue'::text]))) AND pain_scale >= 0 AND pain_scale <= 10 AND max_wait_minutes >= 0 AND max_wait_minutes <= 1440 AND cbo_code::text ~ '^[0-9]{6}$'::text", name: "ck_urgency_classifications_domains"
  end

  create_table "urgency_encounters", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "attendance_id", null: false
    t.uuid "consultation_id"
    t.datetime "created_at", null: false
    t.uuid "current_classification_id"
    t.datetime "first_classified_at"
    t.uuid "provisional_patient_id"
    t.string "state", default: "waiting_classification", null: false
    t.datetime "updated_at", null: false
    t.index ["attendance_id"], name: "idx_urgency_encounters_attendance", unique: true
    t.check_constraint "(current_classification_id IS NULL) = (first_classified_at IS NULL) AND (state::text <> 'waiting_classification'::text OR current_classification_id IS NULL) AND ((state::text <> ALL (ARRAY['classified'::text, 'in_care'::text])) OR current_classification_id IS NOT NULL)", name: "ck_urgency_encounters_classification"
    t.check_constraint "state::text = ANY (ARRAY['waiting_classification'::text, 'classified'::text, 'in_care'::text, 'closed'::text])", name: "ck_urgency_encounters_state"
  end

  create_table "urgency_outcomes", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "counter_referral_health_team_id"
    t.uuid "counter_referral_health_unit_id"
    t.datetime "created_at", null: false
    t.text "destination"
    t.text "error_reason"
    t.string "kind", null: false
    t.datetime "recorded_at", null: false
    t.uuid "recorded_by_user_id", null: false
    t.integer "return_days", limit: 2
    t.text "return_reason"
    t.uuid "urgency_encounter_id", null: false
    t.text "vacancy_request"
    t.index ["counter_referral_health_unit_id", "recorded_at"], name: "idx_urgency_outcomes_counter_referral", where: "(counter_referral_health_unit_id IS NOT NULL)"
    t.index ["urgency_encounter_id"], name: "idx_urgency_outcomes_encounter", unique: true
    t.check_constraint "(kind::text = 'discharged_to_primary_care'::text) = (return_days IS NOT NULL) AND (return_days IS NULL) = (return_reason IS NULL)", name: "ck_urgency_outcomes_return"
    t.check_constraint "(kind::text = 'registered_in_error'::text) = (error_reason IS NOT NULL)", name: "ck_urgency_outcomes_error_reason"
    t.check_constraint "(kind::text = 'transferred'::text) = (destination IS NOT NULL)", name: "ck_urgency_outcomes_destination"
    t.check_constraint "(kind::text = ANY (ARRAY['discharged'::text, 'discharged_to_primary_care'::text, 'transferred'::text, 'left_without_care'::text, 'left_against_advice'::text, 'death'::text, 'registered_in_error'::text])) AND (return_days IS NULL OR return_days >= 1 AND return_days <= 90)", name: "ck_urgency_outcomes_domains"
    t.check_constraint "counter_referral_health_unit_id IS NULL OR kind::text = 'discharged_to_primary_care'::text", name: "ck_urgency_outcomes_counter_referral"
    t.check_constraint "vacancy_request IS NULL OR kind::text = 'transferred'::text", name: "ck_urgency_outcomes_vacancy_request"
  end

  create_table "urgency_prescription_items", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "catalog_item_id", null: false
    t.integer "catmat_code", null: false
    t.string "controlled_list", limit: 3
    t.datetime "created_at", null: false
    t.decimal "dose", precision: 10, scale: 3, null: false
    t.string "dose_unit", limit: 20, null: false
    t.datetime "first_dose_at", null: false
    t.string "frequency_kind", null: false
    t.text "instructions"
    t.integer "interval_hours", limit: 2
    t.integer "max_per_day", limit: 2
    t.integer "position", limit: 2, null: false
    t.string "route", limit: 20, null: false
    t.decimal "stock_quantity_per_dose", precision: 12, scale: 2, default: "1.0", null: false
    t.string "stock_unit", limit: 20, null: false
    t.uuid "urgency_prescription_id", null: false
    t.index ["catalog_item_id"], name: "idx_urgency_prescription_items_catalog"
    t.index ["urgency_prescription_id", "position"], name: "idx_urgency_prescription_items_position", unique: true
    t.check_constraint "\"position\" >= 1 AND \"position\" <= 20", name: "ck_urgency_prescription_items_position"
    t.check_constraint "(frequency_kind::text = 'if_needed'::text) = (max_per_day IS NOT NULL)", name: "ck_urgency_prescription_items_max_pair"
    t.check_constraint "(frequency_kind::text = 'interval'::text) = (interval_hours IS NOT NULL)", name: "ck_urgency_prescription_items_interval_pair"
    t.check_constraint "dose > 0::numeric", name: "ck_urgency_prescription_items_dose"
    t.check_constraint "dose_unit::text = ANY (ARRAY['mg'::text, 'mcg'::text, 'g'::text, 'mL'::text, 'UI'::text, 'mEq'::text, 'gota'::text, 'comprimido'::text, 'capsula'::text, 'ampola'::text, 'frasco'::text, 'jato'::text, 'aplicacao'::text, 'sache'::text])", name: "ck_urgency_prescription_items_dose_unit"
    t.check_constraint "frequency_kind::text = ANY (ARRAY['once'::text, 'interval'::text, 'if_needed'::text])", name: "ck_urgency_prescription_items_frequency_kind"
    t.check_constraint "interval_hours IS NULL OR interval_hours >= 1 AND interval_hours <= 24", name: "ck_urgency_prescription_items_interval_range"
    t.check_constraint "max_per_day IS NULL OR max_per_day >= 1 AND max_per_day <= 24", name: "ck_urgency_prescription_items_max_range"
    t.check_constraint "route::text = ANY (ARRAY['oral'::text, 'sublingual'::text, 'topical'::text, 'ophthalmic'::text, 'otic'::text, 'nasal'::text, 'inhalation'::text, 'vaginal'::text, 'rectal'::text, 'intramuscular'::text, 'intravenous'::text, 'subcutaneous'::text, 'other'::text])", name: "ck_urgency_prescription_items_route"
    t.check_constraint "stock_quantity_per_dose > 0::numeric AND stock_quantity_per_dose <= 99999.99", name: "ck_urgency_prescription_items_stock_quantity"
  end

  create_table "urgency_prescriptions", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "cbo_code", limit: 6, null: false
    t.datetime "created_at", null: false
    t.datetime "prescribed_at", null: false
    t.uuid "prescribed_by_user_id", null: false
    t.uuid "professional_link_id", null: false
    t.string "status", default: "active", null: false
    t.datetime "status_changed_at"
    t.uuid "status_changed_by_user_id"
    t.uuid "supersedes_id"
    t.text "suspension_reason"
    t.datetime "updated_at", null: false
    t.uuid "urgency_encounter_id", null: false
    t.integer "version", null: false
    t.index ["urgency_encounter_id", "version"], name: "idx_urgency_prescriptions_version", unique: true
    t.index ["urgency_encounter_id"], name: "idx_urgency_prescriptions_active", unique: true, where: "((status)::text = 'active'::text)"
    t.check_constraint "(status::text = 'active'::text) = (status_changed_at IS NULL) AND (status_changed_at IS NULL) = (status_changed_by_user_id IS NULL)", name: "ck_urgency_prescriptions_closing"
    t.check_constraint "(status::text = 'suspended'::text) = (suspension_reason IS NOT NULL)", name: "ck_urgency_prescriptions_suspended"
    t.check_constraint "status::text = ANY (ARRAY['active'::text, 'superseded'::text, 'suspended'::text, 'ended'::text])", name: "ck_urgency_prescriptions_status"
    t.check_constraint "version >= 1 AND ((version = 1) = (supersedes_id IS NULL))", name: "ck_urgency_prescriptions_version"
  end

  create_table "urgency_stock_shortfalls", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "catalog_item_id", null: false
    t.string "cause", null: false
    t.datetime "created_at", null: false
    t.decimal "quantity", precision: 12, scale: 2, null: false
    t.datetime "reconciled_at"
    t.uuid "reconciled_by_user_id"
    t.text "reconciliation_note"
    t.uuid "stock_location_id"
    t.datetime "updated_at", null: false
    t.uuid "urgency_administration_id", null: false
    t.index ["stock_location_id", "reconciled_at", "created_at"], name: "idx_urgency_stock_shortfalls_location"
    t.index ["urgency_administration_id"], name: "idx_urgency_stock_shortfalls_administration", unique: true
    t.check_constraint "(cause::text = 'no_location'::text) = (stock_location_id IS NULL)", name: "ck_urgency_stock_shortfalls_location"
    t.check_constraint "(reconciled_at IS NULL) = (reconciled_by_user_id IS NULL) AND (reconciled_at IS NULL) = (reconciliation_note IS NULL)", name: "ck_urgency_stock_shortfalls_reconciliation"
    t.check_constraint "cause::text = ANY (ARRAY['no_location'::text, 'insufficient_balance'::text, 'lot_unavailable'::text])", name: "ck_urgency_stock_shortfalls_cause"
    t.check_constraint "quantity > 0::numeric", name: "ck_urgency_stock_shortfalls_quantity"
  end

  create_table "users", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.datetime "deactivated_at"
    t.string "email_address", null: false
    t.integer "last_otp_step"
    t.boolean "otp_enabled", default: false, null: false
    t.datetime "otp_pending_at"
    t.jsonb "otp_pending_recovery_codes", default: [], null: false
    t.string "otp_pending_secret"
    t.jsonb "otp_recovery_codes", default: [], null: false
    t.string "otp_secret"
    t.string "password_digest", null: false
    t.datetime "updated_at", null: false
    t.index "lower((email_address)::text)", name: "index_users_on_lower_email", unique: true
  end

  create_table "vaccination_record_checks", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "checked_at", null: false
    t.uuid "checked_by_user_id"
    t.string "mode", null: false
    t.uuid "patient_id", null: false
    t.uuid "vaccine_room_id"
    t.index ["patient_id", "checked_at"], name: "idx_vaccination_record_checks_patient"
    t.check_constraint "(mode::text = 'born_after_go_live'::text) = (checked_by_user_id IS NULL)", name: "ck_vaccination_record_checks_author"
    t.check_constraint "mode::text = ANY (ARRAY['transcribed'::text, 'confirmed_complete'::text, 'born_after_go_live'::text])", name: "ck_vaccination_record_checks_mode"
  end

  create_table "vaccination_settings", id: :smallint, default: nil, force: :cascade do |t|
    t.date "go_live_on"
    t.datetime "updated_at", null: false
    t.uuid "updated_by_user_id"
    t.check_constraint "id = 1", name: "ck_vaccination_settings_singleton"
  end

  create_table "vaccination_statuses", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.integer "age_months", null: false
    t.boolean "checked", default: false, null: false
    t.date "computed_on", null: false
    t.integer "doses_applied", default: 0, null: false
    t.date "due_on"
    t.string "immunobiological_code", limit: 10, null: false
    t.string "next_dose_code", limit: 10
    t.uuid "patient_id", null: false
    t.string "series", limit: 40, null: false
    t.string "status", null: false
    t.index ["patient_id", "series"], name: "idx_vaccination_statuses_series", unique: true
    t.index ["status", "immunobiological_code"], name: "idx_vaccination_statuses_status"
    t.check_constraint "doses_applied >= 0 AND age_months >= 0", name: "ck_vaccination_statuses_counts"
    t.check_constraint "status::text = ANY (ARRAY['due'::text, 'overdue'::text, 'upcoming'::text, 'complete'::text, 'unchecked'::text])", name: "ck_vaccination_statuses_status"
  end

  create_table "vaccine_room_staff", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "granted_at", null: false
    t.uuid "granted_by_user_id", null: false
    t.datetime "revoked_at"
    t.uuid "revoked_by_user_id"
    t.string "role", null: false
    t.uuid "user_id", null: false
    t.uuid "vaccine_room_id", null: false
    t.index ["user_id"], name: "idx_vaccine_room_staff_user"
    t.index ["vaccine_room_id", "user_id", "role"], name: "idx_vaccine_room_staff_active", unique: true, where: "(revoked_at IS NULL)"
    t.check_constraint "(revoked_at IS NULL) = (revoked_by_user_id IS NULL)", name: "ck_vaccine_room_staff_revoked"
    t.check_constraint "role::text = ANY (ARRAY['vaccinator'::text, 'room_lead'::text])", name: "ck_vaccine_room_staff_role"
  end

  create_table "vaccine_rooms", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.boolean "active", default: true, null: false
    t.datetime "created_at", null: false
    t.uuid "health_unit_id", null: false
    t.string "name", limit: 120, null: false
    t.uuid "stock_location_id", null: false
    t.datetime "updated_at", null: false
    t.uuid "updated_by_user_id", null: false
    t.index ["health_unit_id"], name: "idx_vaccine_rooms_unit", unique: true
    t.index ["stock_location_id"], name: "idx_vaccine_rooms_location", unique: true
  end

  create_table "vector_cadences", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.integer "days", null: false
    t.uuid "neighborhood_id"
    t.string "risk_class"
    t.boolean "strategic_point", default: false, null: false
    t.datetime "updated_at", null: false
    t.integer "version", default: 1, null: false
    t.index ["neighborhood_id", "risk_class", "strategic_point"], name: "idx_vector_cadences_key", unique: true, nulls_not_distinct: true
    t.check_constraint "days >= 7 AND days <= 365", name: "ck_vector_cadences_days"
    t.check_constraint "risk_class IS NULL OR (risk_class)::text = ANY (ARRAY['green'::character varying::text, 'yellow'::character varying::text, 'red'::character varying::text, 'gray'::character varying::text, 'purple'::character varying::text])", name: "ck_vector_cadences_risk_class"
    t.check_constraint "NOT strategic_point OR risk_class IS NULL", name: "ck_vector_cadences_strategic_point"
    t.check_constraint "version >= 1", name: "ck_vector_cadences_version"
  end

  create_table "vector_control_settings", id: :smallint, default: nil, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.uuid "stock_location_id"
    t.datetime "updated_at", null: false
    t.integer "version", default: 1, null: false
    t.check_constraint "id = 1", name: "ck_vector_control_settings_singleton"
    t.check_constraint "version >= 1", name: "ck_vector_control_settings_version"
  end

  create_table "vector_cycles", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.date "ends_on", null: false
    t.integer "number", null: false
    t.date "starts_on", null: false
    t.datetime "updated_at", null: false
    t.integer "version", default: 1, null: false
    t.integer "year", null: false
    t.index ["year", "number"], name: "idx_vector_cycles_number", unique: true
    t.check_constraint "starts_on <= ends_on", name: "ck_vector_cycles_dates"
    t.check_constraint "number >= 1 AND number <= 12", name: "ck_vector_cycles_number"
    t.check_constraint "version >= 1", name: "ck_vector_cycles_version"
    t.exclusion_constraint "daterange(starts_on, ends_on, '[]'::text) WITH &&", using: :gist, name: "excl_vector_cycles_overlap"
  end

  create_table "vector_inspection_deposits", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.integer "eliminated", null: false
    t.integer "existing", null: false
    t.string "group", null: false
    t.integer "treated", null: false
    t.uuid "vector_inspection_id", null: false
    t.integer "with_larvae", null: false
    t.integer "with_water", null: false
    t.index ["vector_inspection_id", "group"], name: "idx_vector_inspection_deposits_group", unique: true
    t.check_constraint "\"group\"::text = ANY (ARRAY['A1'::text, 'A2'::text, 'B'::text, 'C'::text, 'D1'::text, 'D2'::text, 'E'::text])", name: "ck_vector_inspection_deposits_group"
    t.check_constraint "existing >= 0 AND existing <= 999 AND with_water >= 0 AND with_water <= 999 AND with_larvae >= 0 AND with_larvae <= 999 AND eliminated >= 0 AND eliminated <= 999 AND treated >= 0 AND treated <= 999", name: "ck_vector_inspection_deposits_range"
    t.check_constraint "with_water <= existing AND with_larvae <= with_water AND eliminated <= existing AND treated <= with_water", name: "ck_vector_inspection_deposits_counts"
  end

  create_table "vector_inspection_measures", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.decimal "charges", precision: 8, scale: 2
    t.datetime "created_at", null: false
    t.string "method", null: false
    t.decimal "quantity", precision: 12, scale: 2
    t.uuid "vector_inspection_id", null: false
    t.uuid "vector_product_id"
    t.index ["vector_inspection_id", "method", "vector_product_id"], name: "idx_vector_inspection_measures_key", unique: true, nulls_not_distinct: true
    t.index ["vector_product_id"], name: "idx_vector_inspection_measures_product"
    t.check_constraint "(method::text = 'mechanical'::text) = (vector_product_id IS NULL) AND (vector_product_id IS NULL) = (charges IS NULL) AND (charges IS NULL) = (quantity IS NULL)", name: "ck_vector_inspection_measures_product"
    t.check_constraint "charges IS NULL OR (charges > 0::numeric AND charges <= 999::numeric)", name: "ck_vector_inspection_measures_charges"
    t.check_constraint "method::text = ANY (ARRAY['mechanical'::text, 'focal'::text, 'perifocal'::text, 'spatial'::text])", name: "ck_vector_inspection_measures_method"
    t.check_constraint "quantity IS NULL OR quantity > 0::numeric", name: "ck_vector_inspection_measures_quantity"
  end

  create_table "vector_inspections", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "activity", null: false
    t.uuid "city_block_id"
    t.datetime "created_at", null: false
    t.boolean "educational_action", null: false
    t.timestamptz "entered_at"
    t.uuid "home_visit_id", null: false
    t.uuid "household_id", null: false
    t.timestamptz "left_at"
    t.uuid "liraa_draw_item_id"
    t.boolean "recovered", default: false, null: false
    t.string "situation", null: false
    t.uuid "transmission_block_id"
    t.string "work_type", null: false
    t.index ["home_visit_id"], name: "idx_vector_inspections_visit", unique: true
    t.index ["household_id"], name: "idx_vector_inspections_household"
    t.index ["liraa_draw_item_id"], name: "idx_vector_inspections_draw_item", where: "(liraa_draw_item_id IS NOT NULL)"
    t.index ["transmission_block_id"], name: "idx_vector_inspections_block", where: "(transmission_block_id IS NOT NULL)"
    t.check_constraint "(entered_at IS NULL) = (left_at IS NULL)", name: "ck_vector_inspections_times"
    t.check_constraint "activity::text = ANY (ARRAY['li'::text, 'li_t'::text, 'pe'::text, 'ie'::text, 'transmission_block'::text, 'liraa'::text])", name: "ck_vector_inspections_activity"
    t.check_constraint "situation::text = ANY (ARRAY['worked'::text, 'closed'::text, 'refused'::text, 'vacant'::text])", name: "ck_vector_inspections_situation"
    t.check_constraint "work_type::text = ANY (ARRAY['routine'::text, 'pending'::text])", name: "ck_vector_inspections_work_type"
  end

  create_table "vector_parameter_versions", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.uuid "created_by_user_id", null: false
    t.jsonb "values", null: false
    t.integer "version", null: false
    t.index ["version"], name: "idx_vector_parameter_versions_version", unique: true
    t.check_constraint "jsonb_typeof(\"values\") = 'object'::text", name: "ck_vector_parameter_versions_values"
    t.check_constraint "version >= 1", name: "ck_vector_parameter_versions_version"
  end

  create_table "vector_products", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.boolean "active", default: true, null: false
    t.integer "catmat_code"
    t.decimal "charge_size", precision: 10, scale: 2, null: false
    t.string "code", limit: 10, null: false
    t.datetime "created_at", null: false
    t.string "name", limit: 80, null: false
    t.string "unit", null: false
    t.datetime "updated_at", null: false
    t.text "uses", null: false, array: true
    t.integer "version", default: 1, null: false
    t.index "lower((code)::text)", name: "idx_vector_products_code", unique: true
    t.check_constraint "cardinality(uses) >= 1 AND uses <@ ARRAY['focal'::text, 'perifocal'::text, 'spatial'::text, 'rabies_vaccine'::text, 'collar'::text]", name: "ck_vector_products_uses"
    t.check_constraint "NOT (uses && ARRAY['rabies_vaccine'::text, 'collar'::text]) OR (cardinality(uses) = 1 AND unit::text = 'un'::text AND charge_size = 1::numeric)", name: "ck_vector_products_zoonoses_uses"
    t.check_constraint "catmat_code IS NULL OR catmat_code > 0", name: "ck_vector_products_catmat"
    t.check_constraint "charge_size > 0::numeric", name: "ck_vector_products_charge_size"
    t.check_constraint "unit::text = ANY (ARRAY['g'::text, 'ml'::text, 'un'::text])", name: "ck_vector_products_unit"
    t.check_constraint "version >= 1", name: "ck_vector_products_version"
  end

  create_table "vector_samples", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.integer "aegypti_larvae"
    t.integer "albopictus_larvae"
    t.datetime "created_at", null: false
    t.string "deposit_group", null: false
    t.integer "examined_larvae"
    t.string "label", null: false
    t.integer "larvae_collected", null: false
    t.integer "number", null: false
    t.timestamptz "result_at"
    t.uuid "result_by_user_id"
    t.text "result_note"
    t.datetime "updated_at", null: false
    t.uuid "vector_inspection_id", null: false
    t.integer "version", default: 1, null: false
    t.index ["created_at"], name: "idx_vector_samples_pending", where: "(result_at IS NULL)"
    t.index ["label"], name: "idx_vector_samples_label", unique: true
    t.index ["vector_inspection_id", "number"], name: "idx_vector_samples_number", unique: true
    t.check_constraint "aegypti_larvae IS NULL OR (aegypti_larvae >= 0 AND albopictus_larvae >= 0 AND aegypti_larvae + albopictus_larvae <= examined_larvae)", name: "ck_vector_samples_species"
    t.check_constraint "deposit_group::text = ANY (ARRAY['A1'::text, 'A2'::text, 'B'::text, 'C'::text, 'D1'::text, 'D2'::text, 'E'::text])", name: "ck_vector_samples_deposit_group"
    t.check_constraint "examined_larvae IS NULL OR (examined_larvae >= 0 AND examined_larvae <= larvae_collected)", name: "ck_vector_samples_examined"
    t.check_constraint "larvae_collected >= 1 AND larvae_collected <= 10", name: "ck_vector_samples_larvae"
    t.check_constraint "num_nonnulls(examined_larvae, aegypti_larvae, albopictus_larvae, result_at, result_by_user_id) = ANY (ARRAY[0, 5]) AND (result_note IS NULL OR result_at IS NOT NULL)", name: "ck_vector_samples_result"
    t.check_constraint "number >= 1 AND number <= 99", name: "ck_vector_samples_number"
    t.check_constraint "version >= 1", name: "ck_vector_samples_version"
  end

  create_table "vector_stock_shortfalls", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "cause", null: false
    t.uuid "collar_id"
    t.datetime "created_at", null: false
    t.date "occurred_on", null: false
    t.decimal "quantity", precision: 12, scale: 2, null: false
    t.uuid "rabies_vaccination_id"
    t.datetime "reconciled_at"
    t.uuid "reconciled_by_user_id"
    t.text "reconciliation_note"
    t.string "source", null: false
    t.uuid "stock_location_id"
    t.datetime "updated_at", null: false
    t.uuid "vector_inspection_measure_id"
    t.uuid "vector_product_id", null: false
    t.integer "version", default: 1, null: false
    t.index ["collar_id"], name: "idx_vector_stock_shortfalls_collar", unique: true, where: "(collar_id IS NOT NULL)"
    t.index ["rabies_vaccination_id"], name: "idx_vector_stock_shortfalls_rabies_vaccination", unique: true, where: "(rabies_vaccination_id IS NOT NULL)"
    t.index ["stock_location_id", "reconciled_at", "created_at"], name: "idx_vector_stock_shortfalls_location"
    t.index ["vector_inspection_measure_id"], name: "idx_vector_stock_shortfalls_measure", unique: true
    t.check_constraint "(cause::text = 'no_location'::text) = (stock_location_id IS NULL)", name: "ck_vector_stock_shortfalls_location"
    t.check_constraint "(reconciled_by_user_id IS NULL) = (reconciliation_note IS NULL) AND (reconciled_by_user_id IS NULL OR reconciled_at IS NOT NULL)", name: "ck_vector_stock_shortfalls_reconciliation"
    t.check_constraint "cause::text = ANY (ARRAY['no_location'::text, 'insufficient_balance'::text, 'no_lot'::text])", name: "ck_vector_stock_shortfalls_cause"
    t.check_constraint "(source::text = 'inspection'::text) = (vector_inspection_measure_id IS NOT NULL) AND (source::text = 'vaccination'::text) = (rabies_vaccination_id IS NOT NULL) AND (source::text = 'collar'::text) = (collar_id IS NOT NULL)", name: "ck_vector_stock_shortfalls_reference"
    t.check_constraint "quantity > 0::numeric", name: "ck_vector_stock_shortfalls_quantity"
    t.check_constraint "source::text = ANY (ARRAY['inspection'::text, 'vaccination'::text, 'collar'::text])", name: "ck_vector_stock_shortfalls_source"
    t.check_constraint "version >= 1", name: "ck_vector_stock_shortfalls_version"
  end

  create_table "vector_tasks", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.text "closed_note"
    t.uuid "closed_by_user_id"
    t.datetime "created_at", null: false
    t.uuid "disease_notification_id"
    t.string "kind", null: false
    t.uuid "ovitrap_id"
    t.uuid "ovitrap_reading_id"
    t.string "state", default: "open", null: false
    t.uuid "suggested_block_ids", default: [], null: false, array: true
    t.uuid "transmission_block_id"
    t.datetime "updated_at", null: false
    t.integer "version", default: 1, null: false
    t.index ["disease_notification_id"], name: "idx_vector_tasks_notification"
    t.index ["ovitrap_id"], name: "idx_vector_tasks_open_ovitrap", unique: true, where: "(((state)::text = 'open'::text) AND ((kind)::text = 'ovitrap_intensification'::text))"
    t.index ["ovitrap_reading_id"], name: "idx_vector_tasks_reading"
    t.index ["state", "created_at"], name: "idx_vector_tasks_state"
    t.index ["transmission_block_id"], name: "idx_vector_tasks_block"
    t.check_constraint "(ovitrap_reading_id IS NULL) = (ovitrap_id IS NULL)", name: "ck_vector_tasks_ovitrap"
    t.check_constraint "(state::text = 'open'::text) = (closed_by_user_id IS NULL) AND (closed_note IS NULL OR state::text <> 'open'::text)", name: "ck_vector_tasks_closed"
    t.check_constraint "kind::text = ANY (ARRAY['ovitrap_intensification'::text, 'case_resident_elsewhere'::text, 'block_case_without_place'::text])", name: "ck_vector_tasks_kind"
    t.check_constraint "num_nonnulls(ovitrap_reading_id, disease_notification_id, transmission_block_id) = 1 AND (kind::text = 'ovitrap_intensification'::text) = (ovitrap_reading_id IS NOT NULL) AND (kind::text = 'case_resident_elsewhere'::text) = (disease_notification_id IS NOT NULL) AND (kind::text = 'block_case_without_place'::text) = (transmission_block_id IS NOT NULL)", name: "ck_vector_tasks_reference"
    t.check_constraint "state::text = ANY (ARRAY['open'::text, 'done'::text, 'dismissed'::text])", name: "ck_vector_tasks_state"
    t.check_constraint "version >= 1", name: "ck_vector_tasks_version"
  end

  create_table "vial_openings", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.text "close_reason"
    t.datetime "closed_at"
    t.uuid "closed_by_user_id"
    t.integer "doses_per_vial", null: false
    t.datetime "expires_at", null: false
    t.datetime "opened_at", null: false
    t.uuid "opened_by_user_id", null: false
    t.uuid "stock_lot_id", null: false
    t.integer "technical_loss_doses"
    t.uuid "vaccine_room_id", null: false
    t.index ["stock_lot_id"], name: "idx_vial_openings_lot"
    t.index ["vaccine_room_id", "closed_at"], name: "idx_vial_openings_room"
    t.check_constraint "(closed_at IS NULL) = (technical_loss_doses IS NULL) AND (closed_by_user_id IS NULL) = (close_reason IS NULL) AND (closed_at IS NOT NULL OR closed_by_user_id IS NULL) AND (technical_loss_doses IS NULL OR technical_loss_doses >= 0 AND technical_loss_doses <= doses_per_vial)", name: "ck_vial_openings_closed"
    t.check_constraint "doses_per_vial >= 1 AND doses_per_vial <= 10000", name: "ck_vial_openings_doses"
    t.check_constraint "expires_at > opened_at", name: "ck_vial_openings_expires"
  end

  create_table "waiting_room_displays", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.boolean "active", default: true, null: false
    t.datetime "created_at", null: false
    t.uuid "created_by_user_id", null: false
    t.uuid "health_unit_id", null: false
    t.datetime "last_seen_at"
    t.string "name", limit: 60, null: false
    t.datetime "paired_at"
    t.string "pairing_code_digest", limit: 64
    t.datetime "pairing_expires_at"
    t.datetime "revoked_at"
    t.string "revoked_token_digest", limit: 64
    t.boolean "show_wait_times", default: true, null: false
    t.string "token_digest", limit: 64
    t.datetime "updated_at", null: false
    t.index ["health_unit_id"], name: "idx_waiting_room_displays_unit"
    t.index ["pairing_code_digest"], name: "idx_waiting_room_displays_pairing_code", unique: true, where: "(pairing_code_digest IS NOT NULL)"
    t.index ["revoked_token_digest"], name: "idx_waiting_room_displays_revoked_token", unique: true, where: "(revoked_token_digest IS NOT NULL)"
    t.index ["token_digest"], name: "idx_waiting_room_displays_token", unique: true, where: "(token_digest IS NOT NULL)"
    t.check_constraint "(pairing_code_digest IS NULL) = (pairing_expires_at IS NULL)", name: "ck_waiting_room_displays_pairing"
    t.check_constraint "(token_digest IS NULL OR token_digest::text ~ '^[0-9a-f]{64}$'::text) AND (revoked_token_digest IS NULL OR revoked_token_digest::text ~ '^[0-9a-f]{64}$'::text) AND (pairing_code_digest IS NULL OR pairing_code_digest::text ~ '^[0-9a-f]{64}$'::text)", name: "ck_waiting_room_displays_digests"
  end

  create_table "weekly_negative_reports", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.uuid "health_unit_id", null: false
    t.uuid "recorded_by_user_id", null: false
    t.string "week", limit: 7, null: false
    t.index ["health_unit_id", "week"], name: "idx_weekly_negative_reports_unit_week", unique: true
    t.check_constraint "week::text ~ '^[0-9]{4}-[0-9]{2}$'::text", name: "ck_weekly_negative_reports_week"
  end

  create_table "zoonoses_demands", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "assigned_user_id"
    t.datetime "created_at", null: false
    t.date "inspected_on"
    t.text "inspection_note"
    t.uuid "ombudsman_forwarding_id", null: false
    t.string "outcome"
    t.date "scheduled_on"
    t.string "state", default: "open", null: false
    t.string "subtype", null: false
    t.datetime "updated_at", null: false
    t.integer "version", default: 1, null: false
    t.index ["ombudsman_forwarding_id"], name: "idx_zoonoses_demands_forwarding", unique: true
    t.index ["state", "created_at"], name: "idx_zoonoses_demands_state"
    t.check_constraint "outcome IS NULL OR (outcome::text = ANY (ARRAY['resolved'::text, 'guidance'::text, 'not_found'::text, 'referred'::text]))", name: "ck_zoonoses_demands_outcome_list"
    t.check_constraint "state::text = 'closed'::text OR outcome IS NULL", name: "ck_zoonoses_demands_outcome"
    t.check_constraint "state::text = ANY (ARRAY['open'::text, 'scheduled'::text, 'inspected'::text, 'closed'::text])", name: "ck_zoonoses_demands_state"
    t.check_constraint "subtype::text = ANY (ARRAY['scorpion'::text, 'bat'::text, 'rodent'::text, 'tick'::text, 'aggressive_animal'::text, 'neurological_animal'::text, 'sporotrichosis'::text, 'other'::text])", name: "ck_zoonoses_demands_subtype"
    t.check_constraint "version >= 1", name: "ck_zoonoses_demands_version"
  end

  create_table "zoonoses_parameter_versions", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.uuid "created_by_user_id", null: false
    t.jsonb "values", null: false
    t.integer "version", null: false
    t.index ["version"], name: "idx_zoonoses_parameter_versions_version", unique: true
    t.check_constraint "jsonb_typeof(\"values\") = 'object'::text", name: "ck_zoonoses_parameter_versions_values"
    t.check_constraint "version >= 1", name: "ck_zoonoses_parameter_versions_version"
  end

  add_foreign_key "animals", "households"
  add_foreign_key "animals", "patients", column: "tutor_patient_id"
  add_foreign_key "animals", "users", column: "created_by_user_id"
  add_foreign_key "apac_export_links", "apac_exports"
  add_foreign_key "apac_export_links", "performed_procedures"
  add_foreign_key "apac_export_links", "regulation_authorizations"
  add_foreign_key "apac_exports", "health_units"
  add_foreign_key "apac_exports", "users", column: "generated_by_user_id"
  add_foreign_key "appointment_notices", "appointments"
  add_foreign_key "appointment_notices", "citizens"
  add_foreign_key "appointment_reminders", "appointments"
  add_foreign_key "appointment_request_triages", "appointment_requests", column: "request_id"
  add_foreign_key "appointment_request_triages", "triages"
  add_foreign_key "appointment_requests", "appointment_requests", column: "moved_from_request_id"
  add_foreign_key "appointment_requests", "attendances", column: "origin_attendance_id"
  add_foreign_key "appointment_requests", "care_line_enrollments", column: "origin_care_line_enrollment_id"
  add_foreign_key "appointment_requests", "citizens"
  add_foreign_key "appointment_requests", "health_units", column: "origin_unit_id"
  add_foreign_key "appointment_requests", "health_units", column: "target_unit_id"
  add_foreign_key "appointment_requests", "regulation_requests", column: "origin_regulation_request_id"
  add_foreign_key "appointment_requests", "screenings", column: "origin_screening_id"
  add_foreign_key "appointment_requests", "triages", column: "origin_triage_id"
  add_foreign_key "appointment_requests", "triages", column: "root_triage_id"
  add_foreign_key "appointment_requests", "users", column: "closed_by_user_id"
  add_foreign_key "appointments", "appointment_requests", column: "request_id"
  add_foreign_key "appointments", "appointments", column: "moved_from_appointment_id"
  add_foreign_key "appointments", "citizens"
  add_foreign_key "appointments", "health_units"
  add_foreign_key "appointments", "professional_shifts", column: "shift_id"
  add_foreign_key "appointments", "professionals"
  add_foreign_key "appointments", "users", column: "scheduled_by_user_id"
  add_foreign_key "attendance_calls", "attendances"
  add_foreign_key "attendance_calls", "call_locations"
  add_foreign_key "attendance_calls", "users", column: "called_by_user_id"
  add_foreign_key "attendances", "appointments"
  add_foreign_key "attendances", "citizens"
  add_foreign_key "attendances", "health_units"
  add_foreign_key "attendances", "health_units", column: "referral_unit_id"
  add_foreign_key "attendances", "patients"
  add_foreign_key "attendances", "triages"
  add_foreign_key "attendances", "users", column: "called_by_user_id"
  add_foreign_key "attendances", "users", column: "checked_in_by_user_id"
  add_foreign_key "attendances", "users", column: "closed_by_user_id"
  add_foreign_key "authorization_number_ranges", "users", column: "created_by_user_id"
  add_foreign_key "billing_exports", "billing_periods"
  add_foreign_key "billing_exports", "users", column: "generated_by_user_id"
  add_foreign_key "billing_periods", "exam_providers"
  add_foreign_key "billing_periods", "health_units"
  add_foreign_key "billing_periods", "users", column: "closed_by_user_id"
  add_foreign_key "billing_periods", "users", column: "reopened_by_user_id"
  add_foreign_key "billing_settings", "users", column: "updated_by_user_id"
  add_foreign_key "bite_observations", "animals"
  add_foreign_key "bite_observations", "disease_notifications"
  add_foreign_key "bite_observations", "users", column: "closed_by_user_id"
  add_foreign_key "bnafar_batches", "bnafar_submissions"
  add_foreign_key "bnafar_movement_links", "bnafar_records"
  add_foreign_key "bnafar_movement_links", "stock_movements"
  add_foreign_key "bnafar_records", "bnafar_batches"
  add_foreign_key "bnafar_records", "bnafar_batches", column: "deletion_batch_id"
  add_foreign_key "bnafar_records", "bnafar_records", column: "replaces_record_id"
  add_foreign_key "bnafar_records", "bnafar_submissions"
  add_foreign_key "bnafar_records", "stock_external_exits"
  add_foreign_key "bnafar_records", "stock_locations"
  add_foreign_key "call_locations", "health_units"
  add_foreign_key "call_locations", "users", column: "updated_by_user_id"
  add_foreign_key "campaign_recipients", "campaigns"
  add_foreign_key "campaign_recipients", "citizens"
  add_foreign_key "campaigns", "users", column: "cancelled_by_user_id"
  add_foreign_key "campaigns", "users", column: "created_by_user_id"
  add_foreign_key "campaigns", "users", column: "dispatched_by_user_id"
  add_foreign_key "care_line_enrollments", "care_line_suggestions", column: "suggestion_id"
  add_foreign_key "care_line_enrollments", "care_lines"
  add_foreign_key "care_line_enrollments", "health_teams", column: "team_id"
  add_foreign_key "care_line_enrollments", "patients"
  add_foreign_key "care_line_enrollments", "users", column: "enrolled_by_user_id"
  add_foreign_key "care_line_enrollments", "users", column: "ended_by_user_id"
  add_foreign_key "care_line_suggestions", "care_line_enrollments", column: "enrollment_id"
  add_foreign_key "care_line_suggestions", "care_lines"
  add_foreign_key "care_line_suggestions", "citizens"
  add_foreign_key "care_line_suggestions", "health_teams", column: "team_id"
  add_foreign_key "care_line_suggestions", "patients"
  add_foreign_key "care_line_suggestions", "users", column: "decided_by_user_id"
  add_foreign_key "care_lines", "users", column: "updated_by_user_id"
  add_foreign_key "care_offers", "care_providers"
  add_foreign_key "care_offers", "users", column: "updated_by_user_id"
  add_foreign_key "care_outreach_contacts", "care_line_enrollments", column: "enrollment_id"
  add_foreign_key "care_outreach_contacts", "users", column: "recorded_by_user_id"
  add_foreign_key "care_providers", "health_units"
  add_foreign_key "care_providers", "users", column: "updated_by_user_id"
  add_foreign_key "ceo_profiles", "health_units"
  add_foreign_key "ceo_profiles", "users", column: "updated_by_user_id"
  add_foreign_key "citizen_contact_preferences", "citizens"
  add_foreign_key "citizen_declared_conditions", "citizens"
  add_foreign_key "citizen_erasure_requests", "citizens", column: "presented_citizen_id"
  add_foreign_key "citizen_erasure_requests", "users", column: "decided_by_user_id"
  add_foreign_key "citizen_erasure_requests", "users", column: "requested_by_user_id"
  add_foreign_key "citizen_verification_codes", "appointments"
  add_foreign_key "citizen_verification_codes", "citizens"
  add_foreign_key "citizen_verification_codes", "triages"
  add_foreign_key "citizen_verifications", "citizens"
  add_foreign_key "citizen_verifications", "users", column: "revoked_by_user_id"
  add_foreign_key "citizen_verifications", "users", column: "verified_by_user_id"
  add_foreign_key "citizens", "neighborhoods"
  add_foreign_key "citizens", "patients"
  add_foreign_key "city_block_neighbors", "city_blocks"
  add_foreign_key "city_block_neighbors", "city_blocks", column: "neighbor_block_id"
  add_foreign_key "city_blocks", "neighborhoods"
  add_foreign_key "city_blocks", "users", column: "created_by_user_id"
  add_foreign_key "city_medication_list", "users", column: "added_by_user_id"
  add_foreign_key "clinical_documents", "attendances"
  add_foreign_key "clinical_documents", "citizens"
  add_foreign_key "clinical_documents", "clinical_documents", column: "replaces_document_id"
  add_foreign_key "clinical_documents", "consultations"
  add_foreign_key "clinical_documents", "patients"
  add_foreign_key "clinical_documents", "psychosocial_actions"
  add_foreign_key "clinical_documents", "users", column: "author_user_id"
  add_foreign_key "clinical_documents", "users", column: "cancelled_by_user_id"
  add_foreign_key "clinical_record_administrative_reads", "consultations"
  add_foreign_key "clinical_record_administrative_reads", "patients"
  add_foreign_key "clinical_record_administrative_reads", "users"
  add_foreign_key "clinical_record_openings", "citizens"
  add_foreign_key "clinical_record_openings", "patients"
  add_foreign_key "clinical_record_openings", "users"
  add_foreign_key "cold_chain_equipments", "stock_locations"
  add_foreign_key "cold_chain_excursions", "cold_chain_readings"
  add_foreign_key "cold_chain_excursions", "stock_locations"
  add_foreign_key "cold_chain_excursions", "users", column: "decided_by_user_id"
  add_foreign_key "cold_chain_readings", "cold_chain_equipments"
  add_foreign_key "cold_chain_readings", "users", column: "recorded_by_user_id"
  add_foreign_key "collars", "animals"
  add_foreign_key "collars", "vector_products"
  add_foreign_key "collective_activities", "field_devices"
  add_foreign_key "collective_activities", "health_teams", column: "team_id"
  add_foreign_key "collective_activities", "health_units"
  add_foreign_key "collective_activities", "health_units", column: "place_health_unit_id"
  add_foreign_key "collective_activities", "professionals"
  add_foreign_key "collective_activities", "users", column: "mistaken_by_user_id"
  add_foreign_key "collective_activities", "users", column: "recorded_by_user_id"
  add_foreign_key "collective_activity_participants", "collective_activities"
  add_foreign_key "collective_activity_participants", "patients"
  add_foreign_key "collective_activity_professionals", "collective_activities"
  add_foreign_key "collective_activity_professionals", "professionals"
  add_foreign_key "consents", "conversations"
  add_foreign_key "consultation_addenda", "clinical_record_openings", column: "opening_id"
  add_foreign_key "consultation_addenda", "consultations"
  add_foreign_key "consultation_addenda", "users", column: "author_user_id"
  add_foreign_key "consultation_conducts", "consultation_addenda", column: "addendum_id"
  add_foreign_key "consultation_conducts", "consultations"
  add_foreign_key "consultation_draft_actions", "attendances"
  add_foreign_key "consultation_draft_actions", "consultations"
  add_foreign_key "consultation_draft_actions", "users", column: "by_user_id"
  add_foreign_key "consultation_draft_actions", "users", column: "new_author_user_id"
  add_foreign_key "consultation_draft_actions", "users", column: "previous_author_user_id"
  add_foreign_key "consultation_exam_requests", "consultation_addenda", column: "addendum_id"
  add_foreign_key "consultation_exam_requests", "consultations"
  add_foreign_key "consultation_problems", "consultation_addenda", column: "addendum_id"
  add_foreign_key "consultation_problems", "consultations"
  add_foreign_key "consultation_problems", "patient_problems"
  add_foreign_key "consultations", "attendances"
  add_foreign_key "consultations", "patients"
  add_foreign_key "consultations", "professional_links"
  add_foreign_key "consultations", "users", column: "author_user_id"
  add_foreign_key "conversations", "citizens"
  add_foreign_key "dental_auxiliary_procedures", "users", column: "created_by_user_id"
  add_foreign_key "dental_chart_events", "consultation_addenda", column: "addendum_id"
  add_foreign_key "dental_chart_events", "consultations"
  add_foreign_key "dental_chart_events", "dental_procedures"
  add_foreign_key "dental_chart_events", "patients"
  add_foreign_key "dental_chart_events", "users", column: "author_user_id"
  add_foreign_key "dental_procedures", "consultations"
  add_foreign_key "dental_procedures", "dental_prosthesis_orders"
  add_foreign_key "dental_procedures", "dental_treatment_plan_items"
  add_foreign_key "dental_procedures", "patients"
  add_foreign_key "dental_prosthesis_orders", "care_providers"
  add_foreign_key "dental_prosthesis_orders", "consultations"
  add_foreign_key "dental_prosthesis_orders", "consultations", column: "installed_in_consultation_id"
  add_foreign_key "dental_prosthesis_orders", "health_units"
  add_foreign_key "dental_prosthesis_orders", "patients"
  add_foreign_key "dental_prosthesis_orders", "users", column: "created_by_user_id"
  add_foreign_key "dental_prosthesis_stages", "dental_prosthesis_orders"
  add_foreign_key "dental_prosthesis_stages", "users", column: "by_user_id"
  add_foreign_key "dental_treatment_plan_items", "consultation_addenda", column: "cancelled_in_addendum_id"
  add_foreign_key "dental_treatment_plan_items", "consultations", column: "added_in_consultation_id"
  add_foreign_key "dental_treatment_plan_items", "consultations", column: "cancelled_in_consultation_id"
  add_foreign_key "dental_treatment_plan_items", "consultations", column: "done_in_consultation_id"
  add_foreign_key "dental_treatment_plan_items", "dental_treatment_plans"
  add_foreign_key "dental_treatment_plans", "consultations", column: "closed_in_consultation_id"
  add_foreign_key "dental_treatment_plans", "consultations", column: "opened_in_consultation_id"
  add_foreign_key "dental_treatment_plans", "health_units"
  add_foreign_key "dental_treatment_plans", "patients"
  add_foreign_key "dental_treatment_plans", "users", column: "closed_by_user_id"
  add_foreign_key "departments", "users", column: "updated_by_user_id"
  add_foreign_key "device_loans", "device_loans", column: "replaced_by_loan_id"
  add_foreign_key "device_loans", "device_models"
  add_foreign_key "device_loans", "health_units"
  add_foreign_key "device_loans", "health_units", column: "closed_health_unit_id"
  add_foreign_key "device_loans", "patients"
  add_foreign_key "device_loans", "users", column: "created_by_user_id"
  add_foreign_key "disease_notification_events", "disease_notifications", column: "notification_id"
  add_foreign_key "disease_notification_events", "users", column: "by_user_id"
  add_foreign_key "disease_notifications", "consultation_addenda", column: "addendum_id"
  add_foreign_key "disease_notifications", "consultations"
  add_foreign_key "disease_notifications", "health_units"
  add_foreign_key "disease_notifications", "immunizations"
  add_foreign_key "disease_notifications", "neighborhoods"
  add_foreign_key "disease_notifications", "patients"
  add_foreign_key "disease_notifications", "users", column: "notifier_user_id"
  add_foreign_key "dispensation_items", "dispensations"
  add_foreign_key "dispensation_items", "external_prescription_items"
  add_foreign_key "dispensation_items", "prescription_items"
  add_foreign_key "dispensation_items", "stock_lots"
  add_foreign_key "dispensation_items", "users", column: "override_by_user_id"
  add_foreign_key "dispensations", "clinical_documents"
  add_foreign_key "dispensations", "external_prescriptions"
  add_foreign_key "dispensations", "patients"
  add_foreign_key "dispensations", "stock_locations"
  add_foreign_key "dispensations", "supply_enrollments"
  add_foreign_key "dispensations", "users", column: "dispensed_by_user_id"
  add_foreign_key "document_verification_lookups", "clinical_documents"
  add_foreign_key "document_verification_lookups", "lab_reports"
  add_foreign_key "endodontic_sessions", "consultations"
  add_foreign_key "endodontic_sessions", "endodontic_treatments"
  add_foreign_key "endodontic_treatments", "consultations", column: "completed_in_consultation_id"
  add_foreign_key "endodontic_treatments", "consultations", column: "opened_in_consultation_id"
  add_foreign_key "endodontic_treatments", "health_units"
  add_foreign_key "endodontic_treatments", "patients"
  add_foreign_key "euthanasias", "animals"
  add_foreign_key "euthanasias", "bite_observations"
  add_foreign_key "euthanasias", "professionals"
  add_foreign_key "euthanasias", "shelter_stays"
  add_foreign_key "exam_files", "exam_providers"
  add_foreign_key "exam_files", "users", column: "uploaded_by_user_id"
  add_foreign_key "exam_order_events", "exam_orders"
  add_foreign_key "exam_order_events", "exam_providers", column: "actor_provider_id"
  add_foreign_key "exam_order_events", "users", column: "actor_user_id"
  add_foreign_key "exam_orders", "consultation_exam_requests"
  add_foreign_key "exam_orders", "exam_files", column: "guide_file_id"
  add_foreign_key "exam_orders", "exam_providers"
  add_foreign_key "exam_orders", "health_units", column: "unit_id"
  add_foreign_key "exam_orders", "patients"
  add_foreign_key "exam_orders", "users", column: "created_by_user_id"
  add_foreign_key "exam_orders", "users", column: "requester_user_id"
  add_foreign_key "exam_provider_items", "exam_catalog_items"
  add_foreign_key "exam_provider_items", "exam_providers"
  add_foreign_key "exam_provider_users", "exam_providers"
  add_foreign_key "exam_provider_users", "users"
  add_foreign_key "exam_results", "consultations"
  add_foreign_key "exam_results", "exam_files", column: "pdf_file_id"
  add_foreign_key "exam_results", "exam_orders"
  add_foreign_key "exam_results", "exam_providers"
  add_foreign_key "exam_results", "exam_providers", column: "registered_by_provider_id"
  add_foreign_key "exam_results", "exam_results", column: "replaces_result_id"
  add_foreign_key "exam_results", "patients"
  add_foreign_key "exam_results", "users", column: "registered_by_user_id"
  add_foreign_key "external_prescription_items", "external_prescriptions"
  add_foreign_key "external_prescriptions", "patients"
  add_foreign_key "external_prescriptions", "stock_locations"
  add_foreign_key "external_prescriptions", "users", column: "recorded_by_user_id"
  add_foreign_key "families", "households"
  add_foreign_key "families", "patients", column: "responsible_patient_id"
  add_foreign_key "field_devices", "professionals"
  add_foreign_key "field_devices", "users"
  add_foreign_key "field_devices", "users", column: "revoked_by_user_id"
  add_foreign_key "field_sync_receipts", "field_devices"
  add_foreign_key "field_sync_receipts", "users"
  add_foreign_key "field_sync_tombstones", "micro_areas"
  add_foreign_key "fpo_imports", "users", column: "applied_by_user_id"
  add_foreign_key "fpo_imports", "users", column: "uploaded_by_user_id"
  add_foreign_key "fpo_lines", "care_providers"
  add_foreign_key "fpo_lines", "users", column: "created_by_user_id"
  add_foreign_key "fpo_lines", "users", column: "updated_by_user_id"
  add_foreign_key "fpo_reservations", "fpo_lines"
  add_foreign_key "fpo_reservations", "fpo_reservations", column: "moved_to_reservation_id"
  add_foreign_key "fpo_reservations", "regulation_authorizations"
  add_foreign_key "health_team_members", "health_teams"
  add_foreign_key "health_team_members", "professionals"
  add_foreign_key "health_teams", "health_teams", column: "associated_team_id"
  add_foreign_key "health_teams", "health_units"
  add_foreign_key "health_unit_drains", "health_units"
  add_foreign_key "health_unit_drains", "health_units", column: "target_unit_id"
  add_foreign_key "health_unit_drains", "users", column: "drained_by_user_id"
  add_foreign_key "health_units", "neighborhoods"
  add_foreign_key "health_units", "professionals", column: "ostomy_responsible_professional_id"
  add_foreign_key "home_visit_days", "health_teams", column: "team_id"
  add_foreign_key "home_visit_days", "professionals"
  add_foreign_key "home_visit_days", "users"
  add_foreign_key "home_visit_days", "users", column: "closed_by_user_id"
  add_foreign_key "home_visits", "families"
  add_foreign_key "home_visits", "field_devices"
  add_foreign_key "home_visits", "home_visit_days"
  add_foreign_key "home_visits", "households"
  add_foreign_key "home_visits", "micro_areas"
  add_foreign_key "home_visits", "patients"
  add_foreign_key "home_visits", "users", column: "recorded_by_user_id"
  add_foreign_key "home_visits", "users", column: "withdrawn_by_user_id"
  add_foreign_key "household_vector_profiles", "city_blocks"
  add_foreign_key "household_vector_profiles", "households"
  add_foreign_key "household_vector_profiles", "users", column: "updated_by_user_id"
  add_foreign_key "household_vector_profiles", "vector_inspections", column: "last_inspection_id"
  add_foreign_key "household_versions", "health_teams", column: "team_id"
  add_foreign_key "household_versions", "households"
  add_foreign_key "household_versions", "micro_areas"
  add_foreign_key "household_versions", "neighborhoods"
  add_foreign_key "household_versions", "professionals", column: "saved_by_professional_id"
  add_foreign_key "household_versions", "users", column: "saved_by_user_id"
  add_foreign_key "households", "micro_areas"
  add_foreign_key "households", "users", column: "registered_by_user_id"
  add_foreign_key "identities", "users"
  add_foreign_key "immunizations", "campaigns"
  add_foreign_key "immunizations", "health_units"
  add_foreign_key "immunizations", "immunizations", column: "replaces_id"
  add_foreign_key "immunizations", "patients"
  add_foreign_key "immunizations", "stock_lots"
  add_foreign_key "immunizations", "users", column: "cancelled_by_user_id"
  add_foreign_key "immunizations", "users", column: "vaccinator_user_id"
  add_foreign_key "immunizations", "vaccine_rooms"
  add_foreign_key "immunizations", "vial_openings"
  add_foreign_key "individual_registration_versions", "families"
  add_foreign_key "individual_registration_versions", "health_teams", column: "team_id"
  add_foreign_key "individual_registration_versions", "households"
  add_foreign_key "individual_registration_versions", "individual_registrations", column: "registration_id"
  add_foreign_key "individual_registration_versions", "micro_areas"
  add_foreign_key "individual_registration_versions", "patients"
  add_foreign_key "individual_registration_versions", "professionals", column: "saved_by_professional_id"
  add_foreign_key "individual_registration_versions", "users", column: "saved_by_user_id"
  add_foreign_key "individual_registrations", "families"
  add_foreign_key "individual_registrations", "health_teams", column: "team_id"
  add_foreign_key "individual_registrations", "households"
  add_foreign_key "individual_registrations", "micro_areas"
  add_foreign_key "individual_registrations", "patients"
  add_foreign_key "individual_registrations", "users", column: "registered_by_user_id"
  add_foreign_key "integration_credentials", "users", column: "set_by_user_id"
  add_foreign_key "invitations", "exam_providers"
  add_foreign_key "invitations", "users", column: "invited_by_id"
  add_foreign_key "lab_critical_notices", "lab_results"
  add_foreign_key "lab_critical_notices", "users", column: "recorded_by_user_id"
  add_foreign_key "lab_eqa_annual_reports", "exam_files", column: "file_id"
  add_foreign_key "lab_eqa_annual_reports", "exam_providers"
  add_foreign_key "lab_eqa_annual_reports", "users", column: "recorded_by_user_id"
  add_foreign_key "lab_eqa_rounds", "exam_providers"
  add_foreign_key "lab_eqa_rounds", "users", column: "recorded_by_user_id"
  add_foreign_key "lab_exam_versions", "lab_exams"
  add_foreign_key "lab_exam_versions", "users", column: "created_by_user_id"
  add_foreign_key "lab_exam_versions", "lab_instruments"
  add_foreign_key "lab_exams", "exam_providers"
  add_foreign_key "lab_exams", "lab_exam_versions", column: "current_version_id"
  add_foreign_key "lab_hl7_receipts", "lab_middleware_tokens"
  add_foreign_key "lab_instruments", "exam_providers"
  add_foreign_key "lab_middleware_tokens", "exam_providers"
  add_foreign_key "lab_middleware_tokens", "users", column: "created_by_user_id"
  add_foreign_key "lab_qc_blocks", "lab_instruments"
  add_foreign_key "lab_qc_blocks", "lab_qc_runs", column: "closed_by_run_id"
  add_foreign_key "lab_qc_blocks", "lab_qc_runs", column: "opened_by_run_id"
  add_foreign_key "lab_qc_blocks", "users", column: "closed_by_user_id"
  add_foreign_key "lab_qc_blocks", "users", column: "corrective_action_by_user_id"
  add_foreign_key "lab_qc_exceptions", "lab_qc_blocks"
  add_foreign_key "lab_qc_exceptions", "lab_requisition_items"
  add_foreign_key "lab_qc_exceptions", "users", column: "granted_by_user_id"
  add_foreign_key "lab_qc_lot_barcodes", "lab_qc_lots"
  add_foreign_key "lab_qc_lots", "lab_qc_materials"
  add_foreign_key "lab_qc_lots", "users", column: "created_by_user_id"
  add_foreign_key "lab_qc_materials", "exam_providers"
  add_foreign_key "lab_qc_review_items", "lab_qc_blocks"
  add_foreign_key "lab_qc_review_items", "lab_requisition_items"
  add_foreign_key "lab_qc_review_items", "users", column: "decided_by_user_id"
  add_foreign_key "lab_qc_rules", "lab_instruments"
  add_foreign_key "lab_qc_rules", "users", column: "changed_by_user_id"
  add_foreign_key "lab_qc_runs", "lab_instruments"
  add_foreign_key "lab_qc_runs", "users", column: "opened_by_user_id"
  add_foreign_key "lab_qc_targets", "lab_instruments"
  add_foreign_key "lab_qc_targets", "lab_qc_lots"
  add_foreign_key "lab_qc_targets", "users", column: "accepted_by_user_id"
  add_foreign_key "lab_qc_values", "lab_hl7_receipts"
  add_foreign_key "lab_qc_values", "lab_qc_lots"
  add_foreign_key "lab_qc_values", "lab_qc_runs"
  add_foreign_key "lab_qc_values", "lab_qc_targets"
  add_foreign_key "lab_qc_values", "lab_supply_lots", column: "reagent_lot_id"
  add_foreign_key "lab_qc_values", "users", column: "entered_by_user_id"
  add_foreign_key "lab_rejection_reasons", "exam_providers"
  add_foreign_key "lab_releasers", "exam_providers"
  add_foreign_key "lab_releasers", "users"
  add_foreign_key "lab_releasers", "users", column: "created_by_user_id"
  add_foreign_key "lab_releasers", "users", column: "ended_by_user_id"
  add_foreign_key "lab_report_items", "lab_reports"
  add_foreign_key "lab_report_items", "lab_requisition_items"
  add_foreign_key "lab_reports", "exam_files", column: "pdf_file_id"
  add_foreign_key "lab_reports", "exam_providers"
  add_foreign_key "lab_reports", "lab_reports", column: "replaces_report_id"
  add_foreign_key "lab_reports", "lab_requisitions"
  add_foreign_key "lab_reports", "users", column: "released_by_user_id"
  add_foreign_key "lab_requisition_items", "exam_orders"
  add_foreign_key "lab_requisition_items", "lab_exam_versions"
  add_foreign_key "lab_requisition_items", "lab_requisitions"
  add_foreign_key "lab_requisition_items", "lab_samples"
  add_foreign_key "lab_requisitions", "exam_providers"
  add_foreign_key "lab_requisitions", "health_units", column: "origin_unit_id"
  add_foreign_key "lab_requisitions", "patients"
  add_foreign_key "lab_requisitions", "users", column: "delivered_by_user_id"
  add_foreign_key "lab_requisitions", "users", column: "opened_by_user_id"
  add_foreign_key "lab_results", "lab_hl7_receipts"
  add_foreign_key "lab_results", "lab_requisition_items"
  add_foreign_key "lab_results", "lab_results", column: "chosen_from_id"
  add_foreign_key "lab_results", "users", column: "entered_by_user_id"
  add_foreign_key "lab_results", "lab_supply_lots", column: "reagent_lot_id"
  add_foreign_key "lab_samples", "lab_rejection_reasons"
  add_foreign_key "lab_samples", "lab_requisitions"
  add_foreign_key "lab_samples", "lab_samples", column: "recollection_of_id"
  add_foreign_key "lab_samples", "lab_shipments"
  add_foreign_key "lab_samples", "users", column: "collected_by_user_id"
  add_foreign_key "lab_samples", "users", column: "received_by_user_id"
  add_foreign_key "lab_shipments", "exam_providers"
  add_foreign_key "lab_shipments", "health_units", column: "origin_unit_id"
  add_foreign_key "lab_shipments", "users", column: "created_by_user_id"
  add_foreign_key "lab_shipments", "users", column: "received_by_user_id"
  add_foreign_key "lab_shipments", "users", column: "sent_by_user_id"
  add_foreign_key "lab_supplies", "exam_providers"
  add_foreign_key "lab_supply_in_use", "lab_exams"
  add_foreign_key "lab_supply_in_use", "lab_instruments"
  add_foreign_key "lab_supply_in_use", "lab_supply_lots"
  add_foreign_key "lab_supply_in_use", "users", column: "ended_by_user_id"
  add_foreign_key "lab_supply_in_use", "users", column: "started_by_user_id"
  add_foreign_key "lab_supply_lots", "lab_supplies"
  add_foreign_key "lab_supply_lots", "users", column: "created_by_user_id"
  add_foreign_key "lab_supply_movements", "lab_supply_lots"
  add_foreign_key "lab_supply_movements", "users", column: "recorded_by_user_id"
  add_foreign_key "ledi_outbox", "ledi_outbox", column: "replaces_outbox_id"
  add_foreign_key "leish_dog_outcomes", "animals"
  add_foreign_key "leish_dog_outcomes", "euthanasias"
  add_foreign_key "leish_dog_outcomes", "leish_tests"
  add_foreign_key "leish_surveys", "neighborhoods"
  add_foreign_key "leish_tests", "animals"
  add_foreign_key "leish_tests", "leish_surveys"
  add_foreign_key "leish_tests", "users", column: "result_by_user_id"
  add_foreign_key "liraa_draw_items", "city_blocks"
  add_foreign_key "liraa_draw_items", "households"
  add_foreign_key "liraa_draw_items", "liraa_draw_items", column: "substitute_of_id"
  add_foreign_key "liraa_draw_items", "liraa_strata"
  add_foreign_key "liraa_strata", "liraa_surveys"
  add_foreign_key "liraa_stratum_blocks", "city_blocks"
  add_foreign_key "liraa_stratum_blocks", "liraa_strata"
  add_foreign_key "liraa_stratum_blocks", "liraa_surveys"
  add_foreign_key "local_notifiable_diseases", "users", column: "updated_by_user_id"
  add_foreign_key "memberships", "users"
  add_foreign_key "memberships", "users", column: "granted_by_id"
  add_foreign_key "micro_area_field_assignments", "micro_areas"
  add_foreign_key "micro_area_field_assignments", "professionals"
  add_foreign_key "micro_area_field_assignments", "users", column: "assigned_by_user_id"
  add_foreign_key "micro_area_field_assignments", "users", column: "ended_by_user_id"
  add_foreign_key "micro_areas", "health_teams", column: "team_id"
  add_foreign_key "micro_areas", "professionals", column: "acs_professional_id"
  add_foreign_key "neighborhood_coverages", "health_units"
  add_foreign_key "neighborhood_coverages", "neighborhoods"
  add_foreign_key "neuterings", "animals"
  add_foreign_key "neuterings", "professionals"
  add_foreign_key "neuterings", "shelter_stays"
  add_foreign_key "nurse_requestable_items", "users", column: "created_by_user_id"
  add_foreign_key "nursing_protocol_version_items", "nursing_protocol_versions"
  add_foreign_key "nursing_protocol_versions", "nursing_protocols"
  add_foreign_key "nursing_protocol_versions", "users", column: "created_by_user_id"
  add_foreign_key "nursing_protocols", "users", column: "created_by_user_id"
  add_foreign_key "oci_queue_exports", "users", column: "generated_by_user_id"
  add_foreign_key "ombudsman_annual_reports", "users", column: "published_by_user_id"
  add_foreign_key "ombudsman_attachments", "exam_files", on_delete: :cascade
  add_foreign_key "ombudsman_attachments", "ombudsman_events", column: "event_id"
  add_foreign_key "ombudsman_attachments", "ombudsman_manifestations"
  add_foreign_key "ombudsman_attachments", "users", column: "uploaded_by_user_id"
  add_foreign_key "ombudsman_events", "ombudsman_manifestations"
  add_foreign_key "ombudsman_events", "users", column: "actor_user_id"
  add_foreign_key "ombudsman_forwardings", "departments"
  add_foreign_key "ombudsman_forwardings", "health_units"
  add_foreign_key "ombudsman_forwardings", "ombudsman_manifestations"
  add_foreign_key "ombudsman_forwardings", "users", column: "created_by_user_id"
  add_foreign_key "ombudsman_forwardings", "users", column: "replied_by_user_id"
  add_foreign_key "ombudsman_identity_accesses", "exam_files"
  add_foreign_key "ombudsman_identity_accesses", "ombudsman_manifestations"
  add_foreign_key "ombudsman_identity_accesses", "users"
  add_foreign_key "ombudsman_manifestations", "citizens"
  add_foreign_key "ombudsman_manifestations", "health_units", column: "referred_health_unit_id"
  add_foreign_key "ombudsman_manifestations", "ombudsman_manifestations", column: "duplicate_of_id"
  add_foreign_key "ombudsman_manifestations", "ombudsman_subjects", column: "subject_id"
  add_foreign_key "ombudsman_manifestations", "professionals", column: "referred_professional_id"
  add_foreign_key "ombudsman_manifestations", "users", column: "created_by_user_id"
  add_foreign_key "ombudsman_notices", "citizens"
  add_foreign_key "ombudsman_notices", "ombudsman_manifestations"
  add_foreign_key "ombudsman_reopen_requests", "ombudsman_manifestations"
  add_foreign_key "ombudsman_reopen_requests", "users", column: "decided_by_user_id"
  add_foreign_key "ombudsman_responders", "departments"
  add_foreign_key "ombudsman_responders", "health_units"
  add_foreign_key "ombudsman_responders", "users", column: "created_by_user_id"
  add_foreign_key "ombudsman_responders", "users"
  add_foreign_key "ombudsman_satisfaction_responses", "ombudsman_manifestations"
  add_foreign_key "ombudsman_settings", "users", column: "updated_by_user_id"
  add_foreign_key "ombudsman_subjects", "ombudsman_subjects", column: "parent_id"
  add_foreign_key "opening_import_rows", "opening_imports"
  add_foreign_key "opening_import_rows", "stock_entries"
  add_foreign_key "opening_import_rows", "stock_locations"
  add_foreign_key "opening_import_rows", "vector_products"
  add_foreign_key "opening_imports", "users", column: "applied_by_user_id"
  add_foreign_key "opening_imports", "users", column: "uploaded_by_user_id"
  add_foreign_key "ovitrap_readings", "ovitraps"
  add_foreign_key "ovitrap_readings", "users", column: "counted_by_user_id"
  add_foreign_key "ovitraps", "city_blocks"
  add_foreign_key "ovitraps", "field_devices"
  add_foreign_key "ovitraps", "households"
  add_foreign_key "ovitraps", "users", column: "installed_by_user_id"
  add_foreign_key "patient_medication_events", "clinical_documents", deferrable: :deferred
  add_foreign_key "patient_medication_events", "consultation_addenda", column: "addendum_id", deferrable: :deferred
  add_foreign_key "patient_medication_events", "consultations", deferrable: :deferred
  add_foreign_key "patient_medication_events", "patient_medications", deferrable: :deferred
  add_foreign_key "patient_medication_events", "users"
  add_foreign_key "patient_medications", "patients"
  add_foreign_key "patient_problem_events", "consultation_addenda", column: "addendum_id", deferrable: :deferred
  add_foreign_key "patient_problem_events", "consultations", deferrable: :deferred
  add_foreign_key "patient_problem_events", "patient_problems", deferrable: :deferred
  add_foreign_key "patient_problem_events", "users"
  add_foreign_key "patient_problems", "patients"
  add_foreign_key "patient_profile_divergences", "citizens"
  add_foreign_key "patient_profile_divergences", "patients"
  add_foreign_key "patients", "patients", column: "merged_into_id"
  add_foreign_key "performed_procedures", "attendances"
  add_foreign_key "performed_procedures", "billing_exports"
  add_foreign_key "performed_procedures", "billing_periods"
  add_foreign_key "performed_procedures", "consultations"
  add_foreign_key "performed_procedures", "dispensation_items"
  add_foreign_key "performed_procedures", "exam_providers"
  add_foreign_key "performed_procedures", "health_units"
  add_foreign_key "performed_procedures", "lab_report_items"
  add_foreign_key "performed_procedures", "patients"
  add_foreign_key "performed_procedures", "psychosocial_actions"
  add_foreign_key "performed_procedures", "users", column: "cancelled_by_user_id"
  add_foreign_key "performed_procedures", "users", column: "professional_user_id"
  add_foreign_key "performed_procedures", "users", column: "recorded_by_user_id"
  add_foreign_key "performed_procedures", "regulation_authorizations"
  add_foreign_key "performed_procedures", "tfd_allowances"
  add_foreign_key "performed_procedures", "tfd_legs"
  add_foreign_key "performed_procedures", "urgency_encounters"
  add_foreign_key "periodontal_charts", "consultations"
  add_foreign_key "periodontal_charts", "patients"
  add_foreign_key "periodontal_screenings", "consultations"
  add_foreign_key "periodontal_screenings", "patients"
  add_foreign_key "periodontal_sites", "periodontal_charts"
  add_foreign_key "pharmacy_settings", "users", column: "updated_by_user_id"
  add_foreign_key "prescription_items", "clinical_documents"
  add_foreign_key "prescription_items", "nursing_protocol_version_items"
  add_foreign_key "prescription_items", "patient_problems", column: "reason_problem_id"
  add_foreign_key "professional_links", "health_units"
  add_foreign_key "professional_links", "professionals"
  add_foreign_key "professional_links", "users", column: "ended_by_user_id"
  add_foreign_key "professional_links", "users", column: "started_by_user_id"
  add_foreign_key "professional_shifts", "professional_links"
  add_foreign_key "professional_shifts", "professionals"
  add_foreign_key "professional_shifts", "schedule_templates"
  add_foreign_key "professional_shifts", "users", column: "cancelled_by_user_id"
  add_foreign_key "professional_shifts", "users", column: "created_by_user_id"
  add_foreign_key "professionals", "users"
  add_foreign_key "protocol_activations", "protocol_definitions"
  add_foreign_key "protocol_contributions", "protocol_definitions"
  add_foreign_key "protocol_signatures", "protocol_definitions"
  add_foreign_key "protocol_signatures", "users", column: "signer_user_id"
  add_foreign_key "psychosocial_action_participants", "patients"
  add_foreign_key "psychosocial_action_participants", "psychosocial_actions"
  add_foreign_key "psychosocial_action_participants", "psychosocial_enrollments"
  add_foreign_key "psychosocial_actions", "health_units"
  add_foreign_key "psychosocial_actions", "psychosocial_groups"
  add_foreign_key "psychosocial_actions", "psychosocial_night_stays"
  add_foreign_key "psychosocial_actions", "users", column: "cancelled_by_user_id"
  add_foreign_key "psychosocial_actions", "users", column: "professional_user_id"
  add_foreign_key "psychosocial_beds", "health_units"
  add_foreign_key "psychosocial_beds", "users", column: "updated_by_user_id"
  add_foreign_key "psychosocial_care_plan_alerts", "psychosocial_care_plans"
  add_foreign_key "psychosocial_care_plans", "psychosocial_enrollments"
  add_foreign_key "psychosocial_care_plans", "users", column: "created_by_user_id"
  add_foreign_key "psychosocial_enrollments", "health_units"
  add_foreign_key "psychosocial_enrollments", "patients"
  add_foreign_key "psychosocial_enrollments", "psychosocial_receptions"
  add_foreign_key "psychosocial_enrollments", "users", column: "closed_by_user_id"
  add_foreign_key "psychosocial_enrollments", "users", column: "reference_user_id"
  add_foreign_key "psychosocial_groups", "health_units"
  add_foreign_key "psychosocial_groups", "users", column: "responsible_user_id"
  add_foreign_key "psychosocial_groups", "users", column: "updated_by_user_id"
  add_foreign_key "psychosocial_matrix_cases", "patients"
  add_foreign_key "psychosocial_matrix_cases", "psychosocial_matrix_supports"
  add_foreign_key "psychosocial_matrix_cases", "users", column: "created_by_user_id"
  add_foreign_key "psychosocial_matrix_supports", "health_teams"
  add_foreign_key "psychosocial_matrix_supports", "health_units"
  add_foreign_key "psychosocial_matrix_supports", "psychosocial_actions"
  add_foreign_key "psychosocial_matrix_supports", "users", column: "recorded_by_user_id"
  add_foreign_key "psychosocial_month_closures", "health_units"
  add_foreign_key "psychosocial_month_closures", "users", column: "closed_by_user_id"
  add_foreign_key "psychosocial_month_closures", "users", column: "reopened_by_user_id"
  add_foreign_key "psychosocial_monthly_records", "health_units"
  add_foreign_key "psychosocial_monthly_records", "psychosocial_enrollments"
  add_foreign_key "psychosocial_monthly_records", "psychosocial_raas_exports"
  add_foreign_key "psychosocial_night_stays", "health_units"
  add_foreign_key "psychosocial_night_stays", "patients"
  add_foreign_key "psychosocial_night_stays", "psychosocial_beds"
  add_foreign_key "psychosocial_night_stays", "psychosocial_enrollments"
  add_foreign_key "psychosocial_night_stays", "users", column: "closed_by_user_id"
  add_foreign_key "psychosocial_night_stays", "users", column: "reassessed_by_user_id"
  add_foreign_key "psychosocial_night_stays", "users", column: "started_by_user_id"
  add_foreign_key "psychosocial_raas_exports", "billing_periods"
  add_foreign_key "psychosocial_raas_exports", "health_units"
  add_foreign_key "psychosocial_raas_exports", "users", column: "created_by_user_id"
  add_foreign_key "psychosocial_receptions", "health_units"
  add_foreign_key "psychosocial_receptions", "patients"
  add_foreign_key "psychosocial_receptions", "psychosocial_referrals"
  add_foreign_key "psychosocial_receptions", "users", column: "recorded_by_user_id"
  add_foreign_key "psychosocial_referrals", "health_units"
  add_foreign_key "psychosocial_referrals", "health_units", column: "from_health_unit_id"
  add_foreign_key "psychosocial_referrals", "patients"
  add_foreign_key "psychosocial_referrals", "users", column: "referred_by_user_id"
  add_foreign_key "psychosocial_settings", "users", column: "updated_by_user_id"
  add_foreign_key "rabies_vaccinations", "animals"
  add_foreign_key "rabies_vaccinations", "health_units"
  add_foreign_key "rabies_vaccinations", "households"
  add_foreign_key "rabies_vaccinations", "rabies_campaigns", column: "campaign_id"
  add_foreign_key "rabies_vaccinations", "stock_lots"
  add_foreign_key "rabies_vaccinations", "users", column: "recorded_by_user_id"
  add_foreign_key "rabies_vaccinations", "vector_products"
  add_foreign_key "regulation_apac_settings", "users", column: "updated_by_user_id"
  add_foreign_key "regulation_authorizations", "care_offers"
  add_foreign_key "regulation_authorizations", "fpo_lines"
  add_foreign_key "regulation_authorizations", "professionals", column: "authorizer_professional_id"
  add_foreign_key "regulation_authorizations", "regulation_requests"
  add_foreign_key "regulation_authorizations", "users", column: "authorized_by_user_id"
  add_foreign_key "regulation_request_events", "regulation_requests"
  add_foreign_key "regulation_request_events", "users", column: "by_user_id"
  add_foreign_key "regulation_laudos", "regulation_requests"
  add_foreign_key "regulation_request_events", "care_providers"
  add_foreign_key "regulation_requested_procedures", "performed_procedures"
  add_foreign_key "regulation_requested_procedures", "regulation_requests"
  add_foreign_key "regulation_requested_procedures", "users", column: "performed_by_user_id"
  add_foreign_key "regulation_requests", "appointment_requests"
  add_foreign_key "regulation_requests", "consultation_addenda", column: "addendum_id"
  add_foreign_key "regulation_requests", "consultations"
  add_foreign_key "regulation_requests", "health_units", column: "requester_unit_id"
  add_foreign_key "regulation_requests", "patients"
  add_foreign_key "regulation_requests", "users", column: "requester_user_id"
  add_foreign_key "regulation_requests", "care_providers"
  add_foreign_key "shelter_stays", "animals"
  add_foreign_key "shelter_stays", "bite_observations"
  add_foreign_key "shelter_stays", "health_units"
  add_foreign_key "shelter_stays", "patients", column: "adopter_patient_id"
  add_foreign_key "tfd_cases", "regulation_requests"
  add_foreign_key "transport_trip_passengers", "regulation_requests"
  add_foreign_key "regulation_risk_deadlines", "users", column: "updated_by_user_id"
  add_foreign_key "regulation_rnds_deliveries", "regulation_rnds_syncs"
  add_foreign_key "regulation_rnds_settings", "users", column: "updated_by_user_id"
  add_foreign_key "regulation_rnds_syncs", "regulation_requests"
  add_foreign_key "report_snapshots", "protocol_definitions"
  add_foreign_key "report_snapshots", "triages"
  add_foreign_key "rnds_outbox", "immunizations"
  add_foreign_key "screening_revisions", "protocol_definitions", column: "rule_protocol_definition_id"
  add_foreign_key "screening_revisions", "screenings"
  add_foreign_key "screening_revisions", "users", column: "by_user_id"
  add_foreign_key "screenings", "appointment_requests"
  add_foreign_key "screenings", "attendances"
  add_foreign_key "screenings", "professional_links"
  add_foreign_key "screenings", "screening_revisions", column: "current_revision_id"
  add_foreign_key "screenings", "users", column: "started_by_user_id"
  add_foreign_key "sessions", "users"
  add_foreign_key "signature_oauth_states", "users"
  add_foreign_key "signature_requests", "users", column: "author_user_id"
  add_foreign_key "signature_sessions", "signer_certificates"
  add_foreign_key "signature_sessions", "users"
  add_foreign_key "signatures", "signature_requests"
  add_foreign_key "signatures", "signer_certificates"
  add_foreign_key "signer_certificates", "users"
  add_foreign_key "sncr_number_batches", "users"
  add_foreign_key "sncr_numbers", "clinical_documents", column: "document_id"
  add_foreign_key "sncr_numbers", "sncr_number_batches", column: "batch_id"
  add_foreign_key "sncr_numbers", "users"
  add_foreign_key "solid_queue_blocked_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_claimed_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_failed_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_ready_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_recurring_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_scheduled_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "stock_adjustments", "stock_locations"
  add_foreign_key "stock_adjustments", "stock_lots"
  add_foreign_key "stock_adjustments", "users", column: "decided_by_user_id"
  add_foreign_key "stock_adjustments", "users", column: "requested_by_user_id"
  add_foreign_key "stock_entries", "stock_locations"
  add_foreign_key "stock_entries", "users", column: "recorded_by_user_id"
  add_foreign_key "stock_external_exit_items", "stock_external_exits"
  add_foreign_key "stock_external_exit_items", "stock_lots"
  add_foreign_key "stock_external_exits", "stock_locations"
  add_foreign_key "stock_external_exits", "users", column: "recorded_by_user_id"
  add_foreign_key "stock_location_staff", "stock_locations"
  add_foreign_key "stock_location_staff", "users"
  add_foreign_key "stock_location_staff", "users", column: "granted_by_user_id"
  add_foreign_key "stock_location_staff", "users", column: "revoked_by_user_id"
  add_foreign_key "stock_locations", "health_units"
  add_foreign_key "stock_locations", "users", column: "updated_by_user_id"
  add_foreign_key "stock_lot_blocks", "cold_chain_excursions"
  add_foreign_key "stock_lot_blocks", "stock_adjustments"
  add_foreign_key "stock_lot_blocks", "stock_locations"
  add_foreign_key "stock_lot_blocks", "stock_lots"
  add_foreign_key "stock_lot_blocks", "users", column: "decided_by_user_id"
  add_foreign_key "stock_lots", "users", column: "created_by_user_id"
  add_foreign_key "stock_lots", "vector_products"
  add_foreign_key "stock_minimums", "stock_locations"
  add_foreign_key "stock_minimums", "users", column: "updated_by_user_id"
  add_foreign_key "stock_minimums", "vector_products"
  add_foreign_key "stock_movements", "collars"
  add_foreign_key "stock_movements", "dispensation_items"
  add_foreign_key "stock_movements", "immunizations"
  add_foreign_key "stock_movements", "rabies_vaccinations"
  add_foreign_key "stock_movements", "stock_adjustments"
  add_foreign_key "stock_movements", "stock_entries"
  add_foreign_key "stock_movements", "stock_external_exits"
  add_foreign_key "stock_movements", "stock_locations"
  add_foreign_key "stock_movements", "stock_lots"
  add_foreign_key "stock_movements", "stock_transfers"
  add_foreign_key "stock_movements", "urgency_administrations"
  add_foreign_key "stock_movements", "users", column: "recorded_by_user_id"
  add_foreign_key "stock_movements", "vector_inspection_measures"
  add_foreign_key "stock_movements", "vector_products"
  add_foreign_key "stock_movements", "vial_openings"
  add_foreign_key "stock_openings", "stock_entries"
  add_foreign_key "stock_openings", "stock_locations"
  add_foreign_key "stock_openings", "vector_products"
  add_foreign_key "stock_transfer_items", "stock_lots"
  add_foreign_key "stock_transfer_items", "stock_transfers"
  add_foreign_key "stock_transfers", "stock_locations", column: "from_location_id"
  add_foreign_key "stock_transfers", "stock_locations", column: "to_location_id"
  add_foreign_key "stock_transfers", "users", column: "received_by_user_id"
  add_foreign_key "stock_transfers", "users", column: "sent_by_user_id"
  add_foreign_key "supply_enrollment_events", "consultations"
  add_foreign_key "supply_enrollment_events", "supply_enrollments"
  add_foreign_key "supply_enrollment_events", "users"
  add_foreign_key "supply_enrollment_import_rows", "supply_enrollment_imports"
  add_foreign_key "supply_enrollment_import_rows", "supply_enrollments"
  add_foreign_key "supply_enrollment_imports", "users", column: "applied_by_user_id"
  add_foreign_key "supply_enrollment_imports", "users", column: "uploaded_by_user_id"
  add_foreign_key "supply_enrollments", "consultations", column: "closed_in_consultation_id"
  add_foreign_key "supply_enrollments", "consultations", column: "opened_in_consultation_id"
  add_foreign_key "supply_enrollments", "consultations", column: "renewed_in_consultation_id"
  add_foreign_key "supply_enrollments", "health_units", column: "preferred_unit_id"
  add_foreign_key "supply_enrollments", "patients"
  add_foreign_key "supply_enrollments", "users", column: "opened_by_user_id"
  add_foreign_key "supply_quota_rule_sets", "users", column: "updated_by_user_id"
  add_foreign_key "supply_quota_rules", "users", column: "created_by_user_id"
  add_foreign_key "supply_quota_rules", "users", column: "replaced_by_user_id"
  add_foreign_key "tfd_accountability", "exam_files"
  add_foreign_key "tfd_accountability", "tfd_cases"
  add_foreign_key "tfd_accountability", "users", column: "closed_by_user_id"
  add_foreign_key "tfd_allowances", "tfd_cases"
  add_foreign_key "tfd_allowances", "tfd_legs"
  add_foreign_key "tfd_case_events", "tfd_cases"
  add_foreign_key "tfd_case_events", "users", column: "by_user_id"
  add_foreign_key "tfd_cases", "care_providers"
  add_foreign_key "tfd_cases", "consultations"
  add_foreign_key "tfd_cases", "patients"
  add_foreign_key "tfd_cases", "transport_destinations"
  add_foreign_key "tfd_cases", "users", column: "requester_user_id"
  add_foreign_key "tfd_legs", "tfd_cases"
  add_foreign_key "tfd_legs", "tfd_legs", column: "outbound_leg_id"
  add_foreign_key "tfd_legs", "transport_trip_passengers"
  add_foreign_key "tfd_legs", "users", column: "created_by_user_id"
  add_foreign_key "tfd_payments", "tfd_cases"
  add_foreign_key "tfd_payments", "users", column: "by_user_id"
  add_foreign_key "transmission_block_areas", "city_blocks"
  add_foreign_key "transmission_block_areas", "transmission_blocks"
  add_foreign_key "transmission_block_cases", "disease_notifications"
  add_foreign_key "transmission_block_cases", "transmission_blocks"
  add_foreign_key "transmission_block_cycles", "transmission_blocks"
  add_foreign_key "transmission_blocks", "city_blocks", column: "center_block_id"
  add_foreign_key "transmission_blocks", "users", column: "confirmed_by_user_id"
  add_foreign_key "transport_attendance_corrections", "transport_trip_passengers"
  add_foreign_key "transport_attendance_corrections", "users", column: "by_user_id"
  add_foreign_key "transport_destinations", "users", column: "updated_by_user_id"
  add_foreign_key "transport_drivers", "users", column: "updated_by_user_id"
  add_foreign_key "transport_drivers", "users"
  add_foreign_key "transport_pending_items", "transport_series"
  add_foreign_key "transport_series", "patients"
  add_foreign_key "transport_series", "transport_destinations"
  add_foreign_key "transport_series", "users", column: "created_by_user_id"
  add_foreign_key "transport_settings", "health_units", column: "tfd_billing_health_unit_id"
  add_foreign_key "transport_settings", "users", column: "updated_by_user_id"
  add_foreign_key "transport_trip_logs", "transport_trips"
  add_foreign_key "transport_trip_logs", "users", column: "closed_by_user_id"
  add_foreign_key "transport_trip_notices", "citizens"
  add_foreign_key "transport_trip_notices", "transport_trip_passengers"
  add_foreign_key "transport_trip_passengers", "appointments"
  add_foreign_key "transport_trip_passengers", "patients"
  add_foreign_key "transport_trip_passengers", "tfd_cases"
  add_foreign_key "transport_trip_passengers", "transport_destinations"
  add_foreign_key "transport_trip_passengers", "transport_series"
  add_foreign_key "transport_trip_passengers", "transport_trip_stops"
  add_foreign_key "transport_trip_passengers", "transport_trips"
  add_foreign_key "transport_trip_passengers", "users", column: "added_by_user_id"
  add_foreign_key "transport_trip_passengers", "users", column: "removed_by_user_id"
  add_foreign_key "transport_trip_stops", "transport_destinations"
  add_foreign_key "transport_trip_stops", "transport_trips"
  add_foreign_key "transport_trips", "transport_drivers"
  add_foreign_key "transport_trips", "transport_series"
  add_foreign_key "transport_trips", "transport_vehicles"
  add_foreign_key "transport_trips", "users", column: "cancelled_by_user_id"
  add_foreign_key "transport_trips", "users", column: "created_by_user_id"
  add_foreign_key "transport_vehicles", "users", column: "updated_by_user_id"
  add_foreign_key "triage_offers", "users", column: "updated_by_user_id"
  add_foreign_key "triage_suggestions", "citizens"
  add_foreign_key "triage_suggestions", "triages", column: "source_triage_id"
  add_foreign_key "triage_suggestions", "triages", column: "taken_triage_id"
  add_foreign_key "triages", "conversations"
  add_foreign_key "triages", "neighborhoods"
  add_foreign_key "triages", "protocol_definitions"
  add_foreign_key "urgency_administrations", "professional_links"
  add_foreign_key "urgency_administrations", "stock_lots"
  add_foreign_key "urgency_administrations", "urgency_encounters"
  add_foreign_key "urgency_administrations", "urgency_prescription_items"
  add_foreign_key "urgency_administrations", "users", column: "recorded_by_user_id"
  add_foreign_key "urgency_bed_stays", "health_units"
  add_foreign_key "urgency_bed_stays", "urgency_beds"
  add_foreign_key "urgency_bed_stays", "urgency_encounters"
  add_foreign_key "urgency_bed_stays", "users", column: "ended_by_user_id"
  add_foreign_key "urgency_bed_stays", "users", column: "started_by_user_id"
  add_foreign_key "urgency_beds", "health_units"
  add_foreign_key "urgency_beds", "users", column: "updated_by_user_id"
  add_foreign_key "urgency_classifications", "professional_links"
  add_foreign_key "urgency_classifications", "protocol_definitions"
  add_foreign_key "urgency_classifications", "urgency_encounters"
  add_foreign_key "urgency_classifications", "users", column: "classified_by_user_id"
  add_foreign_key "urgency_encounters", "attendances"
  add_foreign_key "urgency_encounters", "consultations"
  add_foreign_key "urgency_encounters", "patients", column: "provisional_patient_id"
  add_foreign_key "urgency_encounters", "urgency_classifications", column: "current_classification_id"
  add_foreign_key "urgency_outcomes", "health_teams", column: "counter_referral_health_team_id"
  add_foreign_key "urgency_outcomes", "health_units", column: "counter_referral_health_unit_id"
  add_foreign_key "urgency_outcomes", "urgency_encounters"
  add_foreign_key "urgency_outcomes", "users", column: "recorded_by_user_id"
  add_foreign_key "urgency_prescription_items", "urgency_prescriptions"
  add_foreign_key "urgency_prescriptions", "professional_links"
  add_foreign_key "urgency_prescriptions", "urgency_encounters"
  add_foreign_key "urgency_prescriptions", "urgency_prescriptions", column: "supersedes_id"
  add_foreign_key "urgency_prescriptions", "users", column: "prescribed_by_user_id"
  add_foreign_key "urgency_prescriptions", "users", column: "status_changed_by_user_id"
  add_foreign_key "urgency_stock_shortfalls", "stock_locations"
  add_foreign_key "urgency_stock_shortfalls", "urgency_administrations"
  add_foreign_key "urgency_stock_shortfalls", "users", column: "reconciled_by_user_id"
  add_foreign_key "vaccination_record_checks", "patients"
  add_foreign_key "vaccination_record_checks", "users", column: "checked_by_user_id"
  add_foreign_key "vaccination_record_checks", "vaccine_rooms"
  add_foreign_key "vaccination_settings", "users", column: "updated_by_user_id"
  add_foreign_key "vaccination_statuses", "patients"
  add_foreign_key "vaccine_room_staff", "users"
  add_foreign_key "vaccine_room_staff", "users", column: "granted_by_user_id"
  add_foreign_key "vaccine_room_staff", "users", column: "revoked_by_user_id"
  add_foreign_key "vaccine_room_staff", "vaccine_rooms"
  add_foreign_key "vaccine_rooms", "health_units"
  add_foreign_key "vaccine_rooms", "stock_locations"
  add_foreign_key "vaccine_rooms", "users", column: "updated_by_user_id"
  add_foreign_key "vector_cadences", "neighborhoods"
  add_foreign_key "vector_control_settings", "stock_locations"
  add_foreign_key "vector_inspection_deposits", "vector_inspections"
  add_foreign_key "vector_inspection_measures", "vector_inspections"
  add_foreign_key "vector_inspection_measures", "vector_products"
  add_foreign_key "vector_inspections", "city_blocks"
  add_foreign_key "vector_inspections", "home_visits"
  add_foreign_key "vector_inspections", "households"
  add_foreign_key "vector_inspections", "liraa_draw_items"
  add_foreign_key "vector_inspections", "transmission_blocks"
  add_foreign_key "vector_parameter_versions", "users", column: "created_by_user_id"
  add_foreign_key "vector_samples", "users", column: "result_by_user_id"
  add_foreign_key "vector_samples", "vector_inspections"
  add_foreign_key "vector_stock_shortfalls", "collars"
  add_foreign_key "vector_stock_shortfalls", "rabies_vaccinations"
  add_foreign_key "vector_stock_shortfalls", "stock_locations"
  add_foreign_key "vector_stock_shortfalls", "users", column: "reconciled_by_user_id"
  add_foreign_key "vector_stock_shortfalls", "vector_inspection_measures"
  add_foreign_key "vector_stock_shortfalls", "vector_products"
  add_foreign_key "vector_tasks", "disease_notifications"
  add_foreign_key "vector_tasks", "ovitrap_readings"
  add_foreign_key "vector_tasks", "ovitrap_readings", column: ["ovitrap_reading_id", "ovitrap_id"], primary_key: ["id", "ovitrap_id"], name: "fk_vector_tasks_reading_ovitrap"
  add_foreign_key "vector_tasks", "ovitraps"
  add_foreign_key "vector_tasks", "transmission_blocks"
  add_foreign_key "vector_tasks", "users", column: "closed_by_user_id"
  add_foreign_key "vial_openings", "stock_lots"
  add_foreign_key "vial_openings", "users", column: "closed_by_user_id"
  add_foreign_key "vial_openings", "users", column: "opened_by_user_id"
  add_foreign_key "vial_openings", "vaccine_rooms"
  add_foreign_key "waiting_room_displays", "health_units"
  add_foreign_key "waiting_room_displays", "users", column: "created_by_user_id"
  add_foreign_key "weekly_negative_reports", "health_units"
  add_foreign_key "weekly_negative_reports", "users", column: "recorded_by_user_id"
  add_foreign_key "zoonoses_demands", "ombudsman_forwardings"
  add_foreign_key "zoonoses_demands", "users", column: "assigned_user_id"
  add_foreign_key "zoonoses_parameter_versions", "users", column: "created_by_user_id"
end
