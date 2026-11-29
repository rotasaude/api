require "rails_helper"

# Consumidor de dispensation.recorded (módulo 27 insumos, Task 13): a entrega
# por inscrição vira linha do BPA (Billing::FromSupply, idempotente por item)
# só com o procedure_billing ligado no momento do evento; a dispensação pela
# receita (27a) não tem o que faturar. Sem o responsável do ponto, a nova
# tentativa é a do retry_on (ResponsibleMissing).
RSpec.describe Billing::SupplyProductionJob, type: :job do
  include ActiveSupport::Testing::TimeHelpers
  include ActiveJob::TestHelper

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
  let(:quotas) { [ { "rule_id" => nil, "group" => "ostomy_bag", "quantity" => 90, "period_days" => 30 } ] }
  let(:enrollment) { supply_enrollment!(patient: patient, program: "ostomy", quotas: quotas) }
  let!(:bag_lot) { supply_lot!(farmacia, item: bag, quantity: "200") }

  before do
    release = TerminologyRelease.create!(kind: "sigtap", version: "202611", source_sha256: "f" * 64, imported_by: "rspec",
                                         imported_at: Time.current, status: "importing")
    SigtapProcedure.create!(release: release, code: bag_code, name: "EQUIPAMENTO COLETOR PARA ESTOMIA", max_quantity: 60)
    SigtapProcedureInstrument.create!(release: release, procedure_code: bag_code, instrument_code: "02", instrument_name: "BPA 02")
    release.update!(status: "active", activated_at: Time.current)
  end

  def billing!(enabled) = Platform::Features.set!(city: city, key: "procedure_billing", enabled: enabled, maintainer: ledi_maintainer!)

  def delivered!(quantity: "20", billing: true)
    catalog = { bag.id => bag }
    result = Pharmacy::DispenseSupplies.call(location: farmacia, enrollment: enrollment, collector: nil, override: nil, by: pharmacist, role: "pharmacist",
                                             items: [ { "supply_catalog_item_id" => bag.id, "lot_id" => bag_lot.id, "quantity" => quantity } ],
                                             catalog: catalog, billing: billing, now: now)
    raise "entrega recusada: #{result.reason}" if result.failure?

    result.payload.fetch(:dispensation)
  end

  # O evento gravado da dispensação, para rodar o consumidor com o MESMO event_id.
  def event_args(dispensation)
    event = DomainEvent.where(name: "dispensation.recorded").find { |e| e.payload["dispensation_id"] == dispensation.id } or raise "sem evento"
    { event_id: event.id, event_name: event.name, city_slug: Current.city.slug, payload: event.payload }
  end

  it "o evento da dispensação está ligado ao consumidor" do
    expect(DomainEvents.registry["dispensation.recorded"].map(&:job)).to eq([ "Billing::SupplyProductionJob" ])
  end

  it "com faturamento ligado: grava uma vez, mesmo reprocessado (mesmo evento ou outro)" do
    billing!(true)
    dispensation = delivered!
    args = event_args(dispensation)
    described_class.new.perform(**args)
    described_class.new.perform(**args)
    described_class.new.perform(**args.merge(event_id: SecureRandom.uuid))
    expect(ProcessedEvent.where(event_id: args[:event_id], consumer: "Billing::SupplyProductionJob").count).to eq(1)
    expect(PerformedProcedure.where(dispensation_item_id: dispensation.items.sole.id).count).to eq(1)
    expect(DomainEvent.find(args[:event_id]).published_at).to be_present
  end

  it "evento com faturamento desligado → nada" do
    dispensation = delivered!
    billing!(false)
    described_class.new.perform(**event_args(dispensation))
    expect(PerformedProcedure.where(source: "supply")).to be_empty
  end

  it "dispensação por receita → nada" do
    billing!(true)
    ubs = unit_location!
    ubs_pharmacist = pharmacy_staff!(ubs, "pharmacist")
    document = pharmacy_prescription!(items: [ { catalog: losartana, continuous: true } ])
    lot = stocked_lot!(ubs, item: losartana, quantity: "100")
    prescription = Pharmacy::Prescription.find(kind: "digital", id: document.id, settings: Pharmacy::Settings.current)
    result = Pharmacy::Dispense.call(location: ubs, prescription: prescription, retention: nil, by: ubs_pharmacist, role: "pharmacist",
                                     items: [ { "prescription_item_id" => document.prescription_items.first.id, "lot_id" => lot.id, "quantity" => "30" } ],
                                     catalog: Pharmacy::Json.catalog_for([ losartana.id ]), settings: Pharmacy::Settings.current)
    raise result.inspect if result.failure?

    allow(Billing::FromSupply).to receive(:call).and_call_original
    described_class.new.perform(**event_args(result.payload.fetch(:dispensation)))
    expect(Billing::FromSupply).not_to have_received(:call)
    expect(PerformedProcedure.count).to eq(0)
  end

  it "sem responsável no ponto: falha (só ids), o evento fica pendente e a nova tentativa é limitada" do
    billing!(true)
    dispensation = delivered!
    point.update!(ostomy_responsible_professional: nil)
    args = event_args(dispensation)
    expect(described_class::RETRY_ATTEMPTS).to eq(12)

    expect { described_class.new.perform(**args) }.to raise_error(Billing::FromSupply::ResponsibleMissing)
    expect(ProcessedEvent.where(event_id: args[:event_id])).not_to exist
    expect(DomainEvent.find(args[:event_id]).published_at).to be_nil

    calls = 0
    allow(Billing::FromSupply).to receive(:call).and_wrap_original do |original, *rest|
      calls += 1
      original.call(*rest)
    end
    clear_enqueued_jobs # o evento da entrega já enfileirou o consumidor
    described_class.perform_later(**args)
    raised = nil
    20.times do
      perform_enqueued_jobs(only: described_class)
    rescue Billing::FromSupply::ResponsibleMissing => e
      raised = e
      break
    end
    expect(raised).to be_a(Billing::FromSupply::ResponsibleMissing)
    expect(calls).to eq(12)

    # Com o responsável de volta, o mesmo evento grava.
    point.update!(ostomy_responsible_professional: nurse.professional)
    described_class.new.perform(**args)
    expect(PerformedProcedure.where(source: "supply").count).to eq(1)
  end

  # Q26: o faturamento ligado entre a entrega (que passou sem as conferências
  # dele) e o job. O job confere de novo CNS, BPA-I e o teto do mês local
  # (max_quantity 60); a falha consome o evento sem linha, sem retry e sem
  # erro, e o retorno do comando leva só ids e o motivo.
  describe "Q26: entrega com o faturamento desligado, job com ele ligado" do
    let(:quotas) { [ { "rule_id" => nil, "group" => "ostomy_bag", "quantity" => 500, "period_days" => 30 } ] }

    def skip_entry(item, reason) = { dispensation_item_id: item.id, reason: reason }

    # Consome o evento e devolve o que o FromSupply pulou (o retorno dele); sem retry enfileirado.
    def produce(dispensation)
      skipped = []
      expect(Rails.logger).not_to receive(:warn)
      allow(Billing::FromSupply).to receive(:call).and_wrap_original do |original, *rest|
        original.call(*rest).tap { |result| skipped.concat(result.fetch(:skipped)) }
      end
      args = event_args(dispensation)
      clear_enqueued_jobs
      expect { described_class.new.perform(**args) }.not_to raise_error
      expect(ProcessedEvent.where(event_id: args[:event_id], consumer: "Billing::SupplyProductionJob")).to exist
      expect(enqueued_jobs).to be_empty
      skipped
    end

    it "dentro do teto → fatura" do
      dispensation = delivered!(quantity: "60", billing: false)
      billing!(true)
      expect(produce(dispensation)).to be_empty
      expect(PerformedProcedure.where(dispensation_item_id: dispensation.items.sole.id).sole).to have_attributes(quantity: 60, source: "supply")
    end

    it "acima do teto (com o já faturado no mês) → sem linha; o retorno só com ids e o motivo" do
      billing!(true)
      first = delivered!(quantity: "50", billing: false)
      expect(produce(first)).to be_empty
      second = delivered!(quantity: "20", billing: false)
      skipped = produce(second)
      expect(PerformedProcedure.where(source: "supply").pluck(:quantity)).to eq([ 50 ])
      expect(skipped).to eq([ skip_entry(second.items.sole, "sigtap_max_quantity") ])
      expect(skipped.inspect).not_to include(patient.id, patient.cns, "Z933")
    end

    it "sem CNS → sem linha; o retorno só com ids e o motivo" do
      dispensation = delivered!(billing: false)
      cns = patient.cns
      patient.update!(cns: nil)
      billing!(true)
      skipped = produce(dispensation)
      expect(PerformedProcedure.where(source: "supply")).to be_empty
      expect(skipped).to eq([ skip_entry(dispensation.items.sole, "patient_without_cns") ])
      expect(skipped.inspect).not_to include(patient.id, cns, "Z933")
    end
  end
end
