# Módulo 27 insumos (plano, Task 16; contrato §3; D14, Q12, Q21): a importação
# dos pacientes atuais dos programas, no molde do saldo inicial do 27b
# (20261125900004).
#   - supply_enrollment_imports: a importação, com o arquivo cifrado
#     (CityEncryption; apagado ao aplicar ou descartar), as contagens, o
#     relatório (só códigos e contagens), quem enviou e quem aplicou. Situação
#     uploaded → validated → applied | discarded, sempre com version + 1
#     (concorrência otimista). Sem desfazer (Q12);
#   - supply_enrollment_import_rows: a linha da planilha, a situação (valid |
#     error | applied) com os códigos e a inscrição que ela gerou. Nada do que
#     foi lido (CPF, CNS, CID, perfil): o apply relê a linha do arquivo.
# Triggers em db/city_triggers.sql (bloco "Módulo 27 — importação dos
# pacientes"; o dump não representa trigger): nada some, salvo as linhas da
# importação descartada sem linha aplicada (retenção de 7 dias, Q30).
# Irreversível.
class AddSupplyEnrollmentImports < ActiveRecord::Migration[8.1]
  # Espelhos de SupplyEnrollmentImport::STATUSES, SupplyEnrollmentImportRow::STATUSES
  # e SupplyEnrollmentImports::Reader::MAX_ROWS no dia desta migração (a
  # migração não lê código da aplicação).
  STATUSES = %w[uploaded validated applied discarded].freeze
  ROW_STATUSES = %w[valid error applied].freeze
  MAX_ROWS = 5_000

  def up
    create_imports
    create_rows

    execute File.read(Rails.root.join("db/city_triggers.sql"))
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end

  private

  def create_imports
    create_table :supply_enrollment_imports, id: :uuid do |t|
      t.string :status, null: false, default: "uploaded"
      t.string :file_sha256, null: false, limit: 64
      t.text :file_data
      t.integer :rows_total, null: false, default: 0
      t.integer :rows_valid, null: false, default: 0
      t.jsonb :report, null: false, default: {}
      t.references :uploaded_by_user, type: :uuid, null: false, foreign_key: { to_table: :users }, index: false
      t.references :applied_by_user, type: :uuid, foreign_key: { to_table: :users }, index: false
      t.datetime :applied_at
      t.integer :version, null: false, default: 1
      t.timestamps
    end
    add_index :supply_enrollment_imports, %i[created_at id], name: "idx_supply_enrollment_imports_created"
    add_check_constraint :supply_enrollment_imports, "status::text = ANY (ARRAY[#{quoted(STATUSES)}])", name: "ck_supply_enrollment_imports_status"
    add_check_constraint :supply_enrollment_imports, "file_sha256::text ~ '^[0-9a-f]{64}$'::text", name: "ck_supply_enrollment_imports_sha256"
    add_check_constraint :supply_enrollment_imports, "version >= 1", name: "ck_supply_enrollment_imports_version"
    add_check_constraint :supply_enrollment_imports,
                         "rows_total >= 0 AND rows_total <= #{MAX_ROWS} AND rows_valid >= 0 AND rows_valid <= rows_total",
                         name: "ck_supply_enrollment_imports_rows"
    add_check_constraint :supply_enrollment_imports,
                         "(file_data IS NOT NULL) = (status::text = ANY (ARRAY['uploaded'::text, 'validated'::text]))",
                         name: "ck_supply_enrollment_imports_file"
    add_check_constraint :supply_enrollment_imports,
                         "(applied_at IS NOT NULL) = (status::text = 'applied'::text) AND (applied_by_user_id IS NOT NULL) = (applied_at IS NOT NULL)",
                         name: "ck_supply_enrollment_imports_dates"
  end

  def create_rows
    create_table :supply_enrollment_import_rows, id: :uuid do |t|
      t.references :supply_enrollment_import, type: :uuid, null: false, foreign_key: true, index: false
      t.integer :line, null: false
      t.string :status, null: false
      t.text :error_codes, array: true, null: false, default: []
      t.references :supply_enrollment, type: :uuid, foreign_key: true, index: false
      t.datetime :created_at, null: false
    end
    add_index :supply_enrollment_import_rows, %i[supply_enrollment_import_id line], unique: true, name: "idx_supply_enrollment_import_rows_line"
    add_index :supply_enrollment_import_rows, :supply_enrollment_id, unique: true, where: "supply_enrollment_id IS NOT NULL",
                                                                     name: "idx_supply_enrollment_import_rows_enrollment"
    add_check_constraint :supply_enrollment_import_rows, "line >= 2", name: "ck_supply_enrollment_import_rows_line"
    add_check_constraint :supply_enrollment_import_rows,
                         "status::text = ANY (ARRAY[#{quoted(ROW_STATUSES)}]) AND (status::text = 'error'::text) = (cardinality(error_codes) > 0) AND " \
                         "(status::text = 'applied'::text) = (supply_enrollment_id IS NOT NULL)",
                         name: "ck_supply_enrollment_import_rows_status"
    add_check_constraint :supply_enrollment_import_rows,
                         "array_position(error_codes, NULL::text) IS NULL AND " \
                         "array_to_string(error_codes, ','::text) ~ '^([a-z_]{2,40}(,[a-z_]{2,40})*)?$'::text",
                         name: "ck_supply_enrollment_import_rows_error_codes"
  end

  def quoted(list) = list.map { |value| "'#{value}'::text" }.join(", ")
end
