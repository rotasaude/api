require "rails_helper"

# Módulo 26b, Task 8 (contrato §4; Q1, Q5, Q6, Q8, Q9, Q13, Q36; Valores 6–9;
# pré-voo A-c6, A-n3, A-n5, B2, B3; Review Focus 3 e 5): autorizar por laudo
# com o autorizador de nível superior, o teto da FPO (reserva com o
# complemento da linha), o número da faixa no momento `before` e a vida da
# reserva — fica depois da 1ª falta, passa à reautorização, sai no
# cancelamento, na negativa e no encerramento; `completed` mantém.
RSpec.describe CareRegulation::Authorize, type: :model do
  include ActiveSupport::Testing::TimeHelpers

  let(:now) { Time.zone.local(2026, 11, 10, 10, 0) }

  before do
    travel_to now
    apac_city!
    city_profile!.update!(ibge_code: "4106902")
  end

  let(:regulator) { apac_regulator! }
  let(:contracted) { external_provider! }
  let(:month) { Date.new(2026, 11, 1) }

  def laudo_offer!(code, provider: contracted, month: self.month, quantity: 5)
    offer!(provider: provider, target_type: "procedure", target_code: code, month: month, quantity: quantity)
  end

  def authorize(request, offer:, by: regulator, apac: true, **over)
    described_class.call(request: request, offer_id: offer.id, version: request.version, by: by, apac: apac, **over)
  end

  def number(digit, sequence) = Regulation::AuthorizationNumber.compose(year: 2026, fifth_digit: digit, sequence: sequence)
  def live(request) = Regulation::Reservations.live_for(request).to_a
  def payloads(name) = DomainEvent.where(name: name).order(:occurred_at).map(&:payload)

  def hemodialysis_line!(amount_cents: 1_000_000, provider: contracted, **over)
    fpo_line!(provider: provider, code: "0305010107", financing: "faec", faec_program: "040017", amount_cents: amount_cents, **over)
  end

  # Agenda no prestador externo e registra o desfecho no dia (RecordOutcome).
  def outcome!(request, result)
    at = 2.days.from_now.change(hour: 14)
    scheduled = CareRegulation::ScheduleExternal.call(request: request.reload, at: at.iso8601, place: "Clínica Contratada", notes: nil,
                                                      version: request.version, by: regulator)
    raise "agendamento recusado: #{scheduled.reason}" if scheduled.failure?

    travel_to at
    recorded = CareRegulation::RecordOutcome.call(request: request.reload, result: result, version: request.version, by: regulator)
    raise "desfecho recusado: #{recorded.reason}" if recorded.failure?

    request.reload
  end

  # Release SIGTAP ativa própria de uma competência, com um procedimento de financiamento dado.
  def financing_release!(competence, code:, financing_code:)
    release = TerminologyRelease.create!(kind: "sigtap", version: competence, source_sha256: "c" * 64, imported_by: "rspec",
                                         imported_at: Time.current, status: "importing")
    SigtapProcedure.create!(release: release, code: code, name: "HEMODIALISE (MAXIMO 3 SESSOES POR SEMANA)",
                            financing_code: financing_code, amount_sa_cents: 25_157)
    SigtapFinancing.create!(release: release, code: financing_code, name: SigtapSample::FINANCINGS.fetch(financing_code))
    release.update!(status: "active", activated_at: Time.current)
  end

  it "APAC em prestador contracted com FPO: reserva (SA+SH+SP + complemento da linha) × quantidade, número APAC-2, issued, validade de 2 competências" do
    request = laudo_request!(kind: "apac", code: "0305010107", quantity: 2)
    line = hemodialysis_line!(complement_cents_per_unit: 1_000)
    number_range!(kind: "apac", fifth_digit: "2")
    result = authorize(request, offer: laudo_offer!("0305010107"))
    expect(result).to be_ok
    authorization = result.payload.fetch(:authorization).reload
    expect(authorization).to have_attributes(
      authorization_kind: "apac", number: number("2", 1), stage: "issued", valid_from_competence: "202611",
      valid_until_competence: "202612", financing: "faec", faec_program: "040017", budget_source: nil, fpo_line_id: line.id,
      reserved_cents: (25_157 + 1_000) * 2, authorizer_professional_id: regulator.professional.id, ceiling_override_reason: nil
    )
    expect(live(request).map { |r| [ r.regulation_authorization_id, r.fpo_line_id, r.cents, r.quantity, r.competence ] })
      .to eq([ [ authorization.id, line.id, 52_314, 2, "202611" ] ])
    expect(Regulation::Reservations.balance(line)).to eq(1_000_000 - 52_314)
    expect(payloads("fpo_reservation.created"))
      .to eq([ { "fpo_reservation_id" => live(request).sole.id, "regulation_authorization_id" => authorization.id } ])
    expect(payloads("regulation_authorization.issued"))
      .to eq([ { "regulation_authorization_id" => authorization.id, "user_id" => regulator.id } ])
    expect(request.reload.status).to eq("authorized")

    json = CareRegulation::Json.request(request.reload).fetch(:authorization)
    expect(json).to include(authorization_kind: "apac", number: number("2", 1), stage: "issued", valid_from_competence: "202611",
                            valid_until_competence: "202612", financing: "faec", faec_program: "040017", reserved_cents: 52_314,
                            ceiling_overridden: false, reservation_mismatch: false)
    expect(json[:fpo_line]).to eq(id: line.id, level: "procedure", code: "0305010107", amount_cents: 1_000_000,
                                  complement_cents_per_unit: 1_000, balance_cents: 1_000_000 - 52_314)
  end

  it "OCI: faec com o programa 040086 da rubrica, linha FAEC do procedimento, dígito 7" do
    request = laudo_request!(kind: "oci", code: "0901010014")
    line = fpo_line!(provider: contracted, code: "0901010014", financing: "faec", faec_program: "040086", amount_cents: 500_000)
    number_range!(kind: "apac", fifth_digit: "7")
    result = authorize(request, offer: laudo_offer!("0901010014"))
    expect(result).to be_ok
    expect(result.payload.fetch(:authorization).reload)
      .to have_attributes(authorization_kind: "oci", number: number("7", 1), financing: "faec", faec_program: "040086",
                          fpo_line_id: line.id, reserved_cents: 22_245, valid_from_competence: "202611", valid_until_competence: "202612")
  end

  it "AIH com atributo 051: dígito 5, valid_until nulo, mac pelo financiamento 06" do
    request = laudo_request!(kind: "aih", code: "0407030026")
    number_range!(kind: "aih", fifth_digit: "5")
    result = authorize(request, offer: laudo_offer!("0407030026"))
    expect(result).to be_ok
    expect(result.payload.fetch(:authorization).reload)
      .to have_attributes(authorization_kind: "aih", number: number("5", 1), stage: "issued", financing: "mac",
                          valid_from_competence: "202611", valid_until_competence: nil, fpo_line_id: nil, reserved_cents: nil)
  end

  it "credits sem budget_source → invalid_request path budget_source; com a fonte → dígito 9" do
    request = laudo_request!(kind: "apac", code: "0305010107")
    number_range!(kind: "apac", fifth_digit: "9")
    offer = laudo_offer!("0305010107")
    refused = authorize(request, offer: offer, financing: "credits")
    expect([ refused.reason, refused.details ]).to eq([ :invalid_request, { path: "budget_source" } ])
    expect(authorize(request, offer: offer, financing: "credits", budget_source: "05").details).to eq(path: "budget_source")
    expect(RegulationAuthorization.count).to eq(0)

    result = authorize(request, offer: offer, financing: "credits", budget_source: "02")
    expect(result).to be_ok
    expect(result.payload.fetch(:authorization).reload)
      .to have_attributes(financing: "credits", budget_source: "02", faec_program: nil, number: number("9", 1))
  end

  it "financiamento inválido ou programa FAEC fora do YAML → invalid_request com o path" do
    request = laudo_request!(kind: "apac", code: "0305010107")
    offer = laudo_offer!("0305010107")
    expect(authorize(request, offer: offer, financing: "sus").details).to eq(path: "financing")
    expect(authorize(request, offer: offer, faec_program: "999999").details).to eq(path: "faec_program")
    expect(authorize(request, offer: offer, financing: 6).details).to eq(path: "financing")
  end

  it "procedimento de financiamento 01 na SIGTAP da competência da oferta → other, sem reserva (mesmo com FPO), com número" do
    financing_release!("202612", code: "0305010107", financing_code: "01")
    request = laudo_request!(kind: "apac", code: "0305010107")
    hemodialysis_line!(competence: "202612")
    number_range!(kind: "apac", fifth_digit: "2")
    result = authorize(request, offer: laudo_offer!("0305010107", month: Date.new(2026, 12, 1)))
    expect(result).to be_ok
    expect(result.payload.fetch(:authorization).reload)
      .to have_attributes(financing: "other", faec_program: nil, fpo_line_id: nil, reserved_cents: nil, number: number("2", 1),
                          valid_from_competence: "202612", valid_until_competence: "202701")
    expect(FpoReservation.count).to eq(0)
  end

  describe "oferta do tipo por laudo (Q13)" do
    it "a do mês +2 é aceita (SIGTAP: só a release anterior → usa a anterior); +3 → invalid_offer" do
      number_range!(kind: "apac", fifth_digit: "2")
      request = laudo_request!(kind: "apac", code: "0305010107")
      expect(authorize(request, offer: laudo_offer!("0305010107", month: Date.new(2027, 2, 1))).reason).to eq(:invalid_offer)
      result = authorize(request, offer: laudo_offer!("0305010107", month: Date.new(2027, 1, 1)))
      expect(result).to be_ok
      expect(result.payload.fetch(:authorization).reload)
        .to have_attributes(financing: "faec", faec_program: "040017", valid_from_competence: "202701", valid_until_competence: "202702")
    end

    it "pedido BPA com oferta do mês seguinte → invalid_offer" do
      request = regulation_request!
      expect(authorize(request, offer: offer!(provider: contracted, month: Date.new(2026, 12, 1))).reason).to eq(:invalid_offer)
    end

    it "laudo com o interruptor desligado → invalid_target path authorization_kind" do
      request = laudo_request!(kind: "apac", code: "0305010107")
      refused = authorize(request, offer: laudo_offer!("0305010107"), apac: false)
      expect([ refused.reason, refused.details ]).to eq([ :invalid_target, { path: "authorization_kind" } ])
    end
  end

  describe "autorizador (Q1)" do
    it "o solicitante autorizando → authorizer_not_allowed" do
      unit = create_unit("UBS Solicitante #{SecureRandom.hex(2)}")
      doctor = doctor!(unit)
      request = laudo_request!(kind: "apac", code: "0305010107", unit: unit, doctor: doctor)
      expect(authorize(request, offer: laudo_offer!("0305010107"), by: doctor).reason).to eq(:authorizer_not_allowed)
    end

    it "autorizador com vínculo só de CBO 322205 (ou sem profissional) → authorizer_not_allowed" do
      request = laudo_request!(kind: "apac", code: "0305010107")
      offer = laudo_offer!("0305010107")
      expect(authorize(request, offer: offer, by: apac_regulator!(cbo: "322205")).reason).to eq(:authorizer_not_allowed)
      expect(authorize(request, offer: offer, by: care_regulator!).reason).to eq(:authorizer_not_allowed)
      expect(request.reload.status).to eq("pending")
    end
  end

  describe "teto (Q9)" do
    let(:request) { laudo_request!(kind: "apac", code: "0305010107") }
    let(:offer) { laudo_offer!("0305010107") }
    let!(:range) { number_range!(kind: "apac", fifth_digit: "2", first: 1, last: 2) }

    it "sem saldo → ceiling_exhausted, nada gravado e número não consumido" do
      hemodialysis_line!(amount_cents: 25_156)
      expect(authorize(request, offer: offer).reason).to eq(:ceiling_exhausted)
      expect(request.reload).to have_attributes(status: "pending", version: 2)
      expect([ RegulationAuthorization.count, FpoReservation.count, range.reload.next_number ]).to eq([ 0, 0, 1 ])
      expect(DomainEvent.where(name: %w[fpo_reservation.created regulation_authorization.issued])).to be_empty
    end

    # Q37: o teto vale só com linha da FPO do financiamento ESCOLHIDO (MAC; FAEC
    # do programa; créditos) na competência; sem ela, fora do teto e sem reserva.
    it "Q37: só linha MAC (grupo) e o pedido FAEC → fora do teto, sem reserva, com número" do
      fpo_line!(provider: contracted, code: "03", level: "group", financing: "mac", amount_cents: 1_000_000)
      result = authorize(request, offer: offer)
      expect(result).to be_ok
      expect(result.payload.fetch(:authorization).reload)
        .to have_attributes(financing: "faec", fpo_line_id: nil, reserved_cents: nil, number: number("2", 1))
      expect(FpoReservation.count).to eq(0)
    end

    it "Q37: só linha FAEC → o pedido MAC é autorizado sem reserva" do
      hemodialysis_line!
      result = authorize(request, offer: offer, financing: "mac")
      expect(result).to be_ok
      expect(result.payload.fetch(:authorization).reload).to have_attributes(financing: "mac", fpo_line_id: nil, reserved_cents: nil)
      expect(FpoReservation.count).to eq(0)
    end

    it "Q37: linha FAEC de outro programa → fora do teto" do
      fpo_line!(provider: contracted, code: "0305010107", financing: "faec", faec_program: "040086", amount_cents: 1)
      result = authorize(request, offer: offer)
      expect(result).to be_ok
      expect(result.payload.fetch(:authorization).reload).to have_attributes(faec_program: "040017", fpo_line_id: nil)
    end

    it "Q37: linha MAC sem saldo e o pedido MAC → ceiling_exhausted; linha MAC de outro grupo também (há programação MAC)" do
      fpo_line!(provider: contracted, code: "02", level: "group", financing: "mac", amount_cents: 1_000_000)
      expect(authorize(request, offer: offer, financing: "mac").reason).to eq(:ceiling_exhausted)
      fpo_line!(provider: contracted, code: "03", level: "group", financing: "mac", amount_cents: 25_156)
      expect(authorize(request, offer: offer, financing: "mac").reason).to eq(:ceiling_exhausted)
      expect([ RegulationAuthorization.count, FpoReservation.count, range.reload.next_number ]).to eq([ 0, 0, 1 ])
    end

    it "com motivo e step-up passa e marca ceiling_overridden (o motivo nunca sai); sem step-up → mfa_required" do
      line = hemodialysis_line!(amount_cents: 10_000)
      reason = "Paciente em diálise de urgência com vaga confirmada"
      expect(authorize(request, offer: offer, ceiling_override_reason: reason).reason).to eq(:mfa_required)
      expect(authorize(request, offer: offer, ceiling_override_reason: "curto").details).to eq(path: "ceiling_override_reason")
      expect(RegulationAuthorization.count).to eq(0)

      result = authorize(request, offer: offer, ceiling_override_reason: reason, step_up: true)
      expect(result).to be_ok
      authorization = result.payload.fetch(:authorization).reload
      expect(authorization).to have_attributes(ceiling_override_reason: reason, fpo_line_id: line.id, reserved_cents: 25_157)
      expect(Regulation::Reservations.balance(line)).to eq(10_000 - 25_157)
      json = CareRegulation::Json.request(request.reload)
      expect(json.dig(:authorization, :ceiling_overridden)).to be(true)
      expect(json.to_json).not_to include("urgência")
      expect(DomainEvent.where("payload::text LIKE ?", "%urgência%")).to be_empty
    end

    it "motivo do teto enviado com saldo é ignorado (nem gravado)" do
      hemodialysis_line!
      result = authorize(request, offer: offer, ceiling_override_reason: "Motivo enviado sem necessidade", step_up: true)
      expect(result.payload.fetch(:authorization).reload.ceiling_override_reason).to be_nil
    end

    it "prestador sem FPO na competência → sem reserva, com número" do
      hemodialysis_line!(competence: "202612")
      result = authorize(request, offer: offer)
      expect(result.payload.fetch(:authorization).reload).to have_attributes(fpo_line_id: nil, reserved_cents: nil, number: number("2", 1))
      expect(FpoReservation.count).to eq(0)
    end

    it "prestador ppi → sem número, sem estágio e sem reserva" do
      ppi = external_provider!(kind: "ppi")
      result = authorize(request, offer: laudo_offer!("0305010107", provider: ppi))
      expect(result.payload.fetch(:authorization).reload)
        .to have_attributes(number: nil, stage: nil, fpo_line_id: nil, financing: "faec", valid_from_competence: "202611")
      expect(range.reload.next_number).to eq(1)
    end

    it "momento after → awaiting_review sem número (a reserva sai)" do
      RegulationApacSetting.current.update!(authorization_moment: "after", version: 2)
      line = hemodialysis_line!
      result = authorize(request, offer: offer)
      expect(result.payload.fetch(:authorization).reload).to have_attributes(stage: "awaiting_review", number: nil, fpo_line_id: line.id)
      expect([ range.reload.next_number, payloads("regulation_authorization.issued") ]).to eq([ 1, [] ])
    end

    it "faixa esgotada → number_range_exhausted e a reserva desfeita" do
      hemodialysis_line!
      2.times { Regulation::AuthorizationNumber.next!(kind: "apac", fifth_digit: "2", today: now.to_date) }
      expect(authorize(request, offer: offer).reason).to eq(:number_range_exhausted)
      expect(request.reload).to have_attributes(status: "pending", version: 2)
      expect([ RegulationAuthorization.count, FpoReservation.count ]).to eq([ 0, 0 ])
      expect(DomainEvent.where(name: "fpo_reservation.created")).to be_empty
    end

    it "cidade sem IBGE → settings_missing (Q36), sem consumir número nem reservar teto" do
      hemodialysis_line!
      CityProfile.current.update!(ibge_code: nil)
      expect(authorize(request, offer: offer).reason).to eq(:settings_missing)
      expect([ RegulationAuthorization.count, FpoReservation.count, range.reload.next_number ]).to eq([ 0, 0, 1 ])
    end
  end

  describe "BPA com o interruptor (Q5, Q9)" do
    let(:bpa_regulator) { care_regulator! }

    it "por especialidade com FPO → reserva pelo SIGTAP do specialty_sigtap; interruptor desligado → como hoje" do
      RegulationRndsSetting.current.update!(specialty_sigtap: { "225120" => "0204030030" })
      line = fpo_line!(provider: contracted, code: "02", level: "group", financing: "mac", amount_cents: 100_000)
      offer = offer!(provider: contracted)
      first = regulation_request!
      result = authorize(first, offer: offer, by: bpa_regulator)
      expect(result).to be_ok
      expect(result.payload.fetch(:authorization).reload)
        .to have_attributes(authorization_kind: "bpa", number: nil, stage: nil, financing: "mac", fpo_line_id: line.id,
                            reserved_cents: 2_250, authorizer_professional_id: nil)
      expect(Regulation::Reservations.balance(line)).to eq(100_000 - 2_250)

      second = regulation_request!
      off = authorize(second, offer: offer, by: bpa_regulator, apac: false, financing: "credits")
      expect(off).to be_ok
      expect(off.payload.fetch(:authorization).reload).to have_attributes(financing: nil, fpo_line_id: nil, reserved_cents: nil)
      expect(FpoReservation.count).to eq(1)
      expect(CareRegulation::Json.request(second.reload).fetch(:authorization))
        .to include(financing: nil, reserved_cents: nil, fpo_line: nil, ceiling_overridden: false, number: nil)
    end

    # Fix round 1 (leak da Task 8): reserva feita com o interruptor ligado e
    # reautorização com ele desligado — a viva antiga sai junto da autorização
    # nova (nunca antes de uma recusa, Q9).
    it "1ª falta → reautorizar com o interruptor desligado devolve a reserva antiga; a recusa antes não devolve" do
      RegulationRndsSetting.current.update!(specialty_sigtap: { "225120" => "0204030030" })
      line = fpo_line!(provider: contracted, code: "02", level: "group", financing: "mac", amount_cents: 100_000)
      offer = offer!(provider: contracted)
      request = regulation_request!
      expect(authorize(request, offer: offer, by: bpa_regulator)).to be_ok
      first = live(request).sole
      expect(outcome!(request, "missed")).to have_attributes(status: "pending", misses: 1)
      expect(live(request)).to eq([ first ])

      refused = authorize(request.reload, offer: offer, by: bpa_regulator, apac: false, color: "red")
      expect(refused.reason).to eq(:color_reason_required)
      expect(live(request)).to eq([ first ])
      expect(payloads("fpo_reservation.released")).to eq([])

      expect(authorize(request.reload, offer: offer, by: bpa_regulator, apac: false)).to be_ok
      expect(live(request)).to be_empty
      expect(first.reload.released_at).to be_present
      expect(Regulation::Reservations.balance(line)).to eq(100_000)
      expect(payloads("fpo_reservation.released").map { |p| p["fpo_reservation_id"] }).to eq([ first.id ])
    end
  end

  describe "vida da reserva (Q9; Review Focus 3)" do
    let(:request) { laudo_request!(kind: "apac", code: "0305010107") }
    let(:offer) { laudo_offer!("0305010107") }

    before { number_range!(kind: "apac", fifth_digit: "2") }

    it "cancelar devolve a reserva (e a cota)" do
      line = hemodialysis_line!
      expect(authorize(request, offer: offer)).to be_ok
      reservation = live(request).sole
      cancelled = CareRegulation::Decide.call(request: request.reload, decision: "cancel", reason: "Paciente mudou de cidade",
                                              version: request.version, by: regulator)
      expect(cancelled).to be_ok
      expect(reservation.reload.released_at).to eq(Time.current)
      expect(Regulation::Reservations.balance(line)).to eq(1_000_000)
      expect(request.authorizations.sole).to have_attributes(release_reason: "cancelled", number: number("2", 1))
      expect(payloads("fpo_reservation.released"))
        .to eq([ { "fpo_reservation_id" => reservation.id, "regulation_authorization_id" => reservation.regulation_authorization_id } ])
    end

    it "1ª falta mantém a reserva; reautorizar transfere sem conferir saldo e tira número novo; 2ª falta (closed) devolve" do
      line = hemodialysis_line!(amount_cents: 25_157)
      expect(authorize(request, offer: offer)).to be_ok
      first = live(request).sole
      expect(Regulation::Reservations.balance(line)).to eq(0)

      expect(outcome!(request, "missed")).to have_attributes(status: "pending", misses: 1)
      expect(live(request)).to eq([ first ])

      result = authorize(request.reload, offer: offer)
      expect(result).to be_ok
      second_authorization = result.payload.fetch(:authorization).reload
      expect(second_authorization).to have_attributes(number: number("2", 2), fpo_line_id: line.id, reserved_cents: 25_157)
      second = live(request).sole
      expect(second).to have_attributes(regulation_authorization_id: second_authorization.id, fpo_line_id: line.id, cents: 25_157,
                                        competence: "202611")
      expect(first.reload).to have_attributes(moved_to_reservation_id: second.id, released_at: nil)
      expect(Regulation::Reservations.balance(line)).to eq(0)
      expect(request.authorizations.first.reload.number).to eq(number("2", 1))

      expect(outcome!(request, "missed")).to have_attributes(status: "closed", misses: 2)
      expect(second.reload.released_at).to be_present
      expect(Regulation::Reservations.balance(line)).to eq(25_157)
    end

    it "reautorizar noutra linha (outro prestador) devolve a antiga e reserva pelo teto da nova" do
      old_line = hemodialysis_line!
      expect(authorize(request, offer: offer)).to be_ok
      outcome!(request, "missed")
      other = external_provider!
      new_line = hemodialysis_line!(provider: other, amount_cents: 30_000)
      expect(authorize(request.reload, offer: laudo_offer!("0305010107", provider: other))).to be_ok
      expect(live(request).map(&:fpo_line_id)).to eq([ new_line.id ])
      expect(Regulation::Reservations.balance(old_line)).to eq(1_000_000)
      expect(Regulation::Reservations.balance(new_line)).to eq(30_000 - 25_157)
    end

    # Fix round 1 (Q9): a recusa não pode devolver a reserva viva — o pedido segue aberto.
    it "1ª falta → reautorizar noutra linha sem saldo → ceiling_exhausted; a reserva antiga segue viva, sem fpo_reservation.released" do
      old_line = hemodialysis_line!
      expect(authorize(request, offer: offer)).to be_ok
      outcome!(request, "missed")
      first = live(request).sole
      other = external_provider!
      hemodialysis_line!(provider: other, amount_cents: 10_000)
      other_offer = laudo_offer!("0305010107", provider: other)
      expect(authorize(request.reload, offer: other_offer).reason).to eq(:ceiling_exhausted)
      expect(live(request)).to eq([ first ])
      expect(first.reload).to have_attributes(released_at: nil, moved_to_reservation_id: nil)
      expect(Regulation::Reservations.balance(old_line)).to eq(1_000_000 - 25_157)
      expect(payloads("fpo_reservation.released")).to eq([])
      expect(request.reload).to have_attributes(status: "pending", misses: 1)

      # O mesmo com o motivo do teto sem step-up (mfa_required).
      refused = authorize(request, offer: other_offer, ceiling_override_reason: "Paciente em diálise de urgência com vaga confirmada")
      expect(refused.reason).to eq(:mfa_required)
      expect(live(request)).to eq([ first ])
      expect(Regulation::Reservations.balance(old_line)).to eq(1_000_000 - 25_157)
      expect(payloads("fpo_reservation.released")).to eq([])

      # Com step-up passa: só então a antiga é devolvida, junto da autorização nova.
      expect(authorize(request, offer: other_offer, ceiling_override_reason: "Paciente em diálise de urgência com vaga confirmada",
                                step_up: true)).to be_ok
      expect(first.reload.released_at).to be_present
      expect(payloads("fpo_reservation.released").map { |p| p["fpo_reservation_id"] }).to eq([ first.id ])
    end

    it "1ª falta → reautorizar noutra linha com faixa esgotada → number_range_exhausted; a reserva antiga segue viva" do
      hemodialysis_line!
      expect(authorize(request, offer: offer)).to be_ok
      outcome!(request, "missed")
      first = live(request).sole
      other = external_provider!
      hemodialysis_line!(provider: other)
      AuthorizationNumberRange.update_all(active: false) # sem faixa utilizável
      expect(authorize(request.reload, offer: laudo_offer!("0305010107", provider: other)).reason).to eq(:number_range_exhausted)
      expect(first.reload).to have_attributes(released_at: nil, moved_to_reservation_id: nil)
      expect(payloads("fpo_reservation.released")).to eq([])
    end

    # Fix round 1 (leak da Task 8): pending depois da 1ª falta → regulado pelo
    # estado (MarkExternal) devolve a reserva viva.
    it "1ª falta → marcar como regulado pelo estado (external) devolve a reserva" do
      line = hemodialysis_line!
      expect(authorize(request, offer: offer)).to be_ok
      reservation = live(request).sole
      outcome!(request, "missed")
      marked = CareRegulation::MarkExternal.call(request: request.reload, system: "sisreg", number: "123456789",
                                                 version: request.version, by: regulator)
      expect(marked).to be_ok
      expect(request.reload.status).to eq("external")
      expect(live(request)).to be_empty
      expect(reservation.reload.released_at).to be_present
      expect(Regulation::Reservations.balance(line)).to eq(1_000_000)
    end

    it "negar o pedido pending depois da 1ª falta devolve a reserva (A-n5)" do
      line = hemodialysis_line!
      expect(authorize(request, offer: offer)).to be_ok
      outcome!(request, "missed")
      denied = CareRegulation::Decide.call(request: request.reload, decision: "deny", reason: "Paciente sem indicação após reavaliação",
                                           version: request.version, by: regulator)
      expect(denied).to be_ok
      expect(live(request)).to be_empty
      expect(Regulation::Reservations.balance(line)).to eq(1_000_000)
    end

    it "completed mantém a reserva (o valor foi usado)" do
      line = hemodialysis_line!
      expect(authorize(request, offer: offer)).to be_ok
      expect(outcome!(request, "completed").status).to eq("completed")
      expect(live(request).size).to eq(1)
      expect(Regulation::Reservations.balance(line)).to eq(1_000_000 - 25_157)
    end
  end

  # A-n5: o cancelamento pelo 17 com a vaga consumida por falta não devolve a
  # cota, mas devolve a reserva (BPA por especialidade com FPO na rede própria).
  describe "rede própria (AppointmentSync)" do
    before { tick_regulation_events! }

    it "falta + remarcação + cancelamento pelo cidadão → cancelled: a cota fica usada e a reserva volta" do
      unit = create_unit("Centro de Especialidades #{SecureRandom.hex(3)}")
      provider = own_provider!(unit)
      line = fpo_line!(provider: provider, code: "03", level: "group", financing: "mac", amount_cents: 1_000_000)
      request = regulation_request!
      expect(authorize(request, offer: offer!(provider: provider), by: regulation_regulator!)).to be_ok
      expect(live(request).size).to eq(1)
      appointment_request = AppointmentRequest.find(request.reload.appointment_request_id)

      first = schedule_regulated!(appointment_request, at: 2.days.from_now.change(hour: 9))
      no_show!(first)
      second = schedule_regulated!(appointment_request, at: 3.days.from_now.change(hour: 9))
      expect(CareRegulation::AppointmentSync.call(appointment_request_id: request.reload.appointment_request_id)).to eq("scheduled")
      expect(Appointments::CancelByCitizen.call(appointment: second.reload, reason: "Não consigo ir nesse dia")).to be_ok
      expect(CareRegulation::AppointmentSync.call(appointment_request_id: appointment_request.id)).to eq("cancelled")
      expect(request.reload).to have_attributes(status: "cancelled", misses: 1)
      expect(request.authorizations.sole).to have_attributes(released_at: nil)
      expect(live(request)).to be_empty
      expect(Regulation::Reservations.balance(line)).to eq(1_000_000)
    end
  end
end
