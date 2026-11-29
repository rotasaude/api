require "rails_helper"

# Módulo 27 insumos, Task 12 (contrato §4): a devolução de insumo volta ao
# mesmo lote e à cota do ciclo da retirada; bolsa de estomia não volta
# (`ostomy_return_not_allowed`, antes das outras recusas). Relógio fixo.
RSpec.describe Pharmacy::RecordReturn, type: :model do
  include ActiveSupport::Testing::TimeHelpers

  def now = Time.zone.local(2026, 11, 25, 10)
  around { |example| travel_to(now) { example.run } }

  let!(:city) { supplies_city! }
  let!(:farmacia) { unit_location! }
  let(:pharmacist) { pharmacy_staff!(farmacia, "pharmacist") }
  let(:patient) { pharmacy_consultation!.patient }
  let(:lancet) { supply_item!(group: "lancet") }
  let(:bag) { supply_item!(group: "ostomy_bag") }
  let(:reason) { "Paciente devolveu a caixa lacrada" }
  let(:diabetes) do
    supply_enrollment!(patient: patient, program: "diabetes", quotas: [ { "rule_id" => nil, "group" => "lancet", "quantity" => 50, "period_days" => 30 } ])
  end
  let(:ostomy) do
    supply_enrollment!(patient: patient, program: "ostomy", quotas: [ { "rule_id" => nil, "group" => "ostomy_bag", "quantity" => 30, "period_days" => 30 } ])
  end
  let!(:lancet_lot) { supply_lot!(farmacia, item: lancet, quantity: "200") }
  let!(:bag_lot) { supply_lot!(farmacia, item: bag, quantity: "200") }

  def withdraw(enrollment, item, lot, quantity)
    result = Pharmacy::DispenseSupplies.call(location: farmacia, enrollment: enrollment, collector: nil, override: nil, by: pharmacist, role: "pharmacist",
                                             items: [ { "supply_catalog_item_id" => item.id, "lot_id" => lot.id, "quantity" => quantity } ],
                                             catalog: { item.id => item }, billing: false, now: now)
    raise result.inspect if result.failure?

    result.payload.fetch(:dispensation).items.sole
  end

  def give_back(row, quantity, why: reason, at: now)
    described_class.call(location: farmacia, dispensation_item: row, quantity: quantity, reason: why, by: pharmacist, now: at)
  end

  def refusal(result) = [ result.reason, result.details[:path], result.details[:problems] ]

  it "devolve 10 lancetas e o saldo do ciclo da retirada sobe 10" do
    row = withdraw(diabetes, lancet, lancet_lot, "40")
    expect(SupplyPrograms::Balance.for(diabetes, "lancet", now: now).available).to eq(10)
    expect(give_back(row, "10")).to be_ok
    expect(SupplyPrograms::Balance.for(diabetes, "lancet", now: now).available).to eq(20)
    expect(balance_of(farmacia, lancet_lot)).to eq(170)
    expect(StockMovement.find_by!(kind: "return")).to have_attributes(quantity: BigDecimal("10"), stock_lot_id: lancet_lot.id, dispensation_item_id: row.id)
    expect(controlled_row?(row)).to be(false)
  end

  # Task 13 (D12): a bolsa só sai no ponto de estomia (nunca a UBS).
  def ostomy_point! = farmacia.health_unit.update!(kind: "other", ostomy_service: true)

  it "bolsa de estomia → `ostomy_return_not_allowed` path `dispensation_item_id`, nada gravado" do
    ostomy_point!
    row = withdraw(ostomy, bag, bag_lot, "10")
    result = give_back(row, "5")
    expect(refusal(result)).to eq([ :ostomy_return_not_allowed, "dispensation_item_id", [ { path: "dispensation_item_id", error: "ostomy_return_not_allowed" } ] ])
    expect(StockMovement.where(kind: "return").count).to eq(0)
    expect(DomainEvent.where(name: "dispensation.returned").count).to eq(0)
    expect(balance_of(farmacia, bag_lot)).to eq(190)
  end

  it "a bolsa é recusada antes das outras recusas (quantidade e motivo inválidos)" do
    ostomy_point!
    row = withdraw(ostomy, bag, bag_lot, "10")
    expect(give_back(row, "999", why: "curto").reason).to eq(:ostomy_return_not_allowed)
  end

  it "mais que o entregue → `return_exceeds`" do
    row = withdraw(diabetes, lancet, lancet_lot, "40")
    expect(refusal(give_back(row, "41"))).to eq([ :return_exceeds, "quantity", [ { path: "quantity", error: "return_exceeds" } ] ])
    expect(StockMovement.where(kind: "return").count).to eq(0)
  end

  def controlled_row?(row) = described_class.controlled?(row)
end
