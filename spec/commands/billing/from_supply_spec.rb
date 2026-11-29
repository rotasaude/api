require "rails_helper"

# Módulo 27 insumos, Task 13 (contrato §6; D11, D12; rulings Q14/Q25): a bolsa
# de estomia entregue no ponto de estomia vira uma linha BPA-I (source
# `supply`), uma por item dispensado: o paciente da inscrição (CNS), o CID da
# inscrição, o profissional responsável do ponto (CBO do vínculo nele), a
# unidade do local como estabelecimento, o dia local da entrega, a quantidade
# inteira e caráter eletivo. O código precisa existir como BPA-I na release da
# competência (a do mês ou a última ativa anterior); senão o item é pulado.
# Idempotente por `dispensation_item_id`.
RSpec.describe Billing::FromSupply, type: :model do
  include ActiveSupport::Testing::TimeHelpers

  def now = Time.zone.local(2026, 11, 20, 10)
  around { |example| travel_to(now) { example.run } }

  def bag_code = "0701050020"

  let!(:city) { supplies_city! }
  let(:point) { HealthUnit.create!(name: "Ambulatório de Estomia #{SecureRandom.hex(2)}", kind: "other", cnes: billing_cnes, ostomy_service: true) }
  let!(:farmacia) { unit_location!(point) }
  let(:pharmacist) { pharmacy_staff!(farmacia, "pharmacist") }
  let!(:nurse) { screener!(point, cbo: "223505").tap { |user| point.update!(ostomy_responsible_professional: user.professional) } }
  let(:patient) { pharmacy_consultation!.patient.tap { |found| found.update!(cns: Professionals::Cns.generate(found.id)) } }
  let(:bag) { supply_item!(group: "ostomy_bag", sigtap_code: bag_code) }
  let(:lancet) { supply_item!(group: "lancet") }
  let(:quotas) do
    [ { "rule_id" => nil, "group" => "ostomy_bag", "quantity" => 90, "period_days" => 30 },
      { "rule_id" => nil, "group" => "lancet", "quantity" => 90, "period_days" => 30 } ]
  end
  let(:enrollment) { supply_enrollment!(patient: patient, program: "ostomy", quotas: quotas) }
  let!(:bag_lot) { supply_lot!(farmacia, item: bag, quantity: "200") }
  let!(:lancet_lot) { supply_lot!(farmacia, item: lancet, quantity: "200") }

  def bag_sigtap!(competence, instruments: %w[02])
    release = TerminologyRelease.create!(kind: "sigtap", version: competence, source_sha256: "f" * 64, imported_by: "rspec",
                                         imported_at: Time.current, status: "importing")
    SigtapProcedure.create!(release: release, code: bag_code, name: "EQUIPAMENTO COLETOR PARA ESTOMIA", max_quantity: 60)
    instruments.each { |reg| SigtapProcedureInstrument.create!(release: release, procedure_code: bag_code, instrument_code: reg, instrument_name: "BPA #{reg}") }
    release.update!(status: "active", activated_at: Time.current)
  end

  def line(item, lot, quantity) = { "supply_catalog_item_id" => item.id, "lot_id" => lot.id, "quantity" => quantity }

  def deliver(lines, billing: true, at: now)
    catalog = SupplyCatalogItem.where(id: lines.map { |row| row["supply_catalog_item_id"] }).index_by(&:id)
    result = Pharmacy::DispenseSupplies.call(location: farmacia, enrollment: enrollment, items: lines, collector: nil, override: nil, by: pharmacist,
                                             role: "pharmacist", catalog: catalog, billing: billing, now: at)
    raise "entrega recusada: #{result.reason}" if result.failure?

    result.payload.fetch(:dispensation)
  end

  it "a bolsa vira uma linha `supply` BPA-I com CNS, CID da inscrição, CBO do responsável e a unidade; a lanceta não vira linha" do
    bag_sigtap!("202611")
    dispensation = deliver([ line(bag, bag_lot, "20"), line(lancet, lancet_lot, "10") ])
    item = dispensation.items.find_by!(supply_group: "ostomy_bag")

    expect(described_class.call(dispensation)).to eq(created: 1)
    row = PerformedProcedure.where(source: "supply").sole
    expect(row).to have_attributes(dispensation_item_id: item.id, patient_id: patient.id, health_unit_id: point.id, exam_provider_id: nil,
                                   professional_user_id: nurse.id, cbo_code: "223505", sigtap_code: bag_code, quantity: 20,
                                   performed_on: now.to_date, cid10: "Z933", character: "elective", recorded_by_user_id: nil,
                                   instrument: "bpa_i", sigtap_competence: "202611")
    expect(row.blocking_reasons).not_to include("missing_patient_id", "missing_professional_cns", "not_bpa_instrument")
    expect(row.billing_period).to have_attributes(health_unit_id: point.id, competence: "202611")
    expect(PerformedProcedure.where(dispensation_item_id: dispensation.items.find_by!(supply_group: "lancet").id)).not_to exist
    expect(DomainEvent.where(name: "performed_procedure.recorded").sole.payload)
      .to eq("performed_procedure_id" => row.id, "source" => "supply", "billable" => row.billable)
  end

  it "reprocessar não duplica" do
    bag_sigtap!("202611")
    dispensation = deliver([ line(bag, bag_lot, "20"), line(bag, bag_lot, "5") ])
    expect(described_class.call(dispensation)).to eq(created: 2)
    expect(described_class.call(dispensation)).to eq(created: 0)
    expect(PerformedProcedure.where(source: "supply").pluck(:quantity)).to contain_exactly(20, 5)
  end

  it "sem responsável no ponto → ResponsibleMissing só com ids, nada gravado" do
    bag_sigtap!("202611")
    dispensation = deliver([ line(bag, bag_lot, "20") ])
    point.update!(ostomy_responsible_professional: nil)
    expect { described_class.call(dispensation) }
      .to raise_error(described_class::ResponsibleMissing, "ostomy_responsible_missing dispensation_id=#{dispensation.id}")
    expect(PerformedProcedure.where(source: "supply")).to be_empty
  end

  # Q25: a release do mês anterior vale para a competência sem release.
  it "sem a release do mês, usa a última ativa anterior; código que não é BPA-I nela é pulado sem erro" do
    bag_sigtap!("202610")
    dispensation = deliver([ line(bag, bag_lot, "20") ])
    expect(described_class.call(dispensation)).to eq(created: 1)
    expect(PerformedProcedure.where(source: "supply").sole).to have_attributes(sigtap_competence: "202610", performed_on: now.to_date)
  end

  it "código sem o instrumento BPA-I, ou sem release nenhuma: o item é pulado (a entrega sem faturamento passou)" do
    dispensation = deliver([ line(bag, bag_lot, "20") ], billing: false)
    expect(described_class.call(dispensation)).to eq(created: 0)
    bag_sigtap!("202611", instruments: %w[01])
    expect(described_class.call(dispensation)).to eq(created: 0)
    expect(PerformedProcedure.where(source: "supply")).to be_empty
  end

  it "`performed_on` é o dia local da entrega (23h30 do dia 30 já é dezembro em UTC)" do
    bag_sigtap!("202611")
    late = Time.zone.local(2026, 11, 30, 23, 30)
    travel_to(late)
    dispensation = deliver([ line(bag, bag_lot, "20") ], at: late)
    travel_to(late + 1.hour)
    expect(described_class.call(dispensation)).to eq(created: 1)
    expect(PerformedProcedure.where(source: "supply").sole).to have_attributes(performed_on: Date.new(2026, 11, 30), sigtap_competence: "202611")
  end

  it "erro do banco no INSERT vira InsertFailed só com o id do item, sem a causa (que traz CID e paciente)" do
    bag_sigtap!("202611")
    dispensation = deliver([ line(bag, bag_lot, "20") ])
    item = dispensation.items.sole
    allow(Billing::Record).to receive(:insert!)
      .and_raise(ActiveRecord::StatementInvalid, "PG::CheckViolation: DETAIL: Failing row contains (Z933, #{patient.id})")

    expect { described_class.call(dispensation) }.to raise_error(described_class::InsertFailed) do |error|
      expect(error.message).to eq("dispensation_item_id=#{item.id} ActiveRecord::StatementInvalid")
      expect(error.message).not_to include("Z933")
      expect(error.cause).to be_nil
    end
  end
end
