# Módulo 27 insumos (plano, Task 7; contrato §3, §4 e §6; Q7, Q8; pré-voo
# A5, A10, A11, A16, N12): a espinha dos programas de diabetes e estomia.
#   - supply_quota_rules (D8): as regras de cota da cidade, só de acréscimo; a
#     troca do conjunto marca `replaced_at` nas antigas (uma vez) e grava as
#     novas com a versão seguinte. `fixed` leva `quantity`; `per_prescription`
#     leva `factor_field` (e o teto opcional `cap`);
#   - supply_enrollments: a inscrição do paciente no programa (no máximo uma
#     `active` por paciente e programa), com o CID, o perfil, o motivo da
#     exceção e o laudo externo cifrados (D16: texto, não jsonb), a cota
#     congelada (`quotas`, sem cifra), `activated_at` (D6) e
#     `closed_in_consultation_id` (Q7);
#   - supply_enrollment_events (D6): aberta, renovada, encerrada, inativada;
#     só acréscimo;
#   - dispensations: a terceira origem (`supply_enrollment_id`) e quem retira
#     (`collector_name`/`collector_document`, cifrados, juntos, só por
#     inscrição);
#   - dispensation_items: o material (`supply_catalog_item_id`, sem FK: é da
#     plataforma) no lugar do medicamento, o grupo copiado (D7), a exceção de
#     cota (motivo cifrado e quem liberou); a linha de insumo nunca tem item
#     de receita (N12);
#   - health_units: o ponto de estomia (nunca UBS) e o responsável;
#   - performed_procedures: a fonte `supply`, apontando o item dispensado
#     (único). O rota_performed_procedure_guard já torna a coluna nova
#     imutável (compara a linha inteira menos as que andam).
# Triggers em db/city_triggers.sql (A10: a re-cifra das colunas novas passa
# pelos triggers de dispensations e dispensation_items). Irreversível.
class AddSupplyPrograms < ActiveRecord::Migration[8.1]
  # Espelho de Supplies::Catalog, SupplyQuotaRule e PerformedProcedure no dia
  # desta migração (a migração não lê código da aplicação: a lista do banco
  # fica fixa no que foi migrado).
  PROGRAMS = %w[diabetes ostomy].freeze
  PROGRAM_GROUPS = { "diabetes" => %w[glucose_strip lancet insulin_syringe pen_needle], "ostomy" => %w[ostomy_bag ostomy_accessory] }.freeze
  GROUPS = %w[glucose_strip lancet insulin_syringe pen_needle ostomy_bag ostomy_accessory other].freeze
  RULE_KINDS = %w[fixed per_prescription].freeze
  FACTOR_FIELDS = %w[measurements_per_day applications_per_day].freeze
  QUOTA_QUANTITY = (1..9_999)
  PERIOD_RANGE = (1..365)
  MAX_RULES = 100
  ENROLLMENT_STATUSES = %w[active inactive closed].freeze
  ORIGINS = %w[consultation external_report import].freeze
  EVENT_KINDS = %w[opened renewed closed inactivated].freeze
  SOURCES = %w[attendance consultation lab_report manual tfd psychosocial urgency supply].freeze
  INSTRUMENTS = %w[bpa_i bpa_c not_bpa].freeze
  CHARACTERS = %w[elective urgent].freeze

  def up
    create_quota_rules
    create_enrollments
    create_enrollment_events
    change_dispensations
    change_dispensation_items
    change_health_units
    change_performed_procedures

    execute File.read(Rails.root.join("db/city_triggers.sql"))
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end

  private

  def create_quota_rules
    create_table :supply_quota_rules, id: :uuid do |t|
      t.string :program, null: false
      t.integer :position, null: false
      t.jsonb :profile_match, null: false, default: {}
      t.string :group, null: false
      t.string :kind, null: false
      t.integer :quantity
      t.string :factor_field
      t.integer :period_days, null: false, default: 30
      t.integer :cap
      t.integer :version, null: false
      t.references :created_by_user, type: :uuid, null: false, foreign_key: { to_table: :users }, index: false
      t.datetime :replaced_at
      t.references :replaced_by_user, type: :uuid, foreign_key: { to_table: :users }, index: false
      t.datetime :created_at, null: false
    end
    add_index :supply_quota_rules, %i[program position], where: "replaced_at IS NULL", name: "idx_supply_quota_rules_active"
    add_check_constraint :supply_quota_rules,
                         "program::text = ANY (ARRAY[#{quoted(PROGRAMS)}]::text[]) AND (#{program_groups})",
                         name: "ck_supply_quota_rules_program"
    add_check_constraint :supply_quota_rules,
                         "kind::text = ANY (ARRAY[#{quoted(RULE_KINDS)}]::text[]) AND " \
                         "(factor_field IS NULL OR factor_field::text = ANY (ARRAY[#{quoted(FACTOR_FIELDS)}]::text[])) AND " \
                         "((kind::text = 'fixed'::text) = (quantity IS NOT NULL AND factor_field IS NULL AND cap IS NULL)) AND " \
                         "((kind::text = 'per_prescription'::text) = (factor_field IS NOT NULL AND quantity IS NULL))",
                         name: "ck_supply_quota_rules_kind"
    add_check_constraint :supply_quota_rules,
                         "(quantity IS NULL OR quantity >= #{QUOTA_QUANTITY.min} AND quantity <= #{QUOTA_QUANTITY.max}) AND " \
                         "(cap IS NULL OR cap >= #{QUOTA_QUANTITY.min} AND cap <= #{QUOTA_QUANTITY.max}) AND " \
                         "period_days >= #{PERIOD_RANGE.min} AND period_days <= #{PERIOD_RANGE.max} AND " \
                         "position >= 1 AND position <= #{MAX_RULES} AND version >= 1 AND jsonb_typeof(profile_match) = 'object'::text",
                         name: "ck_supply_quota_rules_ranges"
    add_check_constraint :supply_quota_rules, "(replaced_at IS NULL) = (replaced_by_user_id IS NULL)",
                         name: "ck_supply_quota_rules_replaced"
  end

  def create_enrollments
    create_table :supply_enrollments, id: :uuid do |t|
      t.string :program, null: false
      t.references :patient, type: :uuid, null: false, foreign_key: true, index: false
      t.references :preferred_unit, type: :uuid, foreign_key: { to_table: :health_units }, index: false
      t.text :cid10, null: false
      t.text :profile, null: false
      t.jsonb :quotas, null: false, default: []
      t.text :override_reason
      t.date :valid_until, null: false
      t.string :status, null: false, default: "active"
      t.string :origin, null: false
      t.references :opened_in_consultation, type: :uuid, foreign_key: { to_table: :consultations }, index: false
      t.references :renewed_in_consultation, type: :uuid, foreign_key: { to_table: :consultations }, index: false
      t.references :closed_in_consultation, type: :uuid, foreign_key: { to_table: :consultations }, index: false
      t.text :external_report
      t.timestamptz :last_withdrawal_at
      t.timestamptz :activated_at, null: false
      t.references :opened_by_user, type: :uuid, null: false, foreign_key: { to_table: :users }, index: false
      t.integer :version, null: false, default: 1
      t.timestamps
    end
    add_index :supply_enrollments, %i[patient_id program], unique: true, where: "status::text = 'active'::text",
                                                           name: "idx_supply_enrollments_one_active"
    add_index :supply_enrollments, %i[patient_id created_at], name: "idx_supply_enrollments_patient"
    add_check_constraint :supply_enrollments,
                         "program::text = ANY (ARRAY[#{quoted(PROGRAMS)}]::text[]) AND " \
                         "status::text = ANY (ARRAY[#{quoted(ENROLLMENT_STATUSES)}]::text[]) AND " \
                         "origin::text = ANY (ARRAY[#{quoted(ORIGINS)}]::text[])",
                         name: "ck_supply_enrollments_domains"
    add_check_constraint :supply_enrollments,
                         "((origin::text = 'consultation'::text) = (opened_in_consultation_id IS NOT NULL)) AND " \
                         "(origin::text <> 'external_report'::text OR external_report IS NOT NULL)",
                         name: "ck_supply_enrollments_origin"
    add_check_constraint :supply_enrollments, "closed_in_consultation_id IS NULL OR status::text = 'closed'::text",
                         name: "ck_supply_enrollments_closed"
    add_check_constraint :supply_enrollments, "jsonb_typeof(quotas) = 'array'::text AND version >= 1",
                         name: "ck_supply_enrollments_quotas"
  end

  def create_enrollment_events
    create_table :supply_enrollment_events, id: :uuid do |t|
      t.references :supply_enrollment, type: :uuid, null: false, foreign_key: true, index: false
      t.string :kind, null: false
      t.references :consultation, type: :uuid, foreign_key: true, index: false
      t.references :user, type: :uuid, foreign_key: true, index: false
      t.string :origin
      t.timestamptz :at, null: false
      t.datetime :created_at, null: false
    end
    add_index :supply_enrollment_events, %i[supply_enrollment_id at], name: "idx_supply_enrollment_events_enrollment"
    add_check_constraint :supply_enrollment_events,
                         "kind::text = ANY (ARRAY[#{quoted(EVENT_KINDS)}]::text[]) AND " \
                         "(origin IS NULL OR origin::text = ANY (ARRAY[#{quoted(ORIGINS)}]::text[])) AND " \
                         "((origin::text IS NOT DISTINCT FROM 'consultation'::text) = (consultation_id IS NOT NULL))",
                         name: "ck_supply_enrollment_events_domains"
  end

  def change_dispensations
    add_reference :dispensations, :supply_enrollment, type: :uuid, foreign_key: true, index: false
    add_column :dispensations, :collector_name, :text
    add_column :dispensations, :collector_document, :text
    add_index :dispensations, :supply_enrollment_id, name: "idx_dispensations_supply_enrollment"
    replace_check :dispensations, "ck_dispensations_prescription",
                  "num_nonnulls(clinical_document_id, external_prescription_id, supply_enrollment_id) = 1"
    add_check_constraint :dispensations,
                         "((collector_name IS NULL) = (collector_document IS NULL)) AND " \
                         "(collector_name IS NULL OR supply_enrollment_id IS NOT NULL)",
                         name: "ck_dispensations_collector"
  end

  def change_dispensation_items
    change_column_null :dispensation_items, :catalog_item_id, true
    add_column :dispensation_items, :supply_catalog_item_id, :uuid
    add_column :dispensation_items, :supply_group, :string
    add_column :dispensation_items, :quota_override_reason, :text
    add_reference :dispensation_items, :override_by_user, type: :uuid, foreign_key: { to_table: :users }, index: false
    add_check_constraint :dispensation_items, "num_nonnulls(catalog_item_id, supply_catalog_item_id) = 1",
                         name: "ck_dispensation_items_item"
    # N12: a linha de medicamento tem exatamente um item de receita; a de
    # insumo (por inscrição) nenhum.
    replace_check :dispensation_items, "ck_dispensation_items_source",
                  "(supply_catalog_item_id IS NULL AND num_nonnulls(prescription_item_id, external_prescription_item_id) = 1) OR " \
                  "(supply_catalog_item_id IS NOT NULL AND prescription_item_id IS NULL AND external_prescription_item_id IS NULL)"
    add_check_constraint :dispensation_items,
                         "((supply_catalog_item_id IS NULL) = (supply_group IS NULL)) AND " \
                         "(supply_group IS NULL OR supply_group::text = ANY (ARRAY[#{quoted(GROUPS)}]::text[]))",
                         name: "ck_dispensation_items_supply_group"
    add_check_constraint :dispensation_items,
                         "((quota_override_reason IS NULL) = (override_by_user_id IS NULL)) AND " \
                         "(quota_override_reason IS NULL OR supply_catalog_item_id IS NOT NULL)",
                         name: "ck_dispensation_items_override"
  end

  def change_health_units
    add_column :health_units, :ostomy_service, :boolean, null: false, default: false
    add_reference :health_units, :ostomy_responsible_professional, type: :uuid, foreign_key: { to_table: :professionals }, index: false
    add_check_constraint :health_units,
                         "(NOT ostomy_service OR kind::text <> 'ubs'::text) AND " \
                         "(ostomy_responsible_professional_id IS NULL OR ostomy_service)",
                         name: "ck_health_units_ostomy"
  end

  def change_performed_procedures
    add_reference :performed_procedures, :dispensation_item, type: :uuid, foreign_key: true, index: false
    add_index :performed_procedures, :dispensation_item_id, unique: true, where: "dispensation_item_id IS NOT NULL",
                                                            name: "idx_performed_procedures_dispensation_item"
    replace_check :performed_procedures, "ck_performed_procedures_domains",
                  "source::text = ANY (ARRAY[#{quoted(SOURCES)}]::text[]) " \
                  "AND instrument::text = ANY (ARRAY[#{quoted(INSTRUMENTS)}]::text[]) " \
                  "AND character::text = ANY (ARRAY[#{quoted(CHARACTERS)}]::text[]) " \
                  "AND status::text = ANY (ARRAY['recorded'::text, 'cancelled'::text])"
    replace_check :performed_procedures, "ck_performed_procedures_source_ref",
                  "(source::text <> 'attendance'::text OR attendance_id IS NOT NULL) " \
                  "AND (source::text <> 'consultation'::text OR consultation_id IS NOT NULL) " \
                  "AND (source::text <> 'lab_report'::text OR (lab_report_item_id IS NOT NULL AND exam_provider_id IS NOT NULL)) " \
                  "AND (source::text <> 'tfd'::text OR tfd_allowance_id IS NOT NULL) " \
                  "AND ((source::text = 'psychosocial'::text) = (psychosocial_action_id IS NOT NULL)) " \
                  "AND ((source::text = 'urgency'::text) = (urgency_encounter_id IS NOT NULL)) " \
                  "AND ((source::text = 'supply'::text) = (dispensation_item_id IS NOT NULL))"
  end

  # O grupo da regra é um dos do programa.
  def program_groups
    PROGRAM_GROUPS.map { |program, groups| "(program::text = '#{program}'::text AND \"group\"::text = ANY (ARRAY[#{quoted(groups)}]::text[]))" }
                  .join(" OR ")
  end

  def quoted(list) = list.map { |value| "'#{value}'::text" }.join(", ")

  def replace_check(table, name, expression)
    remove_check_constraint table, name: name
    add_check_constraint table, expression, name: name
  end
end
