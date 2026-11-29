require "rails_helper"
require Rails.root.join("db/city_migrate/20261127900005_add_supply_enrollment_imports.rb").to_s

# Módulo 27 insumos, Task 16 (D14; Q12): a importação dos pacientes atuais e as
# linhas conferidas. Nada some; a situação só anda para a frente (uploaded →
# validated → applied | discarded), sempre com version + 1; o arquivo cifrado
# só vira NULL (no applied e no discarded). A linha não guarda o lido: só a
# situação, os códigos e a inscrição que gerou.
RSpec.describe "Esquema da importação dos pacientes dos programas (módulo 27)", type: :model do
  before { supplies_city! }
  let(:user) { pharmacy_admin! }

  def import!(**over)
    SupplyEnrollmentImport.create!({ file_sha256: "a" * 64, file_data: "programa;cpf\n", uploaded_by_user: user }.merge(over))
  end

  def validated!(import = import!)
    import.update_columns(status: "validated", rows_total: 1, rows_valid: 1, report: { "rows_valid" => 1 }, version: 2)
    import
  end

  def row!(import, **over)
    SupplyEnrollmentImportRow.create!({ supply_enrollment_import: import, line: 2, status: "valid", error_codes: [] }.merge(over))
  end

  def refused(pattern = nil, &block)
    expect { ApplicationRecord.transaction(requires_new: true, &block) }.to raise_error(ActiveRecord::StatementInvalid, pattern)
  end

  it "a migração espelha os catálogos do código; irreversível" do
    expect([ AddSupplyEnrollmentImports::STATUSES, AddSupplyEnrollmentImports::ROW_STATUSES, AddSupplyEnrollmentImports::MAX_ROWS ])
      .to eq([ SupplyEnrollmentImport::STATUSES, SupplyEnrollmentImportRow::STATUSES, SupplyEnrollmentImports::Reader::MAX_ROWS ])
    expect { AddSupplyEnrollmentImports.new.down }.to raise_error(ActiveRecord::IrreversibleMigration)
    expect(SupplyEnrollmentImportRow.column_names).to match_array(%w[id supply_enrollment_import_id line status error_codes supply_enrollment_id created_at])
  end

  it "nasce uploaded na versão 1; anda validated → applied com version + 1; o arquivo só vira NULL no fim" do
    expect(import!.reload).to have_attributes(status: "uploaded", version: 1)
    refused(/supply_enrollment_imports/) { import!(status: "validated") }

    import = validated!
    refused(/version/) { import.update_columns(status: "applied", file_data: nil, applied_at: Time.current, applied_by_user_id: user.id) }
    refused(/file_data/) { import.update_columns(file_data: nil, version: 3) }
    import.update_columns(status: "applied", file_data: nil, applied_at: Time.current, applied_by_user_id: user.id, rows_valid: 1, version: 3)
    refused(/supply_enrollment_imports/) { import.update_columns(status: "validated", version: 4) }
    refused(/supply_enrollment_imports/) { import.update_columns(status: "discarded", version: 4) }
    refused(/file_data/) { import.update_columns(status: "applied", file_data: "de volta", version: 4) }
  end

  it "validated → discarded; descartada não volta; DELETE → trigger" do
    import = validated!
    refused(/supply_enrollment_imports/) { import.update_columns(status: "discarded", rows_total: 3, file_data: nil, version: 3) }
    import.update_columns(status: "discarded", file_data: nil, version: 3)
    refused(/supply_enrollment_imports/) { import.update_columns(status: "applied", applied_at: Time.current, applied_by_user_id: user.id, version: 4) }
    refused(/supply_enrollment_imports: DELETE/) { import.delete }
  end

  it "a re-cifra regrava só o arquivo, sem versão" do
    import = validated!
    CityEncryption.allowing_reencryption { import.encrypt }
    expect(import.reload).to have_attributes(file_data: "programa;cpf\n", version: 2)
  end

  describe "supply_enrollment_import_rows" do
    let(:enrollment) { supply_enrollment!(patient: registry_patient!, program: "ostomy", quotas: []) }

    it "válida vira erro ou aplicada (com a inscrição, uma vez); erro e aplicada não mudam; DELETE → trigger" do
      import = validated!
      row = row!(import)
      row.update_columns(status: "applied", supply_enrollment_id: enrollment.id)
      refused(/supply_enrollment_import_rows/) { row.update_columns(status: "error", error_codes: [ "enrollment_exists" ], supply_enrollment_id: nil) }
      refused(/supply_enrollment_import_rows/) { row.update_columns(line: 9) }

      other = row!(import, line: 3)
      other.update_columns(status: "error", error_codes: [ "enrollment_exists" ])
      refused(/supply_enrollment_import_rows/) { other.update_columns(status: "valid", error_codes: []) }
      refused(/supply_enrollment_import_rows: DELETE/) { other.delete }
    end

    # Q30: a retenção de 7 dias apaga as linhas da importação descartada.
    it "DELETE das linhas só na importação descartada sem linha aplicada; TRUNCATE sempre recusado" do
      kept = validated!
      refused(/supply_enrollment_import_rows: DELETE/) { row!(kept).delete }

      partial = validated!
      applied = row!(partial)
      applied.update_columns(status: "applied", supply_enrollment_id: enrollment.id)
      pending = row!(partial, line: 3)
      partial.update_columns(status: "discarded", file_data: nil, version: 3)
      refused(/supply_enrollment_import_rows: DELETE/) { pending.delete }

      discarded = validated!
      gone = row!(discarded)
      row!(discarded, line: 3, status: "error", error_codes: [ "unit_unknown" ])
      discarded.update_columns(status: "discarded", file_data: nil, version: 3)
      expect(SupplyEnrollmentImportRow.where(supply_enrollment_import_id: discarded.id).delete_all).to eq(2)
      expect(SupplyEnrollmentImportRow.exists?(gone.id)).to be(false)
      refused(/append|TRUNCATE|truncate/i) { ApplicationRecord.connection.execute("TRUNCATE supply_enrollment_import_rows") }
    end

    it "erro sem código, código fora do formato, aplicada sem inscrição → CHECK" do
      import = validated!
      refused(/ck_supply_enrollment_import_rows_status/) { row!(import, status: "error", error_codes: []) }
      refused(/ck_supply_enrollment_import_rows_error_codes/) { row!(import, status: "error", error_codes: [ "Not Found" ]) }
      refused(/ck_supply_enrollment_import_rows_status/) { row!(import, status: "applied") }
      refused(/ck_supply_enrollment_import_rows_status/) { row!(import, supply_enrollment_id: enrollment.id) }
    end

    # A trava de formato dos códigos não pode recusar o que o Validator emite
    # (invalid_cid10 trazia dígito e a 20261127900005 só aceitava [a-z_]).
    it "todo código do Validator::CODES passa na trava de formato, sozinho e junto dos demais" do
      import = validated!
      SupplyEnrollmentImports::Validator::CODES.each_with_index do |code, index|
        expect(row!(import, line: index + 2, status: "error", error_codes: [ code ])).to be_persisted
      end
      all = row!(import, line: 40, status: "error", error_codes: SupplyEnrollmentImports::Validator::CODES)
      expect(all.reload.error_codes).to eq(SupplyEnrollmentImports::Validator::CODES)
    end

    it "a trava continua recusando maiúscula, espaço, vírgula embutida e código curto" do
      import = validated!
      [ "Not Found", "A1", "a,b", "UPPER9", "x" * 41 ].each_with_index do |bad, index|
        refused(/ck_supply_enrollment_import_rows_error_codes/) { row!(import, line: index + 2, status: "error", error_codes: [ bad ]) }
      end
    end
  end
end
