# Módulo 27 insumos (plano, Task 14; contrato §5; D13, Q12, Q21; rulings N11):
# o comodato de glicosímetro e leitor de glicose.
#   - device_models: o modelo do aparelho, gravado pelo municipal_admin (D13):
#     nome (único sem caixa), tipo, fornecedor, a tira compatível
#     (`compatible_supply_catalog_item_id`, sem FK: o material é da
#     plataforma), ativo e a versão (concorrência otimista);
#   - device_loans: o empréstimo ao paciente na unidade, com o termo aceito.
#     O serial é único entre os ativos (índice parcial). `returned_at` é o FIM
#     do empréstimo, qualquer que seja ele (N11): a devolução, a troca e a
#     perda o gravam, e só o ativo não o tem. A perda leva o boletim de
#     ocorrência (`police_report_number`, cifrado com a chave da cidade); a
#     troca, o empréstimo novo (`replaced_by_loan_id`, único: um novo substitui
#     um antigo). O empréstimo guarda a unidade de origem (`health_unit_id`) e
#     o fim guarda a do ato (`closed_health_unit_id`, Q27): a devolução, a
#     troca e a perda podem ser em outra farmácia da cidade.
# Triggers em db/city_triggers.sql: nada some; o empréstimo só sai de
# `active`, uma vez, subindo a versão; o modelo sobe a versão em todo UPDATE.
# A re-cifra regrava só o boletim. Irreversível.
class AddDeviceLoans < ActiveRecord::Migration[8.1]
  # Espelho de Supplies::Catalog no dia desta migração (a migração não lê
  # código da aplicação: a lista do banco fica fixa no que foi migrado).
  DEVICE_KINDS = %w[glucometer cgm_reader].freeze
  LOAN_STATUSES = %w[active returned replaced lost].freeze
  NAME_LENGTH = (3..120)
  SUPPLIER_MAX = 120

  def up
    create_device_models
    create_device_loans

    execute File.read(Rails.root.join("db/city_triggers.sql"))
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end

  private

  def create_device_models
    create_table :device_models, id: :uuid do |t|
      t.string :name, null: false
      t.string :kind, null: false
      t.string :supplier
      t.uuid :compatible_supply_catalog_item_id
      t.boolean :active, null: false, default: true
      t.integer :version, null: false, default: 1
      t.timestamps
    end
    add_index :device_models, "lower((name)::text)", unique: true, name: "idx_device_models_name"
    add_check_constraint :device_models, "kind::text = ANY (ARRAY[#{quoted(DEVICE_KINDS)}]::text[])", name: "ck_device_models_kind"
    add_check_constraint :device_models,
                         "char_length(name::text) >= #{NAME_LENGTH.min} AND char_length(name::text) <= #{NAME_LENGTH.max} AND " \
                         "(supplier IS NULL OR char_length(supplier::text) <= #{SUPPLIER_MAX}) AND version >= 1",
                         name: "ck_device_models_name"
  end

  def create_device_loans
    create_table :device_loans, id: :uuid do |t|
      t.references :device_model, type: :uuid, null: false, foreign_key: true, index: false
      t.string :serial_number, null: false
      t.references :patient, type: :uuid, null: false, foreign_key: true, index: false
      t.references :health_unit, type: :uuid, null: false, foreign_key: true, index: false
      t.timestamptz :term_accepted_at, null: false
      t.timestamptz :loaned_at, null: false
      t.timestamptz :returned_at
      t.string :status, null: false, default: "active"
      t.references :replaced_by_loan, type: :uuid, foreign_key: { to_table: :device_loans }, index: false
      t.references :closed_health_unit, type: :uuid, foreign_key: { to_table: :health_units }, index: false
      t.text :police_report_number
      t.integer :version, null: false, default: 1
      t.references :created_by_user, type: :uuid, null: false, foreign_key: { to_table: :users }, index: false
      t.timestamps
    end
    add_index :device_loans, :serial_number, unique: true, where: "status::text = 'active'::text", name: "idx_device_loans_active_serial"
    add_index :device_loans, %i[health_unit_id loaned_at], name: "idx_device_loans_unit"
    add_index :device_loans, %i[patient_id loaned_at], name: "idx_device_loans_patient"
    add_index :device_loans, :replaced_by_loan_id, unique: true, where: "replaced_by_loan_id IS NOT NULL", name: "idx_device_loans_replaced_by"
    add_check_constraint :device_loans, "status::text = ANY (ARRAY[#{quoted(LOAN_STATUSES)}]::text[]) AND version >= 1",
                         name: "ck_device_loans_status"
    add_check_constraint :device_loans, "(status::text = 'lost'::text) = (police_report_number IS NOT NULL)", name: "ck_device_loans_lost"
    add_check_constraint :device_loans, "(status::text = 'replaced'::text) = (replaced_by_loan_id IS NOT NULL) AND replaced_by_loan_id <> id",
                         name: "ck_device_loans_replaced"
    # N11: `returned_at` é o fim do empréstimo (devolução, troca ou perda).
    add_check_constraint :device_loans, "(status::text = 'active'::text) = (returned_at IS NULL)", name: "ck_device_loans_returned"
    # Q27: a unidade do ato que encerra o empréstimo (só no fim).
    add_check_constraint :device_loans, "(status::text = 'active'::text) = (closed_health_unit_id IS NULL)", name: "ck_device_loans_closed"
  end

  def quoted(list) = list.map { |value| "'#{value}'::text" }.join(", ")
end
