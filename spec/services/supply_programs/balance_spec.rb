require "rails_helper"

# Módulo 27 (contrato §4; Review Focus 1; Task 10 N3): o saldo do ciclo da
# cota. O ciclo começa no dia local da primeira retirada; a retirada no dia
# `>= início + period_days` abre ciclo novo nesse dia; o que sobra não
# acumula; a devolução abate a retirada original (fica no ciclo dela). As
# retiradas e devoluções entram pelos caminhos reais (dispensação por
# inscrição com o movimento `dispensing` do razão e Pharmacy::RecordReturn),
# com o relógio fixo (travel_to): o dia N é 1º de março de 2026 + N dias, às
# 10h locais salvo indicação. Q23: o ciclo vai do dia 1 ao dia 30 inclusive
# (`period_end` = início + 29), o dia 31 abre ciclo novo, e a conta é em DATAS
# no fuso da cidade (a data local da retirada), nunca em instantes.
RSpec.describe SupplyPrograms::Balance, type: :model do
  include ActiveSupport::Testing::TimeHelpers

  let!(:city) { supplies_city! }
  let!(:central) { central_location! }
  let!(:farmacia) { unit_location! }
  let!(:outra_farmacia) { unit_location! }
  let(:pharmacist) { pharmacy_staff!(farmacia, "pharmacist") }
  let(:patient) { pharmacy_consultation!.patient }
  let(:strip) { supply_item!(group: "glucose_strip") }
  let(:lancet) { supply_item!(group: "lancet") }
  let(:quotas) do
    [ { "rule_id" => nil, "group" => "glucose_strip", "quantity" => 100, "period_days" => 30 },
      { "rule_id" => nil, "group" => "lancet", "quantity" => 50, "period_days" => 30 } ]
  end
  let(:enrollment) { supply_enrollment!(patient: patient, program: "diabetes", quotas: quotas) }
  let!(:lots) do
    travel_to(at(0)) do
      { [ farmacia.id, "glucose_strip" ] => supply_lot!(farmacia, item: strip, quantity: "500"),
        [ outra_farmacia.id, "glucose_strip" ] => supply_lot!(outra_farmacia, item: strip, quantity: "500"),
        [ farmacia.id, "lancet" ] => supply_lot!(farmacia, item: lancet, quantity: "500") }
    end
  end

  def at(day, hour = 10, min = 0) = Time.zone.local(2026, 3, 1, hour, min) + day.days
  def date(day) = at(day).to_date

  # Retirada pela inscrição: a dispensação, o item com o grupo e o movimento
  # `dispensing` do razão, como o Pharmacy::DispenseSupplies (Task 11) fará.
  def withdraw!(quantity, day:, hour: 10, min: 0, location: farmacia, item: strip, of: enrollment)
    travel_to(at(day, hour, min)) do
      ApplicationRecord.transaction do
        lot = lots.fetch([ location.id, item.group ])
        dispensation = Dispensation.create!(stock_location: location, patient_id: of.patient_id, supply_enrollment: of, dispensed_by_user: pharmacist,
                                            dispensed_by_role: "pharmacist", dispensed_at: Time.current)
        line = DispensationItem.create!(dispensation: dispensation, supply_catalog_item_id: item.id, supply_group: item.group, stock_lot: lot,
                                        quantity: BigDecimal(quantity.to_s))
        Pharmacy::Ledger.record!(location: location, lot: lot, kind: "dispensing", quantity: BigDecimal(quantity.to_s), by: pharmacist,
                                 document: line, at: Time.current)
        line
      end
    end
  end

  def give_back!(line, quantity, day:)
    travel_to(at(day)) do
      result = Pharmacy::RecordReturn.call(location: line.dispensation.stock_location, dispensation_item: line, quantity: quantity.to_s,
                                           reason: "Paciente trouxe de volta as caixas lacradas", by: pharmacist)
      raise result.inspect if result.failure?
    end
  end

  def balance(day, group = "glucose_strip", hour: 10, min: 0) = described_class.for(enrollment.reload, group, now: at(day, hour, min))

  def expect_cycle(result, available:, delivered:, start:)
    expect(result).to have_attributes(quantity: 100, available: available, delivered: delivered, period_start: date(start),
                                      period_end: date(start + 29))
  end

  it "cota 100/30: 60 no dia 1 → 40, ciclo do dia 1 ao dia 30" do
    withdraw!(60, day: 1)
    expect_cycle(balance(1), available: 40, delivered: 60, start: 1)
  end

  it "+40 no dia 29 → 0" do
    withdraw!(60, day: 1)
    withdraw!(40, day: 29)
    expect_cycle(balance(29), available: 0, delivered: 100, start: 1)
  end

  # N3: com `início + period_days` o ciclo do dia 1 vai até o dia 30 (o 30º
  # dia); no dia 31, sem retirada, não há ciclo vigente.
  it "dia 30 sem retirada ainda é o ciclo do dia 1; no dia 31, antes de retirar → 100 e `period_start` nulo (não acumula)" do
    withdraw!(60, day: 1)
    withdraw!(40, day: 29)
    expect_cycle(balance(30), available: 0, delivered: 100, start: 1)
    expect(balance(31)).to have_attributes(quantity: 100, available: 100, delivered: 0, period_start: nil, period_end: nil)
  end

  it "a sobra do ciclo não acumula: 60 no dia 1 e nada mais → no dia 31, 100 (não 140)" do
    withdraw!(60, day: 1)
    expect(balance(31)).to have_attributes(available: 100, delivered: 0, period_start: nil, period_end: nil)
  end

  it "50 no dia 31 → ciclo novo a partir dessa retirada, 50" do
    withdraw!(60, day: 1)
    withdraw!(40, day: 29)
    withdraw!(50, day: 31)
    expect_cycle(balance(31), available: 50, delivered: 50, start: 31)
  end

  it "devolução de 10 da retirada do dia 29, feita no dia 35 → o ciclo novo segue 50 (Review Focus 1)" do
    withdraw!(60, day: 1)
    day29 = withdraw!(40, day: 29)
    withdraw!(50, day: 31)
    give_back!(day29, 10, day: 35)
    expect(Pharmacy::Dispensed.returned_totals([ day29.id ])).to eq(day29.id => BigDecimal("10"))
    # A devolução volta ao ciclo da retirada original (o velho, que não acumula).
    expect_cycle(balance(35), available: 50, delivered: 50, start: 31)
  end

  it "retirada devolvida por inteiro não abre ciclo" do
    first = withdraw!(60, day: 1)
    give_back!(first, 60, day: 2)
    expect(balance(2)).to have_attributes(available: 100, delivered: 0, period_start: nil, period_end: nil)
    withdraw!(30, day: 10)
    expect_cycle(balance(10), available: 70, delivered: 30, start: 10)
    expect_cycle(balance(39), available: 70, delivered: 30, start: 10)
  end

  it "retiradas em duas unidades somam" do
    withdraw!(30, day: 1)
    withdraw!(20, day: 5, location: outra_farmacia)
    expect_cycle(balance(5), available: 50, delivered: 50, start: 1)
  end

  it "por grupo e só da inscrição: outro grupo e a dispensação de outra inscrição não contam; `all` traz cada grupo da cota" do
    other = supply_enrollment!(patient: pharmacy_consultation!.patient, program: "diabetes", quotas: quotas)
    withdraw!(30, day: 1)
    withdraw!(10, day: 3, item: lancet)
    withdraw!(45, day: 3, of: other)
    all = described_class.all(enrollment.reload, now: at(3))
    expect(all.keys).to eq(%w[glucose_strip lancet])
    expect(all["glucose_strip"]).to have_attributes(available: 70, delivered: 30, period_start: date(1))
    expect(all["lancet"]).to have_attributes(quantity: 50, available: 40, delivered: 10, period_start: date(3), period_end: date(32))
    expect(described_class.for(enrollment, "pen_needle", now: at(3))).to be_nil
  end

  # Q23 (c): 23h30 locais já é o dia seguinte em UTC; o ciclo conta a data local.
  describe "datas locais (Q23)" do
    it "23h30 locais do dia 1 contam no dia 1: às 23h50 do dia 30 o ciclo vale; às 00h10 do dia 31 não há ciclo" do
      withdraw!(60, day: 1, hour: 23, min: 30)
      expect(at(1, 23, 30).utc.to_date).to eq(date(2))
      expect_cycle(balance(30, hour: 23, min: 50), available: 40, delivered: 60, start: 1)
      expect(balance(31, hour: 0, min: 10)).to have_attributes(available: 100, delivered: 0, period_start: nil, period_end: nil)
    end

    it "23h30 locais do dia 1 e 00h30 locais do dia 31 → ciclo novo no dia 31" do
      withdraw!(60, day: 1, hour: 23, min: 30)
      withdraw!(50, day: 31, hour: 0, min: 30)
      expect_cycle(balance(31, hour: 0, min: 40), available: 50, delivered: 50, start: 31)
    end

    it "23h30 locais do dia 1 e 23h30 locais do dia 30 → mesmo ciclo (o dia 30 ainda é do ciclo)" do
      withdraw!(60, day: 1, hour: 23, min: 30)
      withdraw!(30, day: 30, hour: 23, min: 30)
      expect_cycle(balance(30, hour: 23, min: 45), available: 10, delivered: 90, start: 1)
      expect(balance(31, hour: 0, min: 10)).to have_attributes(available: 100, period_start: nil, period_end: nil)
    end
  end

  it "acima da cota (exceção do farmacêutico) o disponível fica em 0" do
    withdraw!(120, day: 1)
    expect_cycle(balance(2), available: 0, delivered: 120, start: 1)
  end
end
