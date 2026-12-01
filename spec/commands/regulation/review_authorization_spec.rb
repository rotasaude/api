require "rails_helper"

# Módulo 26b, Task 9 (contrato §5; Q10, Q36; pré-voo B2, B7, A-c6, A-c14,
# A-n8): a revisão da autorização criada `awaiting_review` no modo "autorizar
# depois" — `issue` tira o número da faixa (5º dígito do financiamento gravado
# e dos atributos na release de valid_from_competence); `deny` exige motivo,
# grava o andamento `review_denied` (cifrado, sem evento de pedido), devolve a
# reserva de teto e publica regulation_authorization.review_denied. Nenhuma
# recusa grava nada (Q9).
RSpec.describe Regulation::ReviewAuthorization, type: :model do
  include ActiveSupport::Testing::TimeHelpers

  let(:now) { Time.zone.local(2026, 11, 10, 10, 0) }
  let(:reason) { "Atendimento não comprovado pelo prestador" }

  before do
    travel_to now
    apac_city!
    city_profile!.update!(ibge_code: "4106902")
    RegulationApacSetting.current.update!(authorization_moment: "after", version: 2)
  end

  let(:regulator) { apac_regulator! }
  let(:reviewer) { apac_regulator! }
  let(:contracted) { external_provider! }
  let!(:line) { fpo_line!(provider: contracted, code: "0305010107", financing: "faec", faec_program: "040017", amount_cents: 1_000_000) }
  let!(:range) { number_range!(kind: "apac", fifth_digit: "2", first: 1, last: 2) }

  def number(digit, sequence) = Regulation::AuthorizationNumber.compose(year: 2026, fifth_digit: digit, sequence: sequence)
  def live(request) = Regulation::Reservations.live_for(request).to_a
  def payloads(name) = DomainEvent.where(name: name).order(:occurred_at).map(&:payload)

  # Pedido por laudo autorizado no modo `after`: awaiting_review, sem número, com a reserva.
  def awaiting!(month: Date.new(2026, 11, 1), financing: nil, **opts)
    request = laudo_request!(kind: "apac", code: "0305010107", **opts)
    offer = CareOffer.find_by(care_provider: contracted, target_type: "procedure", target_code: "0305010107", month: month) ||
            offer!(provider: contracted, target_type: "procedure", target_code: "0305010107", month: month, quantity: 10)
    result = CareRegulation::Authorize.call(request: request, offer_id: offer.id, version: request.version, by: regulator, apac: true,
                                            financing: financing)
    raise "autorização recusada: #{result.reason}" if result.failure?

    authorization = result.payload.fetch(:authorization).reload
    raise "fora de awaiting_review" unless authorization.stage == "awaiting_review" && authorization.number.nil?

    [ request.reload, authorization ]
  end

  def review(authorization, decision, request:, by: reviewer, reason: nil, version: request.reload.version)
    described_class.call(authorization: authorization, decision: decision, reason: reason, version: version, by: by)
  end

  it "issue tira o número e publica issued; a reserva fica e a versão do pedido sobe" do
    request, authorization = awaiting!
    version = request.version
    result = review(authorization, "issue", request: request)
    expect(result).to be_ok
    expect(authorization.reload).to have_attributes(number: number("2", 1), stage: "issued", released_at: nil)
    expect(request.reload).to have_attributes(status: "authorized", version: version + 1)
    expect(range.reload.next_number).to eq(2)
    expect(payloads("regulation_authorization.issued"))
      .to eq([ { "regulation_authorization_id" => authorization.id, "user_id" => reviewer.id } ])
    expect(live(request).size).to eq(1)
    expect(CareRegulation::Json.request(request.reload).fetch(:authorization)).to include(number: number("2", 1), stage: "issued")
  end

  describe "5º dígito pela release de valid_from_competence (A-c6)" do
    # Release SIGTAP ativa da competência com o principal e o atributo dado.
    def attribute_release!(competence, attribute)
      release = TerminologyRelease.create!(kind: "sigtap", version: competence, source_sha256: "d" * 64, imported_by: "rspec",
                                           imported_at: Time.current, status: "importing")
      SigtapProcedure.create!(release: release, code: "0305010107", name: "HEMODIALISE (MAXIMO 3 SESSOES POR SEMANA)",
                              financing_code: "06", amount_sa_cents: 25_157)
      SigtapProcedureAttribute.create!(release: release, procedure_code: "0305010107", attribute_code: attribute)
      SigtapFinancing.create!(release: release, code: "06", name: SigtapSample::FINANCINGS.fetch("06"))
      release.update!(status: "active", activated_at: Time.current)
    end

    it "só a release do mês anterior → usa a anterior (dígito 2); release da competência com 052 → dígito 6" do
      number_range!(kind: "apac", fifth_digit: "6")
      request, authorization = awaiting!(month: Date.new(2026, 12, 1), financing: "mac")
      other_request, other = awaiting!(month: Date.new(2026, 12, 1), financing: "mac")
      expect([ authorization.valid_from_competence, authorization.financing ]).to eq([ "202612", "mac" ])
      # Release posterior à competência não conta: 202612 cai na 202611 (sem 052).
      attribute_release!("202701", "052")
      expect(review(authorization, "issue", request: request)).to be_ok
      expect(authorization.reload.number).to eq(number("2", 1))

      attribute_release!("202612", "052")
      expect(review(other, "issue", request: other_request)).to be_ok
      expect(other.reload.number).to eq(number("6", 1))
    end
  end

  it "deny sem motivo → path reason; com motivo devolve a reserva e publica review_denied (andamento cifrado, sem evento de pedido)" do
    request, authorization = awaiting!
    version = request.version
    expect(review(authorization, "deny", request: request).details).to eq(path: "reason")
    expect(review(authorization, "deny", request: request, reason: "curto").details).to eq(path: "reason")
    expect(review(authorization, "deny", request: request, reason: 42).details).to eq(path: "reason")
    expect(authorization.reload.stage).to eq("awaiting_review")

    result = review(authorization, "deny", request: request, reason: "  #{reason}  ")
    expect(result).to be_ok
    expect(authorization.reload).to have_attributes(stage: "review_denied", number: nil, released_at: nil, release_reason: nil)
    expect(request.reload).to have_attributes(status: "authorized", version: version + 1)
    expect(live(request)).to be_empty
    expect(Regulation::Reservations.balance(line)).to eq(1_000_000)
    expect(range.reload.next_number).to eq(1)

    # Relógio parado: o andamento tem o mesmo created_at; procura pela situação.
    event = request.events.reload.find { |e| e.status == "review_denied" }
    expect([ event.status, event.reason, event.by_user_id ]).to eq([ "review_denied", reason, reviewer.id ])
    expect(event.read_attribute_before_type_cast("reason")).not_to include("comprovado")
    expect(payloads("regulation_authorization.review_denied"))
      .to eq([ { "regulation_authorization_id" => authorization.id, "user_id" => reviewer.id } ])
    expect(payloads("fpo_reservation.released").size).to eq(1)
    expect(DomainEvent.where(name: "regulation_request.review_denied")).to be_empty
    expect(DomainEvent.where("payload::text LIKE ?", "%comprovado%")).to be_empty
    # A vaga da oferta segue usada (o atendimento aconteceu): a autorização não é liberada.
    expect(CareRegulation::Quota.used([ authorization.care_offer_id ]).fetch(authorization.care_offer_id)).to eq(1)
    json = CareRegulation::Json.request(request.reload)
    expect(json.fetch(:events).find { |e| e[:status] == "review_denied" }).to include(reason: nil)
    expect(json.to_json).not_to include("comprovado")
  end

  it "revisar issued (ou já negada) → invalid_transition, sem gravar nada" do
    request, authorization = awaiting!
    expect(review(authorization, "issue", request: request)).to be_ok
    expect(review(authorization, "issue", request: request).reason).to eq(:invalid_transition)
    expect(review(authorization, "deny", request: request, reason: reason).reason).to eq(:invalid_transition)
    expect([ range.reload.next_number, live(request).size, authorization.reload.stage ]).to eq([ 2, 1, "issued" ])

    denied_request, denied = awaiting!
    expect(review(denied, "deny", request: denied_request, reason: reason)).to be_ok
    expect(review(denied, "issue", request: denied_request).reason).to eq(:invalid_transition)
    expect(range.reload.next_number).to eq(2)

    RegulationApacSetting.current.update!(authorization_moment: "before", version: 3)
    before_request = laudo_request!(kind: "apac", code: "0305010107")
    offer = CareOffer.find_by!(care_provider: contracted, target_code: "0305010107", month: Date.new(2026, 11, 1))
    issued = CareRegulation::Authorize.call(request: before_request, offer_id: offer.id, version: before_request.version, by: regulator,
                                            apac: true).payload.fetch(:authorization)
    expect(review(issued, "issue", request: before_request).reason).to eq(:invalid_transition)
  end

  it "autorização consumida por uma falta (pedido de volta a pending) ou de pedido cancelado → invalid_transition" do
    request, authorization = awaiting!
    # O outro antes da falta: o pedido de volta a pending ficaria à frente dele na fila.
    other_request, other = awaiting!
    at = 2.days.from_now.change(hour: 14)
    CareRegulation::ScheduleExternal.call(request: request, at: at.iso8601, place: "Clínica Contratada", notes: nil,
                                          version: request.version, by: regulator)
    travel_to at
    missed = CareRegulation::RecordOutcome.call(request: request.reload, result: "missed", version: request.version, by: regulator)
    raise "falta recusada: #{missed.reason}" if missed.failure?

    expect(request.reload.status).to eq("pending")
    expect(review(authorization, "issue", request: request).reason).to eq(:invalid_transition)

    cancelled = CareRegulation::Decide.call(request: other_request, decision: "cancel", reason: "Paciente mudou de cidade",
                                            version: other_request.version, by: regulator)
    raise "cancelamento recusado: #{cancelled.reason}" if cancelled.failure?

    expect(review(other, "deny", request: other_request, reason: reason).reason).to eq(:invalid_transition)
    expect(described_class.awaiting.pluck(:id)).to be_empty
  end

  it "o próprio solicitante → authorizer_not_allowed (e quem não tem nível superior), sem gravar nada" do
    unit = create_unit("UBS Solicitante #{SecureRandom.hex(2)}")
    doctor = doctor!(unit)
    request, authorization = awaiting!(unit: unit, doctor: doctor)
    expect(review(authorization, "issue", request: request, by: doctor).reason).to eq(:authorizer_not_allowed)
    expect(review(authorization, "deny", request: request, by: apac_regulator!(cbo: "322205"), reason: reason).reason)
      .to eq(:authorizer_not_allowed)
    expect([ authorization.reload.stage, range.reload.next_number, live(request).size ]).to eq([ "awaiting_review", 1, 1 ])
    expect(request.events.reload.map(&:status)).not_to include("review_denied")
  end

  it "versão velha → stale_version; decisão e versão inválidas → invalid_request com o path" do
    request, authorization = awaiting!
    expect(review(authorization, "issue", request: request, version: request.version - 1).reason).to eq(:stale_version)
    expect(review(authorization, "approve", request: request).details).to eq(path: "decision")
    expect(review(authorization, "issue", request: request, version: "3").details).to eq(path: "version")
    expect([ authorization.reload.stage, range.reload.next_number ]).to eq([ "awaiting_review", 1 ])
  end

  it "cidade sem IBGE → settings_missing (Q36), sem consumir número; deny segue valendo" do
    request, authorization = awaiting!
    CityProfile.current.update!(ibge_code: nil)
    version = request.version
    expect(review(authorization, "issue", request: request).reason).to eq(:settings_missing)
    expect([ authorization.reload.stage, range.reload.next_number, request.reload.version ]).to eq([ "awaiting_review", 1, version ])
    expect(review(authorization, "deny", request: request, reason: reason)).to be_ok
  end

  it "faixa esgotada → number_range_exhausted, nada gravado (estágio, versão, eventos)" do
    request, authorization = awaiting!
    2.times { Regulation::AuthorizationNumber.next!(kind: "apac", fifth_digit: "2", today: now.to_date) }
    version = request.version
    result = review(authorization, "issue", request: request)
    expect(result.reason).to eq(:number_range_exhausted)
    expect(authorization.reload).to have_attributes(stage: "awaiting_review", number: nil)
    expect(request.reload.version).to eq(version)
    expect(DomainEvent.where(name: "regulation_authorization.issued")).to be_empty
    expect(live(request).size).to eq(1)
  end

  # Task 10 (pré-voo A-n7, A-n8; §5 "deny: os procedimentos realizados viram
  # BPA-I"): a negativa recalcula a crítica dos realizados ligados em
  # competência aberta — o secundário da OCI negada deixa de ser
  # oci_secondary_active; competência fechada fica para a reabertura.
  describe "recálculo dos realizados ligados (Task 10)" do
    let(:unit) { create_unit("Policlínica #{SecureRandom.hex(3)}", kind: "other", cnes: regulation_cnes) }
    let(:own) { own_provider!(unit) }
    let(:performer) { doctor!(unit) }

    before do
      fpo_line!(provider: own, code: "0901010014", financing: "faec", faec_program: "040086", amount_cents: 500_000)
      number_range!(kind: "apac", fifth_digit: "7")
    end

    def oci_awaiting!(citizen: nil, month: Date.new(2026, 11, 1))
      request = laudo_request!(kind: "oci", code: "0901010014", citizen: citizen)
      offer = CareOffer.find_by(care_provider: own, target_code: "0901010014", month: month) ||
              offer!(provider: own, target_type: "procedure", target_code: "0901010014", month: month, quantity: 10)
      result = CareRegulation::Authorize.call(request: request, offer_id: offer.id, version: request.version, by: regulator, apac: true)
      raise "autorização recusada: #{result.reason}" if result.failure?

      request.patient.update!(BillingHelpers::DEMOGRAPHICS)
      [ request.reload, result.payload.fetch(:authorization).reload ]
    end

    def record!(request, code, on: Date.new(2026, 11, 12))
      Billing::Record.insert!(patient: request.patient, establishment: Billing::Establishment.for_unit(unit), professional: performer,
                              cbo_code: "225125", source: "manual", performed_on: on, sigtap_code: code,
                              quantity: 1, cid10: nil, character: "elective", recorded_by: performer).reload
    end

    it "OCI negada na revisão → secundário faturável (competência aberta); competência fechada não muda" do
      request, authorization = oci_awaiting!
      expect(authorization.stage).to eq("awaiting_review")
      consultation = record!(request, "0301010072")
      expect(consultation).to have_attributes(regulation_authorization_id: authorization.id, billable: false,
                                              blocking_reasons: %w[oci_secondary_active])
      # Outra competência (202612, ainda na validade), fechada.
      exam = record!(request, "0204030030", on: Date.new(2026, 12, 2))
      expect(exam.billing_competence).to eq("202612")
      exam.billing_period.update_columns(status: "closed", closed_at: Time.current, closed_by_user_id: reviewer.id, version: 1)
      exam_before = exam.reload.blocking_reasons
      expect(exam_before).to include("oci_secondary_active")

      expect(review(authorization, "deny", request: request, reason: reason)).to be_ok
      expect(consultation.reload).to have_attributes(billable: true, blocking_reasons: [])
      expect(exam.reload.blocking_reasons).to eq(exam_before)
      expect(Regulation::OciBlock.active?(exam)).to be(false)
    end

    # Fix round 1 (Minor 1): competência aberta = a crítica da gravação
    # (closing: false) — raça/cor e endereço só entram no fechamento (D-U1).
    it "o recálculo da negativa não acrescenta os motivos só do fechamento (raça/cor, endereço)" do
      request, authorization = oci_awaiting!
      request.patient.update_columns(race_color: nil, address_zip: nil, address_street: nil, address_district: nil)
      consultation = record!(request, "0301010072")
      expect(consultation.blocking_reasons).to eq(%w[oci_secondary_active])
      expect(review(authorization, "deny", request: request, reason: reason)).to be_ok
      expect(consultation.reload).to have_attributes(billable: true, blocking_reasons: [])
    end

    # Q45 (fix round 1 da Task 12; substitui o exemplo do fix round 2 da Task
    # 10): só a unidade executante ocupa vaga — o realizado em outra unidade
    # vai ao BPA-I dela desde a gravação, e a negativa não o muda.
    it "Q45: o realizado em outra unidade nunca bloqueia; segue faturável depois da negativa" do
      request, authorization = oci_awaiting!
      elsewhere = create_unit("Outra #{SecureRandom.hex(3)}", kind: "other", cnes: regulation_cnes)
      loose = Billing::Record.insert!(patient: request.patient, establishment: Billing::Establishment.for_unit(elsewhere),
                                      professional: doctor!(elsewhere), cbo_code: "225125", source: "manual",
                                      performed_on: Date.new(2026, 11, 12), sigtap_code: "0301010072", quantity: 1, cid10: nil,
                                      character: "elective", recorded_by: performer).reload
      expect(loose).to have_attributes(regulation_authorization_id: nil, billable: true, blocking_reasons: [])
      expect(review(authorization, "deny", request: request, reason: reason)).to be_ok
      expect(loose.reload).to have_attributes(billable: true, blocking_reasons: [])
    end

    # Task 11 (ruling do controlador): a negativa recalcula todo realizado do
    # paciente com o código dos secundários, em competência aberta — a
    # simulação de vagas move vagas entre validades. A (nov–dez) e B
    # (dez–jan), qtd 1 cada: P1 (5/12) ocupa A, P2 (5/1) ocupa B. Negada A,
    # P1 passa a B e P2 (fora da validade de A) vira BPA-I.
    it "duas OCIs com validades em parte sobrepostas: negar A recalcula o realizado fora da validade de A" do
      first_request, first_authorization = oci_awaiting!
      citizen = Citizen.find_by!(patient_id: first_request.patient_id)
      travel_to(now + 1.minute) # A pedida antes: a ligação vai ao pedido mais antigo
      _second_request, second_authorization = oci_awaiting!(citizen: citizen, month: Date.new(2026, 12, 1))
      expect(second_authorization).to have_attributes(valid_from_competence: "202612", valid_until_competence: "202701")

      p1 = record!(first_request, "0301010072", on: Date.new(2026, 12, 5))
      p2 = record!(first_request, "0301010072", on: Date.new(2027, 1, 5))
      expect([ p1.regulation_authorization_id, p2.regulation_authorization_id ]).to eq([ first_authorization.id, second_authorization.id ])
      expect([ p1, p2 ].map { |p| p.blocking_reasons.include?("oci_secondary_active") }).to eq([ true, true ])

      expect(review(first_authorization, "deny", request: first_request, reason: reason)).to be_ok
      expect(p1.reload.blocking_reasons).to include("oci_secondary_active")
      expect(p2.reload).to have_attributes(billable: true, blocking_reasons: [])
    end

    # Q43 (a)/(b): a OCI encerrada not_concluded sai da lista de revisão e o
    # issue nela → invalid_transition (sem consumir número); o deny segue. A
    # concluded continua revisável (vai à remessa só depois de numerada).
    it "Q43: OCI not_concluded fora da lista e issue → invalid_transition; deny vale; concluded segue revisável" do
      closed, closed_authorization = oci_awaiting!
      expect(Regulation::CloseOci.call(request: closed, outcome: "not_concluded", exit_reason: "1.4", version: closed.reload.version,
                                       by: regulator)).to be_ok
      concluded, concluded_authorization = oci_awaiting!
      concluded.requested_procedures.secondary.each do |row|
        row.update_columns(performed_at: Date.new(2026, 11, 9), performed_source: "manual", performed_by_user_id: regulator.id)
      end
      expect(Regulation::CloseOci.call(request: concluded, outcome: "concluded", exit_reason: "1.2", version: concluded.reload.version,
                                       by: regulator)).to be_ok

      expect(described_class.awaiting.pluck(:id)).to contain_exactly(concluded_authorization.id)
      oci_range = AuthorizationNumberRange.find_by!(kind: "apac", fifth_digit: "7")
      version = closed.reload.version
      expect(review(closed_authorization, "issue", request: closed).reason).to eq(:invalid_transition)
      expect(closed_authorization.reload).to have_attributes(stage: "awaiting_review", number: nil)
      expect([ closed.reload.version, oci_range.reload.next_number ]).to eq([ version, 1 ])
      expect(DomainEvent.where(name: "regulation_authorization.issued")).to be_empty

      expect(review(closed_authorization, "deny", request: closed, reason: reason)).to be_ok
      expect(closed_authorization.reload.stage).to eq("review_denied")
      expect(review(concluded_authorization, "issue", request: concluded)).to be_ok
      expect(concluded_authorization.reload.stage).to eq("issued")
    end

    it "emitida (issue) não recalcula: o secundário segue em andamento" do
      request, authorization = oci_awaiting!
      consultation = record!(request, "0301010072")
      expect(review(authorization, "issue", request: request)).to be_ok
      expect(consultation.reload).to have_attributes(billable: false, blocking_reasons: %w[oci_secondary_active])
      expect(Regulation::OciBlock.active?(consultation)).to be(true)
    end
  end
end
