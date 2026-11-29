require "rails_helper"

# Módulo 27 insumos, Task 11 (contrato §4; D10, Q10): a retirada pela
# inscrição num programa. Linhas `{ supply_catalog_item_id, lot_id, quantity }`
# contra a cota do ciclo de cada grupo (SupplyPrograms::Balance, relido sob a
# trava da inscrição); acima da cota → quota_exceeded na linha que estoura,
# salvo a exceção do farmacêutico (motivo cifrado na linha). Relógio fixo
# (travel_to) em todo exemplo.
RSpec.describe Pharmacy::DispenseSupplies, type: :model do
  include ActiveSupport::Testing::TimeHelpers

  def now = Time.zone.local(2026, 11, 25, 10)
  around { |example| travel_to(now) { example.run } }

  let!(:city) { supplies_city! }
  let!(:farmacia) { unit_location! }
  let(:pharmacist) { pharmacy_staff!(farmacia, "pharmacist") }
  let(:patient) { pharmacy_consultation!.patient }
  let(:strip) { supply_item!(group: "glucose_strip") }
  let(:lancet) { supply_item!(group: "lancet") }
  let(:diaper) { supply_item!(group: "other") }
  let(:quotas) do
    [ { "rule_id" => nil, "group" => "glucose_strip", "quantity" => 50, "period_days" => 30 },
      { "rule_id" => nil, "group" => "lancet", "quantity" => 50, "period_days" => 30 } ]
  end
  let(:enrollment) { supply_enrollment!(patient: patient, program: "diabetes", quotas: quotas) }
  let!(:strip_lot) { supply_lot!(farmacia, item: strip, quantity: "200") }
  let!(:lancet_lot) { supply_lot!(farmacia, item: lancet, quantity: "200") }

  def line(item, lot, quantity) = { "supply_catalog_item_id" => item.id, "lot_id" => lot.id, "quantity" => quantity }

  def dispense(lines, of: enrollment, by: pharmacist, role: "pharmacist", collector: nil, override: nil, at: now)
    catalog = SupplyCatalogItem.where(id: lines.filter_map { |row| row["supply_catalog_item_id"] }).index_by(&:id)
    described_class.call(location: farmacia, enrollment: of, items: lines, collector: collector, override: override, by: by, role: role,
                         catalog: catalog, billing: false, now: at)
  end

  def refusal(result) = [ result.reason, result.details[:path], result.details[:problems] ]
  def written = [ Dispensation.count, DispensationItem.count, StockMovement.where(kind: "dispensing").count, DomainEvent.where(name: "dispensation.recorded").count ]

  it "entrega 50 tiras e 50 lancetas dentro da cota: um movimento por linha, `supply_group` gravado, `last_withdrawal_at` atualizado" do
    result = dispense([ line(strip, strip_lot, "50"), line(lancet, lancet_lot, "50") ])
    expect(result).to be_ok
    dispensation = result.payload.fetch(:dispensation)
    expect(dispensation.reload).to have_attributes(supply_enrollment_id: enrollment.id, patient_id: patient.id, clinical_document_id: nil,
                                                   external_prescription_id: nil, dispensed_by_user_id: pharmacist.id, dispensed_by_role: "pharmacist",
                                                   collector_name: nil, collector_document: nil, retained: false)
    # O relógio parado empata o created_at: a ordem vem do grupo.
    rows = dispensation.items.sort_by(&:supply_group)
    expect(rows.map { |row| [ row.supply_catalog_item_id, row.supply_group, row.catalog_item_id, row.quantity, row.quota_override_reason, row.override_by_user_id ] })
      .to eq([ [ strip.id, "glucose_strip", nil, BigDecimal("50"), nil, nil ], [ lancet.id, "lancet", nil, BigDecimal("50"), nil, nil ] ])
    movements = StockMovement.where(kind: "dispensing")
    expect(movements.map { |movement| [ movement.dispensation_item_id, movement.stock_lot_id, movement.supply_catalog_item_id, movement.quantity ] })
      .to contain_exactly([ rows.first.id, strip_lot.id, strip.id, BigDecimal("-50") ], [ rows.last.id, lancet_lot.id, lancet.id, BigDecimal("-50") ])
    expect([ balance_of(farmacia, strip_lot), balance_of(farmacia, lancet_lot) ]).to eq([ 150, 150 ])
    expect(enrollment.reload).to have_attributes(last_withdrawal_at: now, version: 1)
    expect(SupplyPrograms::Balance.for(enrollment, "glucose_strip", now: now).available).to eq(0)
    expect(DomainEvent.where(name: "dispensation.recorded").sole.payload).to eq("dispensation_id" => dispensation.id, "user_id" => pharmacist.id)
  end

  it "51 tiras com cota 50 → `quota_exceeded` path `items[0].quantity`, nada gravado" do
    result = dispense([ line(strip, strip_lot, "51") ])
    expect(refusal(result)).to eq([ :quota_exceeded, "items[0].quantity", [ { path: "items[0].quantity", error: "quota_exceeded" } ] ])
    expect(written).to eq([ 0, 0, 0, 0 ])
    expect(enrollment.reload.last_withdrawal_at).to be_nil
  end

  it "duas linhas de tira que juntas passam → a segunda recusada" do
    result = dispense([ line(strip, strip_lot, "30"), line(lancet, lancet_lot, "10"), line(strip, strip_lot, "21") ])
    expect(refusal(result)).to eq([ :quota_exceeded, "items[2].quantity", [ { path: "items[2].quantity", error: "quota_exceeded" } ] ])
    expect(written).to eq([ 0, 0, 0, 0 ])
  end

  it "o saldo é o do ciclo: 30 entregues antes, 21 agora → quota_exceeded; 20 passa" do
    expect(dispense([ line(strip, strip_lot, "30") ], at: now - 5.days)).to be_ok
    expect(refusal(dispense([ line(strip, strip_lot, "21") ]))).to eq([ :quota_exceeded, "items[0].quantity", [ { path: "items[0].quantity", error: "quota_exceeded" } ] ])
    expect(dispense([ line(strip, strip_lot, "20") ])).to be_ok
  end

  it "fralda (`other`) → `item_not_in_program`" do
    diaper_lot = supply_lot!(farmacia, item: diaper)
    result = dispense([ line(diaper, diaper_lot, "10") ])
    expect(refusal(result)).to eq([ :item_not_in_program, "items[0].supply_catalog_item_id",
                                    [ { path: "items[0].supply_catalog_item_id", error: "item_not_in_program" } ] ])
    expect(written).to eq([ 0, 0, 0, 0 ])
  end

  it "inscrição vencida → `enrollment_expired`; `inactive` → `enrollment_not_active`" do
    expired = supply_enrollment!(patient: patient, program: "diabetes", quotas: quotas, valid_until: now.to_date - 1)
    expect(refusal(dispense([ line(strip, strip_lot, "10") ], of: expired)))
      .to eq([ :enrollment_expired, "enrollment_id", [ { path: "enrollment_id", error: "enrollment_expired" } ] ])
    # O último dia da validade ainda vale.
    expired.update!(valid_until: now.to_date, version: expired.version + 1)
    expect(dispense([ line(strip, strip_lot, "10") ], of: expired)).to be_ok
    expired.update!(status: "inactive", version: expired.version + 1)
    expect(refusal(dispense([ line(strip, strip_lot, "10") ], of: expired)))
      .to eq([ :enrollment_not_active, "enrollment_id", [ { path: "enrollment_id", error: "enrollment_not_active" } ] ])
    expect(written).to eq([ 1, 1, 1, 1 ])
  end

  it "`1.5` → `invalid_quantity`; número JSON, zero e vírgula também; as recusas das linhas vêm juntas" do
    result = dispense([ line(strip, strip_lot, "1.5"), line(lancet, lancet_lot, 10), line(strip, strip_lot, "0"), line(lancet, lancet_lot, "1,0") ])
    expect(refusal(result)).to eq([ :invalid_quantity, "items[0].quantity", (0..3).map { |i| { path: "items[#{i}].quantity", error: "invalid_quantity" } } ])
    expect(dispense([ line(strip, strip_lot, "2.00") ])).to be_ok
  end

  it "material inativo, lote de outro material, lote vencido, sem saldo e `items` fora de 1..20" do
    strip.update!(status: "removed")
    expect(refusal(dispense([ line(strip, strip_lot, "1") ])).first(2)).to eq([ :invalid_item, "items[0].supply_catalog_item_id" ])
    strip.update!(status: "active")
    expect(refusal(dispense([ line(strip, lancet_lot, "1") ])).first(2)).to eq([ :invalid_item, "items[0].lot_id" ])
    old = StockLot.create!(item_kind: "supply", supply_catalog_item_id: strip.id, catmat_code: strip.catmat_code, lot_number: "VENCIDO",
                           expires_on: now.to_date - 1, dispensing_unit: "unidade", created_by_user: pharmacy_admin!)
    expect(refusal(dispense([ line(strip, old, "1") ])).first(2)).to eq([ :lot_expired, "items[0].lot_id" ])
    small = supply_lot!(farmacia, item: lancet, quantity: "5")
    expect(refusal(dispense([ line(lancet, small, "6") ])).first(2)).to eq([ :insufficient_balance, "items[0].quantity" ])
    expect(refusal(dispense([]))).to eq([ :invalid_request, "items", [ { path: "items", error: "invalid_request" } ] ])
    expect(refusal(dispense(Array.new(21) { line(strip, strip_lot, "1") })).first(2)).to eq([ :invalid_request, "items" ])
    expect(written).to eq([ 0, 0, 0, 0 ])
  end

  it "farmacêutico com `override` e motivo passa e grava o motivo cifrado" do
    reason = "Paciente viaja por 45 dias para tratamento"
    result = dispense([ line(strip, strip_lot, "60"), line(lancet, lancet_lot, "10") ], override: { "reason" => reason })
    expect(result).to be_ok
    rows = result.payload.fetch(:dispensation).items.sort_by(&:supply_group)
    expect(rows.map { |row| [ row.supply_group, row.quota_override_reason, row.override_by_user_id ] })
      .to eq([ [ "glucose_strip", reason, pharmacist.id ], [ "lancet", nil, nil ] ])
    raw = DispensationItem.connection.select_value("SELECT quota_override_reason FROM dispensation_items WHERE id = #{DispensationItem.connection.quote(rows.first.id)}")
    expect(raw).to be_present
    expect(raw).not_to include("viaja")
    expect(DomainEvent.where(name: "dispensation.recorded").sole.payload.to_json).not_to include("viaja")
  end

  it "motivo curto ou longo → invalid_request `override.reason`; o farmacêutico não precisa de código" do
    expect(refusal(dispense([ line(strip, strip_lot, "60") ], override: { "reason" => "curto" })).first(2)).to eq([ :invalid_request, "override.reason" ])
    expect(refusal(dispense([ line(strip, strip_lot, "60") ], override: { "reason" => "x" * 501 })).first(2)).to eq([ :invalid_request, "override.reason" ])
    expect(refusal(dispense([ line(strip, strip_lot, "60") ], override: "sim")).first(2)).to eq([ :invalid_request, "override" ])
    expect(written).to eq([ 0, 0, 0, 0 ])
  end

  it "terceiro: nome e documento juntos, cifrados; um só, curto ou com caractere estranho → invalid_request `collector.<campo>`" do
    result = dispense([ line(strip, strip_lot, "10") ], collector: { "name" => "  Joana Lima ", "document" => "RG12345" })
    expect(result).to be_ok
    expect(result.payload.fetch(:dispensation).reload).to have_attributes(collector_name: "Joana Lima", collector_document: "RG12345")
    expect(refusal(dispense([ line(strip, strip_lot, "1") ], collector: { "name" => "Jo", "document" => "RG12345" })).first(2))
      .to eq([ :invalid_request, "collector.name" ])
    expect(refusal(dispense([ line(strip, strip_lot, "1") ], collector: { "name" => "Joana Lima" })).first(2)).to eq([ :invalid_request, "collector.document" ])
    expect(refusal(dispense([ line(strip, strip_lot, "1") ], collector: { "name" => "Joana Lima", "document" => "RG 123" })).first(2))
      .to eq([ :invalid_request, "collector.document" ])
    expect(refusal(dispense([ line(strip, strip_lot, "1") ], collector: "Joana")).first(2)).to eq([ :invalid_request, "collector" ])
    expect(written).to eq([ 1, 1, 1, 1 ])
  end

  # D10: o auxiliar passa da cota só com o farmacêutico do local e o TOTP dele.
  describe "exceção pedida pelo auxiliar" do
    let(:assistant) { pharmacy_staff!(farmacia, "pharmacy_assistant") }
    let!(:enrolled) { step_up_enrolled!(pharmacist) }
    let(:reason) { "Paciente viaja por 45 dias para tratamento" }

    def code_of(user) = ROTP::TOTP.new(user.reload.otp_secret).now
    def as_assistant(override) = dispense([ line(strip, strip_lot, "60") ], by: assistant, role: "pharmacy_assistant", override: override)

    it "com o código do farmacêutico do local passa e grava o farmacêutico; sem `pharmacist_user_id` → 403; código ruim → override_code_invalid" do
      expect(as_assistant({ "reason" => reason, "code" => code_of(pharmacist) }).reason).to eq(:override_requires_pharmacist)
      expect(as_assistant({ "reason" => reason, "pharmacist_user_id" => pharmacist.id, "code" => "000000" }).reason).to eq(:override_code_invalid)
      expect(as_assistant({ "reason" => reason, "pharmacist_user_id" => pharmacist.id }).reason).to eq(:override_code_invalid)
      expect(written).to eq([ 0, 0, 0, 0 ])
      result = as_assistant({ "reason" => reason, "pharmacist_user_id" => pharmacist.id, "code" => code_of(pharmacist) })
      expect(result).to be_ok
      dispensation = result.payload.fetch(:dispensation)
      expect(dispensation).to have_attributes(dispensed_by_user_id: assistant.id, dispensed_by_role: "pharmacy_assistant")
      expect(dispensation.items.sole).to have_attributes(quota_override_reason: reason, override_by_user_id: pharmacist.id)
    end

    # Fix round 1 (3): o passo verificado na autorização é o consumido; nunca
    # um segundo cálculo, que poderia sair nulo na virada da janela e pular o
    # consumo.
    it "o passo do TOTP é calculado uma vez e é o gravado, mesmo que um novo cálculo saísse nulo" do
      code = code_of(pharmacist)
      step = Mfa::Verify.totp_step_for(pharmacist, code)
      allow(Mfa::Verify).to receive(:totp_step_for).and_return(step, nil)
      result = as_assistant({ "reason" => reason, "pharmacist_user_id" => pharmacist.id, "code" => code })
      expect(result).to be_ok
      expect(Mfa::Verify).to have_received(:totp_step_for).once
      expect(pharmacist.reload.last_otp_step).to eq(step)
    end

    it "sob as travas, exceção do auxiliar sem passo → override_code_invalid, nada gravado (falha fechada)" do
      exception = described_class::Override.new(reason: reason, user: pharmacist, step: nil)
      row = described_class::Row.new(index: 0, entry: strip, lot: strip_lot, quantity: BigDecimal("60"))
      result = described_class.send(:persist, location: farmacia, enrollment: enrollment, rows: [ row ], collector: nil, exception: exception,
                                              by: assistant, role: "pharmacy_assistant", now: now, today: now.to_date)
      expect([ result.reason, result.details ]).to eq([ :override_code_invalid, { path: "override.code" } ])
      expect(written).to eq([ 0, 0, 0, 0 ])
      expect(pharmacist.reload.last_otp_step).to be_nil
    end

    it "sem exceção e acima da cota → quota_exceeded; o auxiliar dentro da cota não precisa de nada" do
      expect(refusal(dispense([ line(strip, strip_lot, "60") ], by: assistant, role: "pharmacy_assistant")).first(2)).to eq([ :quota_exceeded, "items[0].quantity" ])
      expect(dispense([ line(strip, strip_lot, "50") ], by: assistant, role: "pharmacy_assistant")).to be_ok
    end
  end
end

# A trava da inscrição (lotes → local → inscrição): duas entregas do último
# saldo da cota, de LOTES diferentes (a trava do lote não as serializa), com
# threads reais contra TEST_CITY_A (sem fixture transacional), o padrão de
# dispense_concurrency_spec.rb. A espera vem de pg_stat_activity, nunca de
# sleep. O material do catálogo da plataforma não é gravado (o comando e a
# entrada só leem a instância); o que a cidade gravou sai no `after`.
RSpec.describe Pharmacy::DispenseSupplies, type: :model do
  self.use_transactional_tests = false

  let(:release) { Queue.new }
  let(:threads) { [] }
  let(:strip) do
    SupplyCatalogItem.new(id: SecureRandom.uuid, catmat_code: 9_470_001, class_code: 6515, pdm_name: "TIRA REAGENTE", description: "TIRA REAGENTE, GLICEMIA",
                          group: "glucose_strip", supply_unit: "unidade", status: "active")
  end

  def in_city(&) = CityConnection.with(TEST_CITY_A) { Current.set(city: TEST_CITY_A, &) }

  def empty_tables
    connection = ApplicationRecord.connection
    connection.tables.reject { |table| %w[schema_migrations ar_internal_metadata].include?(table) }
              .select { |table| connection.select_value("SELECT NOT EXISTS (SELECT 1 FROM #{connection.quote_table_name(table)})") }
  end

  def receive!(location, admin, number)
    result = Pharmacy::RecordEntry.call(location: location, kind: "invoice", document: { "number" => "NF-#{number}", "supplier" => "Distribuidora" },
                                        items: [ { "supply_catalog_item_id" => strip.id, "lot_number" => number, "expires_on" => (Time.zone.today + 90).iso8601,
                                                   "quantity" => "100" } ],
                                        by: admin, catalog: { strip.id => strip }, supplies: true)
    raise result.inspect if result.failure?

    result.payload.fetch(:movements).sole.stock_lot_id
  end

  before do
    @rows = in_city do
      @empty = empty_tables
      PharmacySetting.ensure_defaults!
      admin = staff_with("admin-cota-#{SecureRandom.hex(3)}@cidade.gov.br", "municipal_admin")
      unit = create_unit("UBS Cota")
      unit.update!(dispenses: true)
      farmacia = StockLocation.create!(kind: "unit", name: "Farmácia da UBS Cota", health_unit: unit, updated_by_user: admin)
      patient = registry_patient!
      enrollment = SupplyEnrollment.create!(patient: patient, program: "diabetes", cid10: "E11", profile: SuppliesHelpers::SUPPLY_PROFILES["diabetes"],
                                            quotas: [ { "rule_id" => nil, "group" => "glucose_strip", "quantity" => 50, "period_days" => 30 } ],
                                            valid_until: Time.zone.today >> 6, status: "active", origin: "import", activated_at: Time.current,
                                            opened_by_user: admin)
      { admin: admin.id, farmacia: farmacia.id, enrollment: enrollment.id, patient: patient.id,
        lots: [ receive!(farmacia, admin, "COTA-A"), receive!(farmacia, admin, "COTA-B") ] }
    end
  end

  after do
    3.times { release << true }
    threads.each do |thread|
      thread.join(5) || thread.kill
    rescue StandardError, ScriptError
      nil
    end
    in_city do
      ApplicationRecord.transaction do
        connection = ApplicationRecord.connection
        connection.execute("SET LOCAL session_replication_role = replica")
        @empty.to_a.each { |table| connection.execute("DELETE FROM #{connection.quote_table_name(table)}") }
      end
    end
  end

  # Sem in_city: quem chama já está no seu.
  def withdraw!(lot_id)
    described_class.call(location: StockLocation.find(@rows[:farmacia]), enrollment: SupplyEnrollment.find(@rows[:enrollment]),
                         items: [ { "supply_catalog_item_id" => strip.id, "lot_id" => lot_id, "quantity" => "50" } ], collector: nil, override: nil,
                         by: User.find(@rows[:admin]), role: "pharmacist", catalog: { strip.id => strip }, billing: false, now: Time.current)
  rescue StandardError => e
    e
  end

  # Fix round 1 (1): o RecordExternal (e a Finalize) travam paciente FOR UPDATE
  # → inscrições FOR UPDATE (record_external.rb, write). A retirada, que trava
  # a inscrição, pede o KEY SHARE do paciente no FK de dispensations.patient_id;
  # sem travar o paciente ANTES (KEY SHARE, antes dos lotes) o ciclo P ↔ E dá
  # ActiveRecord::Deadlocked. Aqui a outra transação faz os dois primeiros
  # passos do RecordExternal#write, parando entre eles.
  it "retirada × RecordExternal do mesmo paciente: sem deadlock, as duas terminam" do
    holding = Queue.new
    external = Queue.new
    threads << Thread.new do
      Thread.current.report_on_exception = false
      external << in_city do
        ApplicationRecord.transaction do
          Patient.lock.find(@rows[:patient])
          holding << true
          release.pop(timeout: 10) or raise "timeout esperando release"
          SupplyEnrollment.where(patient_id: @rows[:patient]).order(:id).lock.pluck(:id)
          :ok
        end
      rescue StandardError => e
        e
      end
    end
    holding.pop(timeout: 5) or raise "o RecordExternal não segurou o paciente"

    dispensed = Queue.new
    threads << other = Thread.new do
      Thread.current.report_on_exception = false
      dispensed << in_city { withdraw!(@rows[:lots].first) }
    end
    expect(wait_for_lock_wait).to be(true)
    expect(other.join(0.3)).to be_nil

    release << true
    expect(threads.first.join(10)).to be(threads.first)
    expect(other.join(10)).to be(other)
    expect(external.pop(timeout: 1)).to eq(:ok)
    result = dispensed.pop(timeout: 1)
    expect(result).to be_a(Result)
    expect(result).to be_ok
  end

  it "duas entregas concorrentes do último saldo: uma passa, a outra `quota_exceeded` (lock da inscrição)" do
    holding = Queue.new
    first = Queue.new
    threads << Thread.new do
      Thread.current.report_on_exception = false
      first << in_city do
        ApplicationRecord.transaction do
          result = withdraw!(@rows[:lots].first)
          holding << true
          release.pop(timeout: 10) or raise "timeout esperando release"
          result
        end
      end
    end
    holding.pop(timeout: 5) or raise "a primeira não segurou a inscrição"

    second = Queue.new
    threads << other = Thread.new do
      Thread.current.report_on_exception = false
      second << in_city { withdraw!(@rows[:lots].last) }
    end
    expect(wait_for_lock_wait).to be(true)
    expect(other.join(0.3)).to be_nil

    release << true
    expect(threads.first.join(10)).to be(threads.first)
    expect(other.join(10)).to be(other)
    a = first.pop(timeout: 1)
    b = second.pop(timeout: 1)
    expect([ a, b ]).to all(be_a(Result))
    expect(a).to be_ok
    expect([ b.reason, b.details[:path], b.details[:problems] ]).to eq([ :quota_exceeded, "items[0].quantity",
                                                                         [ { path: "items[0].quantity", error: "quota_exceeded" } ] ])
    in_city do
      expect(Dispensation.count).to eq(1)
      expect(StockMovement.where(kind: "dispensing").pluck(:stock_lot_id, :quantity)).to eq([ [ @rows[:lots].first, BigDecimal("-50") ] ])
      expect(DomainEvent.where(name: "dispensation.recorded").count).to eq(1)
    end
  end
end
