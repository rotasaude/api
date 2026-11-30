require "rails_helper"

# Módulo 26b, Task 8 (contrato §4; Q6, Q9; Review Focus 1): duas autorizações
# em ofertas diferentes do mesmo prestador disputando uma linha de GRUPO da
# FPO com saldo para uma só. As ofertas não se travam entre si; a linha é
# travada FOR UPDATE (oferta → pedido → linha → faixa) e o saldo é contado sob
# a trava: quem chega depois espera a primeira commitar e vê o saldo gasto —
# uma autorização e um ceiling_exhausted, nunca duas reservas.
#
# Threads reais contra TEST_CITY_A (sem fixture transacional), o padrão de
# authorize_concurrency_spec.rb: a plataforma só é lida (interruptores e a
# SIGTAP da competência por stub), nada é gravado nela; o que o exemplo
# commitou na cidade sai no after. Pedidos BPA por especialidade com o 26b
# ligado (Q5), mapeados ao mesmo SIGTAP (RndsLimits::DEFAULT_SIGTAP, grupo 03).
RSpec.describe "Autorização com teto da FPO sob disputa", type: :model do
  include ActiveSupport::Testing::TimeHelpers

  self.use_transactional_tests = false

  let(:release) { Queue.new }
  let(:threads) { [] }
  let(:now) { Time.zone.local(2026, 11, 10, 10, 0) }
  # O procedimento do DEFAULT_SIGTAP na competência (financiamento 06 → mac), 30 000 centavos.
  let(:procedure) { Struct.new(:financing_code, :rubric_code, :amount_total_cents).new("06", nil, 30_000) }

  def in_city(&) = CityConnection.with(TEST_CITY_A) { Current.set(city: TEST_CITY_A, &) }

  def empty_tables
    connection = ApplicationRecord.connection
    connection.tables.reject { |table| %w[schema_migrations ar_internal_metadata].include?(table) }
              .select { |table| connection.select_value("SELECT NOT EXISTS (SELECT 1 FROM #{connection.quote_table_name(table)})") }
  end

  def pending_request!(unit:, doctor:, n:, target_code:)
    consultation = started_consultation!(unit: unit, doctor: doctor, citizen: verified_citizen!(n))
    attrs = RegulationHelpers::REGULATION_DEFAULTS.merge("target_code" => target_code)
    saved = CareRegulation::SaveDraft.call(consultation: consultation, attrs: attrs, by: doctor)
    raise "rascunho recusado: #{saved.reason}" if saved.failure?

    ApplicationRecord.transaction { CareRegulation::Promote.call(consultation: consultation, by: doctor, now: now - 1.day) }
    saved.payload.fetch(:request).reload.tap { |r| raise "não promovido" unless r.status == "pending" }
  end

  before do
    travel_to now
    allow(ClinicalRecord::Gate).to receive(:usable?).and_return(true)
    allow(CareRegulation::Diagnosis).to receive(:check).and_return(Result.ok(cid10: "I10", ciap2: nil))
    allow(Regulation::AuthorizationTerms).to receive(:facts).and_return([ procedure, [] ])
    @rows = in_city do
      @empty = empty_tables
      unit = create_unit("UBS Corrida do Teto")
      doctor = doctor!(unit)
      cardiology = pending_request!(unit: unit, doctor: doctor, n: 1, target_code: "225120")
      neurology = pending_request!(unit: unit, doctor: doctor, n: 2, target_code: "225250")
      # As linhas únicas dos ajustes (26c e 26b) já gravadas: o ensure_defaults! dentro das
      # duas transações disputaria o id 1 antes da linha da FPO.
      RegulationRndsSetting.current
      RegulationApacSetting.current
      provider = external_provider!
      line = fpo_line!(provider: provider, code: "03", level: "group", financing: "mac", amount_cents: 50_000)
      { regulator: care_regulator!, cardiology: cardiology.id, neurology: neurology.id, line: line.id,
        cardiology_offer: offer!(provider: provider, target_code: "225120").id,
        neurology_offer: offer!(provider: provider, target_code: "225250").id }
    end
  end

  after do
    3.times { release << true }
    threads.each do |thread|
      thread.join(5) || thread.kill
    rescue StandardError
      nil
    end
    in_city do
      ApplicationRecord.transaction do
        connection = ApplicationRecord.connection
        connection.execute("SET LOCAL session_replication_role = replica")
        @empty.to_a.each { |table| connection.execute("DELETE FROM #{connection.quote_table_name(table)}") }
      end
    end
    travel_back
  end

  def authorize!(request_key, offer_key)
    request = RegulationRequest.find(@rows[request_key])
    CareRegulation::Authorize.call(request: request, offer_id: @rows[offer_key], version: request.version,
                                   by: User.find(@rows[:regulator].id), apac: true)
  rescue StandardError => e
    e
  end

  it "duas ofertas, uma linha de grupo com saldo para uma: uma passa, a outra espera a trava da linha e termina em ceiling_exhausted" do
    holding = Queue.new
    first = Queue.new
    threads << holder = Thread.new do
      Thread.current.report_on_exception = false
      first << in_city do
        ApplicationRecord.transaction do
          FpoLine.lock.find(@rows[:line])
          holding << true
          release.pop(timeout: 10) or raise "timeout esperando release"
          authorize!(:cardiology, :cardiology_offer)
        end
      end
    end
    holding.pop(timeout: 5) or raise "a primeira não travou a linha"

    second = Queue.new
    threads << other = Thread.new do
      Thread.current.report_on_exception = false
      second << in_city { authorize!(:neurology, :neurology_offer) }
    end
    expect(other.join(0.5)).to be_nil # bloqueada pelo FOR UPDATE da linha (as ofertas são outras)

    release << true
    expect(holder.join(10)).to be(holder)
    expect(other.join(10)).to be(other)
    a = first.pop(timeout: 1)
    b = second.pop(timeout: 1)
    expect([ a, b ]).to all(be_a(Result))
    expect(a).to be_ok
    expect(b.reason).to eq(:ceiling_exhausted)
    in_city do
      expect(FpoReservation.live.where(fpo_line_id: @rows[:line]).pluck(:cents)).to eq([ 30_000 ])
      expect(RegulationRequest.where(id: [ @rows[:cardiology], @rows[:neurology] ]).pluck(:id, :status).to_h)
        .to eq(@rows[:cardiology] => "authorized", @rows[:neurology] => "pending")
      expect(RegulationAuthorization.count).to eq(1)
    end
  end
end
