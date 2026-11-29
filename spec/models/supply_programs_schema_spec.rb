require "rails_helper"
require Rails.root.join("db/city_migrate/20261127900002_add_supply_programs.rb").to_s

# Módulo 27 insumos (plano, Task 7; contrato §3, §4 e §6; Q7, Q8; pré-voo A5,
# A10, A11, A16, N12): o banco dos programas. Regras de cota só de acréscimo,
# inscrição com eventos e activated_at, dispensação por inscrição com quem
# retira, item de insumo com o grupo e a exceção, ponto de estomia e a fonte
# `supply` do faturamento. Os CHECKs e os triggers (db/city_triggers.sql)
# seguram o que o código não pode quebrar.
RSpec.describe "Esquema dos programas de insumos (módulo 27)", type: :model do
  before { supplies_city! }
  let(:keeper) { pharmacy_admin! }
  let(:location) { unit_location! }
  let(:patient) { registry_patient! }
  let(:strip) { supply_item!(group: "glucose_strip") }
  let(:strip_lot) { supply_lot!(location, item: strip) }
  let(:quotas) { [ { "rule_id" => nil, "group" => "glucose_strip", "quantity" => 100, "period_days" => 30 } ] }
  let(:enrollment) { supply_enrollment!(patient: patient, program: "diabetes", quotas: quotas) }

  # Escrita crua que o banco recusa, num savepoint (a recusa não aborta o exemplo).
  def refused(pattern = nil, &block)
    expect { ApplicationRecord.transaction(requires_new: true, &block) }.to raise_error(ActiveRecord::StatementInvalid, pattern)
  end

  def raw(table, column, id)
    connection = ApplicationRecord.connection
    connection.select_value("SELECT #{column} FROM #{table} WHERE id = #{connection.quote(id)}")
  end

  def supply_dispensation!(enrollment, **over)
    Dispensation.create!({ stock_location: location, patient: enrollment.patient, supply_enrollment: enrollment, dispensed_by_user: keeper,
                           dispensed_by_role: "pharmacist", dispensed_at: Time.current }.merge(over))
  end

  def supply_line(dispensation, **over)
    { dispensation: dispensation, stock_lot: strip_lot, supply_catalog_item_id: strip.id, supply_group: "glucose_strip", quantity: 10 }
      .merge(over)
  end

  def rule_attrs(**over)
    { program: "diabetes", position: 1, group: "glucose_strip", kind: "fixed", quantity: 50, period_days: 30, version: 1,
      created_by_user: keeper }.merge(over)
  end

  describe "inscrição" do
    it "duas inscrições active do mesmo paciente e programa → único; uma inactive e uma active passam" do
      first = enrollment
      expect { supply_enrollment!(patient: patient, program: "diabetes", quotas: quotas) }
        .to raise_error(ActiveRecord::RecordNotUnique, /idx_supply_enrollments_one_active/)
      first.update!(status: "inactive", version: first.version + 1)
      expect(supply_enrollment!(patient: patient, program: "diabetes", quotas: quotas)).to be_persisted
      expect(supply_enrollment!(patient: patient, program: "ostomy", quotas: [])).to be_persisted
    end

    it "closed voltando a active → trigger; closed_in_consultation_id só no encerramento" do
      consultation = pharmacy_consultation!
      row = supply_enrollment!(patient: consultation.patient, program: "diabetes", quotas: quotas)
      refused(/ck_supply_enrollments_closed/) { row.update_columns(closed_in_consultation_id: consultation.id, version: 2) }
      row.reload.update!(status: "closed", closed_in_consultation_id: consultation.id, version: 2)
      refused(/closed enrollment never changes/) { row.update_columns(status: "active", version: 3) }
      refused(/closed enrollment never changes/) { row.reload.update_columns(closed_in_consultation_id: nil, version: 3) }
      expect(row.reload.status).to eq("closed")
    end

    it "trocar o paciente, o programa, a origem ou quem abriu → trigger" do
      row = enrollment
      other = registry_patient!
      refused(/never change/) { row.update_columns(patient_id: other.id, version: row.version + 1) }
      refused(/never change/) { row.update_columns(program: "ostomy", version: row.version + 1) }
      refused(/never change/) { row.update_columns(origin: "external_report", external_report: { "a" => 1 }.to_json, version: row.version + 1) }
      refused(/never change/) { row.update_columns(opened_by_user_id: staff_with("x-#{SecureRandom.hex(2)}@cidade.gov.br").id, version: row.version + 1) }
    end

    it "A16: UPDATE de status sem subir a version → recusado; só last_withdrawal_at sem subir → passa; re-cifra → passa" do
      row = enrollment
      refused(/version must rise by 1/) { row.update_columns(status: "inactive") }
      refused(/version must rise by 1/) { row.reload.update_columns(status: "inactive", version: 3) }
      expect { row.reload.update!(last_withdrawal_at: Time.current) }.not_to raise_error
      expect(row.reload.version).to eq(1)
      before = raw("supply_enrollments", "cid10", row.id)
      expect { CityEncryption.allowing_reencryption { row.encrypt } }.not_to raise_error
      expect(raw("supply_enrollments", "cid10", row.id)).not_to eq(before)
      expect(row.reload.version).to eq(1)
      refused(/version must rise by 1/) { CityEncryption.allowing_reencryption { row.update_columns(cid10: "E10", status: "inactive") } }
      expect { row.reload.update!(status: "inactive", version: 2) }.not_to raise_error
    end

    it "origem consulta sem consulta e laudo externo sem laudo → CHECK" do
      expect { supply_enrollment!(patient: patient, program: "diabetes", quotas: quotas, origin: "consultation") }
        .to raise_error(ActiveRecord::StatementInvalid, /ck_supply_enrollments_origin/)
      expect { supply_enrollment!(patient: patient, program: "diabetes", quotas: quotas, origin: "external_report") }
        .to raise_error(ActiveRecord::StatementInvalid, /ck_supply_enrollments_origin/)
      report = { "professional_name" => "Dra. Beltrana", "council" => "CRM", "council_state" => "PR", "council_number" => "12345",
                 "issued_on" => Time.zone.today.iso8601 }
      row = supply_enrollment!(patient: patient, program: "diabetes", quotas: quotas, origin: "external_report", external_report: report)
      expect(row.reload.external_report).to eq(report)
    end

    it "o CID decifrado volta; o texto no banco não contém o CID nem o perfil; inspect e as_json não os mostram" do
      row = supply_enrollment!(patient: patient, program: "diabetes", quotas: quotas, cid10: "E119",
                               profile: { "insulin_type" => "nph", "applications_per_day" => 2, "measurements_per_day" => 4 },
                               override_reason: "Hipoglicemias noturnas frequentes")
      reloaded = SupplyEnrollment.find(row.id)
      expect(reloaded.cid10).to eq("E119")
      expect(reloaded.profile).to eq("insulin_type" => "nph", "applications_per_day" => 2, "measurements_per_day" => 4)
      expect(reloaded.quotas).to eq(quotas)
      expect(raw("supply_enrollments", "cid10", row.id)).not_to include("E119")
      expect(raw("supply_enrollments", "profile", row.id)).not_to include("nph")
      expect(raw("supply_enrollments", "profile", row.id)).not_to include("measurements_per_day")
      expect(raw("supply_enrollments", "override_reason", row.id)).not_to include("Hipoglicemias")
      [ reloaded.inspect, reloaded.to_s, reloaded.as_json.to_s ].each do |text|
        expect(text).not_to include("E119")
        expect(text).not_to include("nph")
        expect(text).not_to include("Hipoglicemias")
      end
      # Task 7 m1: o programa (diabetes ou estomia) também é dado de saúde: só o id.
      expect([ reloaded.inspect, reloaded.to_s, reloaded.pretty_inspect.chomp ]).to all(eq("#<SupplyEnrollment id=#{row.id}>"))
    end

    it "DELETE de inscrição, evento ou regra → trigger; o evento nunca muda; TRUNCATE recusado" do
      row = enrollment
      event = SupplyEnrollmentEvent.create!(supply_enrollment: row, kind: "opened", origin: "import", user: keeper, at: Time.current)
      rule = SupplyQuotaRule.create!(rule_attrs)
      refused(/supply_enrollments: DELETE refused/) { row.delete }
      refused(/append-only: DELETE refused/) { event.delete }
      refused(/append-only: UPDATE refused/) { event.update_columns(kind: "renewed") }
      refused(/supply_quota_rules: DELETE refused/) { rule.delete }
      %w[supply_enrollments supply_enrollment_events supply_quota_rules].each do |table|
        refused(/TRUNCATE refused/) { ApplicationRecord.connection.execute("TRUNCATE #{table} CASCADE") }
      end
    end

    it "evento: tipo e origem do catálogo; a origem consulta anda com a consulta" do
      row = enrollment
      expect { SupplyEnrollmentEvent.create!(supply_enrollment: row, kind: "paused", at: Time.current) }
        .to raise_error(ActiveRecord::StatementInvalid, /ck_supply_enrollment_events_domains/)
      expect { SupplyEnrollmentEvent.create!(supply_enrollment: row, kind: "renewed", origin: "consultation", at: Time.current) }
        .to raise_error(ActiveRecord::StatementInvalid, /ck_supply_enrollment_events_domains/)
      expect(SupplyEnrollmentEvent.create!(supply_enrollment: row, kind: "inactivated", at: Time.current)).to be_persisted
    end
  end

  describe "regras de cota" do
    it "regra fixed com factor_field → CHECK; per_prescription com quantity → CHECK; faixas do Valor 2" do
      expect { SupplyQuotaRule.create!(rule_attrs(factor_field: "measurements_per_day")) }
        .to raise_error(ActiveRecord::StatementInvalid, /ck_supply_quota_rules_kind/)
      expect { SupplyQuotaRule.create!(rule_attrs(cap: 100)) }.to raise_error(ActiveRecord::StatementInvalid, /ck_supply_quota_rules_kind/)
      expect { SupplyQuotaRule.create!(rule_attrs(kind: "per_prescription", factor_field: "measurements_per_day")) }
        .to raise_error(ActiveRecord::StatementInvalid, /ck_supply_quota_rules_kind/)
      expect { SupplyQuotaRule.create!(rule_attrs(kind: "per_prescription", quantity: nil)) }
        .to raise_error(ActiveRecord::StatementInvalid, /ck_supply_quota_rules_kind/)
      expect { SupplyQuotaRule.create!(rule_attrs(quantity: 10_000)) }.to raise_error(ActiveRecord::StatementInvalid, /ck_supply_quota_rules_ranges/)
      expect { SupplyQuotaRule.create!(rule_attrs(period_days: 366)) }.to raise_error(ActiveRecord::StatementInvalid, /ck_supply_quota_rules_ranges/)
      expect { SupplyQuotaRule.create!(rule_attrs(group: "ostomy_bag")) }.to raise_error(ActiveRecord::StatementInvalid, /ck_supply_quota_rules_program/)
      expect(SupplyQuotaRule.create!(rule_attrs(kind: "per_prescription", quantity: nil, factor_field: "measurements_per_day", cap: 100,
                                                profile_match: { "insulin_type" => %w[nph regular] }))).to be_persisted
    end

    it "só replaced_at e quem trocou, de NULL a valor, uma vez" do
      rule = SupplyQuotaRule.create!(rule_attrs)
      refused(/only replaced_at and replaced_by_user_id change/) { rule.update_columns(quantity: 60) }
      refused(/ck_supply_quota_rules_replaced/) { rule.reload.update_columns(replaced_at: Time.current) }
      rule.reload.update!(replaced_at: Time.current, replaced_by_user: keeper)
      refused(/replaced once/) { rule.update_columns(replaced_at: Time.current + 1.minute) }
    end
  end

  describe "dispensação por inscrição" do
    it "dispensação com receita e inscrição → CHECK" do
      external = ExternalPrescription.create!(patient: patient, stock_location: location, prescriber_name: "Dra. Beltrana", council: "CRM",
                                              council_state: "PR", council_number: "12345", issued_on: Date.current, recorded_by_user: keeper)
      expect { supply_dispensation!(enrollment, external_prescription: external) }
        .to raise_error(ActiveRecord::StatementInvalid, /ck_dispensations_prescription/)
      expect(supply_dispensation!(enrollment)).to be_persisted
    end

    it "coletor só com nome → CHECK; coletor sem inscrição → CHECK; o coletor é cifrado" do
      expect { supply_dispensation!(enrollment, collector_name: "Rita Ribeiro") }
        .to raise_error(ActiveRecord::StatementInvalid, /ck_dispensations_collector/)
      external = ExternalPrescription.create!(patient: patient, stock_location: location, prescriber_name: "Dra. Beltrana", council: "CRM",
                                              council_state: "PR", council_number: "12345", issued_on: Date.current, recorded_by_user: keeper)
      expect { supply_dispensation!(enrollment, supply_enrollment: nil, external_prescription: external, collector_name: "Rita Ribeiro", collector_document: "12.345.678-9") }
        .to raise_error(ActiveRecord::StatementInvalid, /ck_dispensations_collector/)
      row = supply_dispensation!(enrollment, collector_name: "Rita Ribeiro", collector_document: "12.345.678-9")
      expect(Dispensation.find(row.id).collector_name).to eq("Rita Ribeiro")
      expect(raw("dispensations", "collector_name", row.id)).not_to include("Rita")
      expect(raw("dispensations", "collector_document", row.id)).not_to include("12.345")
      expect([ row.inspect, row.as_json.to_s ]).to all(satisfy { |text| !text.include?("Rita") })
    end

    it "item de insumo sem item de receita passa, com o grupo; item com as duas chaves → CHECK" do
      dispensation = supply_dispensation!(enrollment)
      expect(DispensationItem.create!(supply_line(dispensation))).to be_persisted
      expect { DispensationItem.create!(supply_line(dispensation, supply_group: nil)) }
        .to raise_error(ActiveRecord::StatementInvalid, /ck_dispensation_items_supply_group/)
      # O guarda do lote (BEFORE INSERT) recusa antes do CHECK; sem ele, o CHECK segura sozinho.
      refused(/differs from the lot/) { DispensationItem.create!(supply_line(dispensation, catalog_item_id: losartana.id)) }
      refused(/ck_dispensation_items_item/) do
        ApplicationRecord.connection.execute("ALTER TABLE dispensation_items DISABLE TRIGGER dispensation_items_lot_item")
        DispensationItem.create!(supply_line(dispensation, catalog_item_id: losartana.id))
      end
    end

    it "N12: item de insumo com item de receita → CHECK" do
      external = ExternalPrescription.create!(patient: patient, stock_location: location, prescriber_name: "Dra. Beltrana", council: "CRM",
                                              council_state: "PR", council_number: "12345", issued_on: Date.current, recorded_by_user: keeper)
      item = ExternalPrescriptionItem.create!(external_prescription: external, position: 1, catalog_item_id: losartana.id, catmat_code: 268_856,
                                              quantity: 30, quantity_unit: "comprimido", dosage_instructions: "1 comprimido ao dia")
      dispensation = supply_dispensation!(enrollment)
      expect { DispensationItem.create!(supply_line(dispensation, external_prescription_item: item)) }
        .to raise_error(ActiveRecord::StatementInvalid, /ck_dispensation_items_source/)
    end

    it "A5: item com supply_catalog_item_id divergente do lote → recusado; insumo fora da inscrição → recusado" do
      dispensation = supply_dispensation!(enrollment)
      lancet = supply_item!(group: "lancet")
      expect { DispensationItem.create!(supply_line(dispensation, supply_catalog_item_id: lancet.id, supply_group: "lancet")) }
        .to raise_error(ActiveRecord::StatementInvalid, /supply_catalog_item_id differs from the lot/)
      external = ExternalPrescription.create!(patient: patient, stock_location: location, prescriber_name: "Dra. Beltrana", council: "CRM",
                                              council_state: "PR", council_number: "12345", issued_on: Date.current, recorded_by_user: keeper)
      by_prescription = Dispensation.create!(stock_location: location, patient: patient, external_prescription: external, dispensed_by_user: keeper,
                                             dispensed_by_role: "pharmacist", dispensed_at: Time.current)
      refused(/supply line belongs only to an enrollment dispensation/) { DispensationItem.create!(supply_line(by_prescription)) }
    end

    it "exceção sem quem liberou → CHECK; com quem liberou passa e o motivo é cifrado" do
      dispensation = supply_dispensation!(enrollment)
      expect { DispensationItem.create!(supply_line(dispensation, quota_override_reason: "Viagem de 60 dias")) }
        .to raise_error(ActiveRecord::StatementInvalid, /ck_dispensation_items_override/)
      line = DispensationItem.create!(supply_line(dispensation, quota_override_reason: "Viagem de 60 dias", override_by_user: keeper))
      expect(DispensationItem.find(line.id).quota_override_reason).to eq("Viagem de 60 dias")
      expect(raw("dispensation_items", "quota_override_reason", line.id)).not_to include("Viagem")
      expect([ line.inspect, line.as_json.to_s ]).to all(satisfy { |text| !text.include?("Viagem") })
    end

    it "A10: a re-cifra regrava o coletor e o motivo da exceção; o resto segue recusado" do
      dispensation = supply_dispensation!(enrollment, collector_name: "Rita Ribeiro", collector_document: "12.345.678-9")
      line = DispensationItem.create!(supply_line(dispensation, quota_override_reason: "Viagem de 60 dias", override_by_user: keeper))
      expect { CityEncryption.allowing_reencryption { [ dispensation, line ].each(&:encrypt) } }.not_to raise_error
      expect([ dispensation.reload.collector_name, dispensation.collector_document, line.reload.quota_override_reason ])
        .to eq([ "Rita Ribeiro", "12.345.678-9", "Viagem de 60 dias" ])
      refused(/append-only: UPDATE refused/) { CityEncryption.allowing_reencryption { line.update_columns(quota_override_reason: "x", quantity: 2) } }
      refused(/append-only: UPDATE refused/) { line.reload.update_columns(quantity: 2) }
      refused(/append-only: DELETE refused/) { line.delete }
    end
  end

  describe "ponto de estomia" do
    it "UBS com ostomy_service → CHECK; responsável sem o serviço → CHECK" do
      ubs = create_unit("UBS Estomia #{SecureRandom.hex(2)}")
      refused(/ck_health_units_ostomy/) { ubs.update_columns(ostomy_service: true) }
      responsible = screener!(ubs, cbo: "223505").professional
      point = create_unit("Policlínica #{SecureRandom.hex(2)}", kind: "other")
      refused(/ck_health_units_ostomy/) { point.update_columns(ostomy_responsible_professional_id: responsible.id) }
      expect(ostomy_unit!(responsible: responsible)).to have_attributes(ostomy_service: true, ostomy_responsible_professional_id: responsible.id)
      expect(HealthUnit.new(name: "UBS X", kind: "ubs", ostomy_service: true)).not_to be_valid
    end
  end

  describe "fonte supply do faturamento" do
    it "procedimento supply sem item → CHECK; com o item passa, uma vez; o item fora da fonte supply → CHECK" do
      unit = ostomy_unit!(responsible: screener!(create_unit("UBS Resp #{SecureRandom.hex(2)}")).professional)
      professional = screener!(unit, cbo: "223505")
      expect { raw_procedure!(unit: unit, patient: patient, professional: professional, source: "supply") }
        .to raise_error(ActiveRecord::StatementInvalid, /ck_performed_procedures_source_ref/)
      line = DispensationItem.create!(supply_line(supply_dispensation!(enrollment)))
      expect { raw_procedure!(unit: unit, patient: patient, professional: professional, dispensation_item: line) }
        .to raise_error(ActiveRecord::StatementInvalid, /ck_performed_procedures_source_ref/)
      procedure = raw_procedure!(unit: unit, patient: patient, professional: professional, source: "supply", dispensation_item: line)
      expect(Billing::Json.procedure(procedure)[:source_ref]).to eq(type: "dispensation_item", id: line.id)
      expect { raw_procedure!(unit: unit, patient: patient, professional: professional, source: "supply", dispensation_item: line) }
        .to raise_error(ActiveRecord::RecordNotUnique, /idx_performed_procedures_dispensation_item/)
      refused(/clinical content is immutable/) { procedure.update_columns(dispensation_item_id: nil, source: "manual") }
    end
  end

  # A migração espelha as listas do código (não lê a aplicação): o banco e o
  # código nascem iguais (pré-voo A11 para as fontes do faturamento).
  it "a migração espelha Supplies::Catalog, SupplyQuotaRule e PerformedProcedure" do
    catalog = Supplies::Catalog
    expect([ AddSupplyPrograms::PROGRAMS, AddSupplyPrograms::PROGRAM_GROUPS, AddSupplyPrograms::GROUPS, AddSupplyPrograms::QUOTA_QUANTITY,
             AddSupplyPrograms::PERIOD_RANGE, AddSupplyPrograms::MAX_RULES, AddSupplyPrograms::ENROLLMENT_STATUSES, AddSupplyPrograms::ORIGINS,
             AddSupplyPrograms::EVENT_KINDS ])
      .to eq([ catalog::PROGRAMS, catalog::PROGRAM_GROUPS, catalog::GROUPS, catalog::QUOTA_QUANTITY, catalog::PERIOD_RANGE, catalog::MAX_RULES,
               catalog::ENROLLMENT_STATUSES, catalog::ORIGINS, catalog::EVENT_KINDS ])
    expect([ AddSupplyPrograms::RULE_KINDS, AddSupplyPrograms::FACTOR_FIELDS ]).to eq([ SupplyQuotaRule::KINDS, SupplyQuotaRule::FACTOR_FIELDS ])
    expect([ AddSupplyPrograms::SOURCES, AddSupplyPrograms::INSTRUMENTS, AddSupplyPrograms::CHARACTERS ])
      .to eq([ PerformedProcedure::SOURCES, PerformedProcedure::INSTRUMENTS, PerformedProcedure::CHARACTERS ])
    expect(PerformedProcedure::SOURCES.last).to eq("supply")
  end

  it "CITY_KEYED_TARGETS leva as 7 colunas cifradas novas" do
    expect(CityEncryption::CITY_KEYED_TARGETS).to include(
      [ SupplyEnrollment, :cid10 ], [ SupplyEnrollment, :profile ], [ SupplyEnrollment, :override_reason ], [ SupplyEnrollment, :external_report ],
      [ Dispensation, :collector_name ], [ Dispensation, :collector_document ], [ DispensationItem, :quota_override_reason ]
    )
  end
end
