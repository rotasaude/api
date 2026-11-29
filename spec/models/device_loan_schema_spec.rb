require "rails_helper"
require Rails.root.join("db/city_migrate/20261127900004_add_device_loans.rb").to_s

# Módulo 27 insumos (plano, Task 14; contrato §5; D13; rulings N11): o banco do
# comodato. O serial é único entre os empréstimos ativos; a perda leva o
# boletim (cifrado), a troca o empréstimo novo, e todo fim grava `returned_at`.
# Os CHECKs e os triggers (db/city_triggers.sql) seguram o que o código não
# pode quebrar: nada some, e o empréstimo só sai de `active`, uma vez.
RSpec.describe "Esquema do comodato de aparelhos (módulo 27)", type: :model do
  before { supplies_city! }
  let(:unit) { create_unit("UBS Comodato") }
  let(:patient) { registry_patient! }
  let(:model) { device_model! }

  # Escrita crua que o banco recusa, num savepoint (a recusa não aborta o exemplo).
  def refused(pattern = nil, &block)
    expect { ApplicationRecord.transaction(requires_new: true, &block) }.to raise_error(ActiveRecord::StatementInvalid, pattern)
  end

  def raw(table, column, id)
    connection = ApplicationRecord.connection
    connection.select_value("SELECT #{column} FROM #{table} WHERE id = #{connection.quote(id)}")
  end

  def loan!(serial: "GL-0001") = device_loan!(patient: patient, health_unit: unit, model: model, serial: serial)
  def finish!(loan, **changes) = loan.update!({ returned_at: Time.current, closed_health_unit_id: unit.id, version: loan.version + 1 }.merge(changes))

  describe "empréstimo" do
    it "serial ativo repetido → único; o mesmo serial depois de devolvido passa" do
      first = loan!
      expect { loan! }.to raise_error(ActiveRecord::RecordNotUnique, /idx_device_loans_active_serial/)
      finish!(first, status: "returned")
      expect(loan!).to be_persisted
      expect(DeviceLoan.where(serial_number: "GL-0001").pluck(:status)).to match_array(%w[returned active])
    end

    it "`lost` sem boletim → CHECK; boletim fora da perda → CHECK" do
      row = loan!
      ended = { returned_at: Time.current, closed_health_unit_id: unit.id, version: 2 }
      refused(/ck_device_loans_lost/) { row.update_columns(status: "lost", **ended) }
      refused(/ck_device_loans_lost/) { row.update_columns(status: "returned", police_report_number: "BO-1", **ended) }
      finish!(row.reload, status: "lost", police_report_number: "BO-2026/123")
      expect(row.reload.police_report_number).to eq("BO-2026/123")
    end

    it "N11: `replaced` sem o novo → CHECK; fim sem `returned_at` → CHECK; ativo com `returned_at` → CHECK" do
      row = loan!
      refused(/ck_device_loans_replaced/) { row.update_columns(status: "replaced", returned_at: Time.current, closed_health_unit_id: unit.id, version: 2) }
      refused(/ck_device_loans_returned/) { row.update_columns(status: "returned", closed_health_unit_id: unit.id, version: 2) }
      refused(/ck_device_loans_returned/) do
        DeviceLoan.create!(device_model: model, serial_number: "GL-9", patient: patient, health_unit: unit, term_accepted_at: Time.current,
                           loaned_at: Time.current, returned_at: Time.current, created_by_user: pharmacy_admin!)
      end
      fresh = loan!(serial: "GL-0002")
      finish!(row.reload, status: "replaced", replaced_by_loan_id: fresh.id)
      expect(row.reload).to have_attributes(status: "replaced", replaced_by_loan_id: fresh.id)
    end

    it "Q27: a unidade do ato que encerra só no fim: ativo com ela → CHECK; encerrado sem ela → CHECK; depois do fim não muda" do
      row = loan!
      other = create_unit("UBS Devolução")
      refused(/ck_device_loans_closed/) do
        DeviceLoan.create!(device_model: model, serial_number: "GL-8", patient: patient, health_unit: unit, term_accepted_at: Time.current,
                           loaned_at: Time.current, closed_health_unit_id: other.id, created_by_user: pharmacy_admin!)
      end
      refused(/ck_device_loans_closed/) { row.update_columns(status: "returned", returned_at: Time.current, version: 2) }
      finish!(row.reload, status: "returned", closed_health_unit_id: other.id)
      expect(row.reload).to have_attributes(health_unit_id: unit.id, closed_health_unit_id: other.id)
      refused(/from active to returned, replaced or lost/) { row.update_columns(closed_health_unit_id: unit.id, version: 3) }
    end

    it "voltar de `returned` a `active` → trigger; o fim sem subir a versão → trigger; trocar serial, paciente ou unidade → trigger" do
      row = loan!
      refused(/version must rise by 1/) { row.update_columns(status: "returned", returned_at: Time.current) }
      refused(/only the end of the loan changes/) { row.update_columns(serial_number: "GL-X", version: 2) }
      refused(/only the end of the loan changes/) { row.update_columns(patient_id: registry_patient!.id, version: 2) }
      refused(/only the end of the loan changes/) { row.update_columns(health_unit_id: create_unit("UBS Outra").id, version: 2) }
      refused(/from active to returned, replaced or lost/) { row.update_columns(version: 2) }
      finish!(row.reload, status: "returned")
      refused(/from active to returned, replaced or lost/) { row.update_columns(status: "active", returned_at: nil, version: 3) }
      refused(/from active to returned, replaced or lost/) do
        row.update_columns(status: "lost", police_report_number: "BO-1", version: 3)
      end
    end

    it "DELETE → trigger; TRUNCATE recusado; a re-cifra regrava o boletim e nada mais" do
      row = loan!
      finish!(row, status: "lost", police_report_number: "BO-778")
      refused(/device_loans: DELETE refused/) { row.delete }
      refused(/TRUNCATE refused/) { ApplicationRecord.connection.execute("TRUNCATE device_loans CASCADE") }
      before = raw("device_loans", "police_report_number", row.id)
      expect { CityEncryption.allowing_reencryption { row.reload.encrypt } }.not_to raise_error
      expect(raw("device_loans", "police_report_number", row.id)).not_to eq(before)
      refused(/from active to returned, replaced or lost/) do
        CityEncryption.allowing_reencryption { row.update_columns(police_report_number: "BO-9", status: "returned") }
      end
    end

    it "o boletim é cifrado no banco; inspect, to_s e as_json não o mostram" do
      row = loan!
      finish!(row, status: "lost", police_report_number: "BO-SIGILO-42")
      expect(raw("device_loans", "police_report_number", row.id)).not_to include("BO-SIGILO-42")
      expect([ row.inspect, row.to_s, row.as_json.to_s ].join).not_to include("BO-SIGILO-42")
    end
  end

  describe "modelo de aparelho" do
    it "nome único sem caixa; tipo do catálogo; nome de 3 a 120" do
      device_model!(name: "Accu-Chek Guide")
      expect { device_model!(name: "accu-chek guide") }.to raise_error(ActiveRecord::RecordNotUnique, /idx_device_models_name/)
      refused(/ck_device_models_kind/) { device_model!(kind: "pump") }
      refused(/ck_device_models_name/) { device_model!(name: "AB") }
      expect(device_model!(kind: "cgm_reader")).to be_persisted
    end

    it "UPDATE sem subir a versão → trigger; DELETE → trigger" do
      row = device_model!
      refused(/version must rise by 1/) { row.update_columns(active: false) }
      row.update!(active: false, version: row.version + 1)
      refused(/device_models: DELETE refused/) { row.delete }
      refused(/TRUNCATE refused/) { ApplicationRecord.connection.execute("TRUNCATE device_models CASCADE") }
    end
  end

  it "a migração espelha Supplies::Catalog" do
    expect([ AddDeviceLoans::DEVICE_KINDS, AddDeviceLoans::LOAN_STATUSES ]).to eq([ Supplies::Catalog::DEVICE_KINDS, Supplies::Catalog::LOAN_STATUSES ])
  end

  it "CITY_KEYED_TARGETS leva o boletim de ocorrência" do
    expect(CityEncryption::CITY_KEYED_TARGETS).to include([ DeviceLoan, :police_report_number ])
  end
end
