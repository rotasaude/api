# Módulo 26b (plano do api, Task 3; contrato §3–§8; Q7–Q10, Q15–Q17; pré-voo
# B1, B2, B6, B7, A-c10, A-c11, A-n3): a regulação por laudo (APAC, OCI e AIH).
#   - regulation_requests.authorization_kind (bpa | apac | oci | aih, padrão
#     bpa; por laudo só com alvo de procedimento) e o encerramento da OCI (Q7:
#     oci_outcome, oci_exit_reason e oci_closed_at, os três juntos e só na OCI);
#   - regulation_laudos: o laudo, um por pedido, com todo o texto cifrado
#     (CityEncryption) e a versão;
#   - regulation_requested_procedures: o principal (um por pedido) e os
#     secundários, com a marca de realizado (pelo procedimento realizado ou à
#     mão pela regulação);
#   - as FKs do laudo e dos procedimentos para o pedido ficam SEM cascade
#     (Q16): o descarte do rascunho apaga as duas linhas explicitamente
#     (Task 5), e fora do rascunho o pedido nunca some (trigger do 26a);
#   - authorization_number_ranges: as faixas de numeração (Q8), sequencial de
#     7 dígitos, sem sobreposição por tipo, quinto dígito e ano (EXCLUDE);
#   - regulation_authorizations: número (13 dígitos, único), tipo, estágio,
#     validade, financiamento (créditos ⇔ fonte orçamentária, Q9; FAEC com
#     programa, A-n3), o retrato da reserva inicial (fpo_line_id e
#     reserved_cents, fixos desde o INSERT, B2: a reserva viva mora em
#     fpo_reservations), o autorizador e o motivo cifrado de passar do teto;
#   - fpo_lines: o espelho da FPO (código do tamanho do nível; sem a linha
#     `other`; FAEC só por procedimento e com programa, Q9, A-n3) e
#     fpo_reservations: as reservas de teto (a viva: nem liberada nem movida);
#   - regulation_apac_settings: linha única (id 1, CHECK; molde do
#     regulation_rnds_settings, A-c11), o momento da autorização;
#   - fpo_imports: a conferência da importação da FPO (Q10; linhas lidas sem
#     dado pessoal);
#   - apac_exports e oci_queue_exports: as remessas, com o arquivo cifrado;
#   - performed_procedures.regulation_authorization_id: a ligação (Task 10);
#   - signature_requests: o RegulationLaudo é assinável, sempre com a consulta;
#   - regulation_request_events: o andamento aceita review_denied (B7), o
#     motivo da negativa da revisão (Task 9).
# Triggers em db/city_triggers.sql (bloco "Módulo 26b"; o dump não representa
# trigger). Irreversível.
class AddRegulationApac < ActiveRecord::Migration[8.1]
  # Espelhos de Regulation::ApacCatalog (Valor 3), do andamento do 26a e de
  # Signatures::DocumentTypes no dia desta migração (a migração não lê código
  # da aplicação: a lista do banco fica fixa).
  KINDS = %w[bpa apac oci aih].freeze
  OCI_OUTCOMES = %w[concluded not_concluded].freeze
  ROLES = %w[principal secondary].freeze
  PERFORMED_SOURCES = %w[performed_procedure manual].freeze
  PROCEDURE_QUANTITY = (1..999)
  FIFTH_DIGITS = { "apac" => %w[2 7 6 9], "aih" => %w[1 5 8] }.freeze
  STAGES = %w[issued awaiting_review review_denied].freeze
  FINANCINGS = %w[mac faec credits other].freeze
  CEILING_FINANCINGS = %w[mac faec credits].freeze
  BUDGET_SOURCES = %w[01 02 03 04].freeze
  FPO_LEVELS = { "procedure" => 10, "organization_form" => 6, "subgroup" => 4, "group" => 2 }.freeze
  MOMENTS = %w[before after].freeze
  IMPORT_STATUSES = %w[validated applied discarded].freeze
  EVENT_STATUSES = %w[pending returned authorized scheduled completed missed denied cancelled closed external review_denied].freeze
  DOCUMENT_TYPES = %w[Consultation ConsultationAddendum ClinicalDocument LabReport RegulationLaudo].freeze
  COMPETENCE = "'^[0-9]{4}(0[1-9]|1[0-2])$'::text".freeze

  def up
    change_requests
    create_laudos
    create_requested_procedures
    create_number_ranges
    create_fpo_lines
    change_authorizations
    create_reservations
    create_settings
    create_fpo_imports
    create_exports
    add_reference :performed_procedures, :regulation_authorization, type: :uuid, foreign_key: true, index: true
    change_signatures
    replace_check :regulation_request_events, "ck_regulation_request_events_status", in_list("status", EVENT_STATUSES)

    execute File.read(Rails.root.join("db/city_triggers.sql"))
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end

  private

  def change_requests
    add_column :regulation_requests, :authorization_kind, :string, null: false, default: "bpa"
    add_column :regulation_requests, :oci_outcome, :string
    add_column :regulation_requests, :oci_exit_reason, :string, limit: 3
    add_column :regulation_requests, :oci_closed_at, :timestamptz
    add_check_constraint :regulation_requests, in_list("authorization_kind", KINDS), name: "ck_regulation_requests_authorization_kind"
    add_check_constraint :regulation_requests, "authorization_kind::text = 'bpa'::text OR target_type::text = 'procedure'::text",
                         name: "ck_regulation_requests_kind_target"
    add_check_constraint :regulation_requests, "oci_outcome IS NULL OR #{in_list('oci_outcome', OCI_OUTCOMES)}",
                         name: "ck_regulation_requests_oci_outcome"
    add_check_constraint :regulation_requests,
                         "(oci_outcome IS NULL) = (oci_exit_reason IS NULL) AND (oci_outcome IS NULL) = (oci_closed_at IS NULL) " \
                         "AND (oci_outcome IS NULL OR authorization_kind::text = 'oci'::text)",
                         name: "ck_regulation_requests_oci_close"
  end

  def create_laudos
    create_table :regulation_laudos, id: :uuid do |t|
      # Q16: sem cascade (o descarte do rascunho apaga o laudo antes do pedido).
      t.references :regulation_request, type: :uuid, null: false, foreign_key: true, index: false
      # Cifrados com a chave da cidade (CityEncryption::CITY_KEYED_TARGETS).
      t.text :clinical_summary, null: false
      t.text :cid_principal, null: false
      t.text :cid_secondary
      t.text :findings
      t.text :character
      t.text :clinic
      t.integer :version, null: false, default: 1
      t.timestamps
    end
    add_index :regulation_laudos, :regulation_request_id, unique: true, name: "idx_regulation_laudos_request"
    add_check_constraint :regulation_laudos, "version >= 1", name: "ck_regulation_laudos_version"
  end

  def create_requested_procedures
    create_table :regulation_requested_procedures, id: :uuid do |t|
      # Q16: sem cascade (o descarte do rascunho apaga as linhas antes do pedido).
      t.references :regulation_request, type: :uuid, null: false, foreign_key: true, index: false
      t.string :sigtap_code, limit: 10, null: false
      t.string :role, null: false
      t.integer :quantity, null: false
      t.date :performed_at
      t.string :performed_source
      t.references :performed_procedure, type: :uuid, foreign_key: true, index: false
      t.references :performed_by_user, type: :uuid, foreign_key: { to_table: :users }, index: false
      t.timestamps
    end
    add_index :regulation_requested_procedures, %i[regulation_request_id sigtap_code], unique: true,
                                                                                      name: "idx_regulation_requested_procedures_code"
    add_index :regulation_requested_procedures, :regulation_request_id, unique: true, where: "role::text = 'principal'::text",
                                                                        name: "idx_regulation_requested_procedures_principal"
    add_index :regulation_requested_procedures, :performed_procedure_id, unique: true, where: "performed_procedure_id IS NOT NULL",
                                                                         name: "idx_regulation_requested_procedures_performed"
    add_check_constraint :regulation_requested_procedures, in_list("role", ROLES), name: "ck_regulation_requested_procedures_role"
    add_check_constraint :regulation_requested_procedures,
                         "quantity >= #{PROCEDURE_QUANTITY.min} AND quantity <= #{PROCEDURE_QUANTITY.max}",
                         name: "ck_regulation_requested_procedures_quantity"
    add_check_constraint :regulation_requested_procedures,
                         "(performed_source IS NULL OR #{in_list('performed_source', PERFORMED_SOURCES)}) " \
                         "AND (performed_at IS NULL) = (performed_source IS NULL) " \
                         "AND (performed_source IS NOT NULL AND performed_source::text = 'performed_procedure'::text) = (performed_procedure_id IS NOT NULL)",
                         name: "ck_regulation_requested_procedures_performed"
  end

  def create_number_ranges
    create_table :authorization_number_ranges, id: :uuid do |t|
      t.string :kind, null: false
      t.string :fifth_digit, limit: 1, null: false
      t.integer :year, null: false
      t.integer :first_number, null: false
      t.integer :last_number, null: false
      t.integer :next_number, null: false
      t.boolean :active, null: false, default: true
      t.references :created_by_user, type: :uuid, null: false, foreign_key: { to_table: :users }, index: false
      t.timestamps
    end
    pairs = FIFTH_DIGITS.map { |kind, digits| "(kind::text = '#{kind}'::text AND #{in_list('fifth_digit', digits)})" }
    add_check_constraint :authorization_number_ranges, pairs.join(" OR "), name: "ck_authorization_number_ranges_fifth_digit"
    add_check_constraint :authorization_number_ranges,
                         "first_number >= 1 AND first_number <= last_number AND last_number <= 9999999 " \
                         "AND next_number >= first_number AND next_number <= (last_number + 1)",
                         name: "ck_authorization_number_ranges_numbers"
    add_check_constraint :authorization_number_ranges, "year >= 2000 AND year <= 2099", name: "ck_authorization_number_ranges_year"
    # 409 number_range_overlap (Task 6).
    add_exclusion_constraint :authorization_number_ranges,
                             "kind WITH =, fifth_digit WITH =, year WITH =, int4range(first_number, last_number, '[]'::text) WITH &&",
                             using: :gist, name: "excl_authorization_number_ranges_overlap"
  end

  def create_fpo_lines
    create_table :fpo_lines, id: :uuid do |t|
      t.string :competence, limit: 6, null: false
      t.references :care_provider, type: :uuid, null: false, foreign_key: true, index: false
      t.string :level, null: false
      t.string :code, limit: 10, null: false
      t.string :financing, null: false
      t.string :faec_program, limit: 6
      t.integer :quantity, null: false
      t.bigint :amount_cents, null: false
      t.bigint :complement_cents_per_unit, null: false, default: 0
      t.integer :version, null: false, default: 1
      t.references :created_by_user, type: :uuid, null: false, foreign_key: { to_table: :users }, index: false
      t.references :updated_by_user, type: :uuid, null: false, foreign_key: { to_table: :users }, index: false
      t.timestamps
    end
    # 409 duplicate_fpo_line (Task 7); o programa nulo conta como um valor.
    add_index :fpo_lines, "competence, care_provider_id, level, code, financing, COALESCE(faec_program, ''::character varying)",
              unique: true, name: "idx_fpo_lines_unique"
    lengths = FPO_LEVELS.map { |level, size| "WHEN '#{level}'::text THEN #{size}" }.join(" ")
    add_check_constraint :fpo_lines, "competence::text ~ #{COMPETENCE}", name: "ck_fpo_lines_competence"
    add_check_constraint :fpo_lines, in_list("level", FPO_LEVELS.keys), name: "ck_fpo_lines_level"
    add_check_constraint :fpo_lines, "code::text ~ '^[0-9]+$'::text AND length(code::text) = CASE level::text #{lengths} ELSE NULL::integer END",
                         name: "ck_fpo_lines_code"
    add_check_constraint :fpo_lines, in_list("financing", CEILING_FINANCINGS), name: "ck_fpo_lines_financing"
    add_check_constraint :fpo_lines, "financing::text <> 'faec'::text OR level::text = 'procedure'::text", name: "ck_fpo_lines_faec_level"
    add_check_constraint :fpo_lines, "(financing::text = 'faec'::text) = (faec_program IS NOT NULL)", name: "ck_fpo_lines_faec_program"
    add_check_constraint :fpo_lines, "quantity >= 0 AND amount_cents >= 0 AND complement_cents_per_unit >= 0", name: "ck_fpo_lines_amounts"
    add_check_constraint :fpo_lines, "version >= 1", name: "ck_fpo_lines_version"
  end

  def change_authorizations
    add_column :regulation_authorizations, :number, :string, limit: 13
    add_column :regulation_authorizations, :authorization_kind, :string, null: false, default: "bpa"
    add_column :regulation_authorizations, :stage, :string
    add_column :regulation_authorizations, :valid_from_competence, :string, limit: 6
    add_column :regulation_authorizations, :valid_until_competence, :string, limit: 6
    add_column :regulation_authorizations, :financing, :string
    add_column :regulation_authorizations, :faec_program, :string, limit: 6
    add_column :regulation_authorizations, :budget_source, :string, limit: 2
    # B2: retrato da reserva inicial, fixo desde o INSERT (a viva: fpo_reservations).
    add_reference :regulation_authorizations, :fpo_line, type: :uuid, foreign_key: true, index: false
    add_column :regulation_authorizations, :reserved_cents, :bigint
    add_reference :regulation_authorizations, :authorizer_professional, type: :uuid, foreign_key: { to_table: :professionals }, index: false
    # Cifrado com a chave da cidade (CityEncryption::CITY_KEYED_TARGETS).
    add_column :regulation_authorizations, :ceiling_override_reason, :text
    add_index :regulation_authorizations, :number, unique: true, where: "number IS NOT NULL", name: "idx_regulation_authorizations_number"
    add_check_constraint :regulation_authorizations, "number IS NULL OR number::text ~ '^[0-9]{13}$'::text",
                         name: "ck_regulation_authorizations_number"
    add_check_constraint :regulation_authorizations, in_list("authorization_kind", KINDS), name: "ck_regulation_authorizations_authorization_kind"
    add_check_constraint :regulation_authorizations, "stage IS NULL OR #{in_list('stage', STAGES)}", name: "ck_regulation_authorizations_stage"
    add_check_constraint :regulation_authorizations, "authorization_kind::text <> 'bpa'::text OR (stage IS NULL AND number IS NULL)",
                         name: "ck_regulation_authorizations_bpa"
    add_check_constraint :regulation_authorizations, "number IS NULL OR stage::text = 'issued'::text", name: "ck_regulation_authorizations_issued"
    add_check_constraint :regulation_authorizations,
                         "(valid_from_competence IS NULL OR valid_from_competence::text ~ #{COMPETENCE}) " \
                         "AND (valid_until_competence IS NULL OR valid_until_competence::text ~ #{COMPETENCE})",
                         name: "ck_regulation_authorizations_competences"
    add_check_constraint :regulation_authorizations, "financing IS NULL OR #{in_list('financing', FINANCINGS)}",
                         name: "ck_regulation_authorizations_financing"
    add_check_constraint :regulation_authorizations,
                         "(financing IS NOT NULL AND financing::text = 'credits'::text) = (budget_source IS NOT NULL) " \
                         "AND (budget_source IS NULL OR #{in_list('budget_source', BUDGET_SOURCES)})",
                         name: "ck_regulation_authorizations_budget_source"
    add_check_constraint :regulation_authorizations, "financing IS NULL OR financing::text <> 'faec'::text OR faec_program IS NOT NULL",
                         name: "ck_regulation_authorizations_faec_program"
    add_check_constraint :regulation_authorizations, "(fpo_line_id IS NULL) = (reserved_cents IS NULL) AND (reserved_cents IS NULL OR reserved_cents >= 0)",
                         name: "ck_regulation_authorizations_reservation"
  end

  def create_reservations
    create_table :fpo_reservations, id: :uuid do |t|
      t.references :fpo_line, type: :uuid, null: false, foreign_key: true, index: false
      t.references :regulation_authorization, type: :uuid, null: false, foreign_key: true, index: true
      t.string :competence, limit: 6, null: false
      t.bigint :cents, null: false
      t.integer :quantity, null: false
      t.datetime :released_at
      t.references :moved_to_reservation, type: :uuid, foreign_key: { to_table: :fpo_reservations }, index: false
      t.datetime :created_at, null: false
    end
    # A reserva viva da linha (o saldo, Valor 8).
    add_index :fpo_reservations, :fpo_line_id, where: "released_at IS NULL AND moved_to_reservation_id IS NULL", name: "idx_fpo_reservations_live"
    add_check_constraint :fpo_reservations, "competence::text ~ #{COMPETENCE}", name: "ck_fpo_reservations_competence"
    add_check_constraint :fpo_reservations, "cents >= 0 AND quantity >= 1", name: "ck_fpo_reservations_values"
  end

  def create_settings
    create_table :regulation_apac_settings, id: :smallint do |t|
      t.string :authorization_moment, null: false, default: "before"
      t.integer :version, null: false, default: 1
      t.references :updated_by_user, type: :uuid, foreign_key: { to_table: :users }, index: false
      t.datetime :updated_at, null: false
    end
    add_check_constraint :regulation_apac_settings, "id = 1", name: "ck_regulation_apac_settings_singleton"
    add_check_constraint :regulation_apac_settings, in_list("authorization_moment", MOMENTS), name: "ck_regulation_apac_settings_moment"
    execute "INSERT INTO regulation_apac_settings (id, updated_at) VALUES (1, now())"
  end

  def create_fpo_imports
    create_table :fpo_imports, id: :uuid do |t|
      t.string :status, null: false, default: "validated"
      t.string :file_sha256, limit: 64, null: false
      # As linhas lidas do CSV (sem dado pessoal) e o relatório da conferência.
      t.jsonb :rows, null: false, default: []
      t.jsonb :report, null: false, default: {}
      t.references :uploaded_by_user, type: :uuid, null: false, foreign_key: { to_table: :users }, index: false
      t.references :applied_by_user, type: :uuid, foreign_key: { to_table: :users }, index: false
      t.datetime :applied_at
      t.integer :version, null: false, default: 1
      t.timestamps
    end
    add_check_constraint :fpo_imports, in_list("status", IMPORT_STATUSES), name: "ck_fpo_imports_status"
    add_check_constraint :fpo_imports, "file_sha256::text ~ '^[0-9a-f]{64}$'::text", name: "ck_fpo_imports_sha256"
    add_check_constraint :fpo_imports,
                         "(applied_at IS NOT NULL) = (status::text = 'applied'::text) AND (applied_by_user_id IS NOT NULL) = (applied_at IS NOT NULL)",
                         name: "ck_fpo_imports_applied"
    add_check_constraint :fpo_imports, "version >= 1", name: "ck_fpo_imports_version"
  end

  def create_exports
    create_table :apac_exports, id: :uuid do |t|
      t.string :competence, limit: 6, null: false
      t.references :health_unit, type: :uuid, null: false, foreign_key: true, index: false
      # Cifrado com a chave da cidade (CityEncryption::CITY_KEYED_TARGETS).
      t.text :file, null: false
      t.string :sha256, limit: 64, null: false
      t.string :layout_version, limit: 20, null: false
      t.integer :apacs, null: false
      t.integer :version, null: false
      t.references :generated_by_user, type: :uuid, null: false, foreign_key: { to_table: :users }, index: false
      t.datetime :generated_at, null: false
    end
    add_index :apac_exports, %i[health_unit_id competence version], unique: true, name: "idx_apac_exports_version"
    add_check_constraint :apac_exports, "competence::text ~ #{COMPETENCE} AND sha256::text ~ '^[0-9a-f]{64}$'::text",
                         name: "ck_apac_exports_format"
    add_check_constraint :apac_exports, "version >= 1 AND apacs >= 0", name: "ck_apac_exports_numbers"

    create_table :oci_queue_exports, id: :uuid do |t|
      t.string :competence, limit: 6, null: false
      # Cifrado com a chave da cidade (CityEncryption::CITY_KEYED_TARGETS).
      t.text :file, null: false
      t.string :sha256, limit: 64, null: false
      t.integer :rows, null: false
      t.integer :version, null: false
      t.datetime :generated_at, null: false
      # Nulo quando quem gera é o job do 1º dia útil (Task 14).
      t.references :generated_by_user, type: :uuid, foreign_key: { to_table: :users }, index: false
    end
    add_index :oci_queue_exports, %i[competence version], unique: true, name: "idx_oci_queue_exports_version"
    add_check_constraint :oci_queue_exports, "competence::text ~ #{COMPETENCE} AND sha256::text ~ '^[0-9a-f]{64}$'::text",
                         name: "ck_oci_queue_exports_format"
    add_check_constraint :oci_queue_exports, "version >= 1 AND rows >= 0", name: "ck_oci_queue_exports_numbers"
  end

  def change_signatures
    replace_check :signature_requests, "ck_signature_requests_document_type", in_list("document_type", DOCUMENT_TYPES)
    replace_check :signature_requests, "ck_signature_requests_consultation",
                  "(document_type::text = 'LabReport'::text AND consultation_id IS NULL) " \
                  "OR (#{in_list('document_type', %w[Consultation ConsultationAddendum RegulationLaudo])} AND consultation_id IS NOT NULL) " \
                  "OR document_type::text = 'ClinicalDocument'::text"
  end

  def quoted(list) = list.map { |value| "'#{value}'::text" }.join(", ")
  def in_list(column, list) = "#{column}::text = ANY (ARRAY[#{quoted(list)}])"

  def replace_check(table, name, expression)
    remove_check_constraint table, name: name
    add_check_constraint table, expression, name: name
  end
end
