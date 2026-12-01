require "rails_helper"

# Módulo 26a (ADR 0044; contrato §4, §13 G5): as decisões do regulador.
# Task 8: autorizar (POST /regulation/requests/:id/authorize), só o
# care_regulator, corpo JSON; 200 com o <regulation_request> completo (com
# events), que o dashboard aplica sem reler.
RSpec.describe "Regulação — decisões do regulador", type: :request do
  include ActiveSupport::Testing::TimeHelpers

  let(:now) { Time.zone.local(2026, 10, 28, 10, 0) }

  before { travel_to now }

  let!(:city) { regulation_city! }
  let(:regulator) { care_regulator! }
  let(:offer) { offer!(provider: external_provider!) }

  let(:contract_keys) do
    %w[id patient type authorization_kind target cid10 ciap2 justification suggested_color color color_reason status requested_at due_on
       overdue requester consultation_id authorization appointment_request_id schedule outcome misses external state_regulated version
       procedures laudo events]
  end

  def aged!(days, color, **over)
    travel_to(now.change(hour: 12) - days.days)
    regulation_request!(suggested_color: color, **over)
  ensure
    travel_to now
  end

  def capture_log
    log = StringIO.new
    capture = ActiveSupport::Logger.new(log).tap { |l| l.level = Logger::DEBUG }
    Rails.logger.broadcast_to(capture)
    yield
    log.string
  ensure
    Rails.logger.stop_broadcasting_to(capture)
  end

  def viewed = DomainEvent.where(name: "clinical_record.viewed").order(:occurred_at)

  describe "POST /regulation/requests/:id/authorize" do
    before { sign_in_as(regulator) }

    it "200 com a forma do contrato (com events), a trilha por pessoa e o evento authorized só com ids" do
      request = aged!(3, "yellow")
      json_post "/regulation/requests/#{request.id}/authorize", offer_id: offer.id, version: request.version
      expect(response).to have_http_status(:ok)
      expect(json_body.keys).to match_array(contract_keys)
      expect(json_body).to include("id" => request.id, "status" => "authorized", "version" => 3, "color" => nil, "color_reason" => nil,
                                   "appointment_request_id" => nil)
      expect(json_body["authorization"]).to eq(
        "offer_id" => offer.id, "provider" => { "id" => offer.care_provider_id, "name" => offer.care_provider.name, "kind" => "contracted" },
        "month" => "2026-10", "skip_reason" => nil, "at" => now.iso8601, "by" => json_body.dig("authorization", "by"),
        # Módulo 26b (Task 8): as chaves da autorização por laudo, vazias no BPA sem o interruptor.
        "authorization_kind" => "bpa", "number" => nil, "stage" => nil, "valid_from_competence" => nil, "valid_until_competence" => nil,
        "financing" => nil, "faec_program" => nil, "reserved_cents" => nil, "fpo_line" => nil, "ceiling_overridden" => false,
        "reservation_mismatch" => false, "budget_source" => nil
      )
      expect(json_body.dig("authorization", "by").keys).to eq([ "name" ])
      expect(json_body["events"].map { |e| e["status"] }).to eq(%w[pending authorized])
      expect(viewed.last.payload).to include("access" => "regulation", "patient_id" => request.patient_id, "user_id" => regulator.id,
                                             "person_ref" => "patient:#{request.patient_id}")
      expect(DomainEvent.where(name: "regulation_request.authorized").sole.payload)
        .to eq("regulation_request_id" => request.id, "user_id" => regulator.id)
    end

    it "rede própria: 200 com appointment_request_id do pedido regulated" do
      unit = create_unit("Centro de Especialidades Decisões")
      own = offer!(provider: own_provider!(unit))
      request = aged!(3, "red")
      json_post "/regulation/requests/#{request.id}/authorize", offer_id: own.id, version: request.version
      expect(response).to have_http_status(:ok)
      appointment = AppointmentRequest.find_by!(origin_regulation_request_id: request.id)
      expect(json_body["appointment_request_id"]).to eq(appointment.id)
      expect(json_body.dig("authorization", "provider", "kind")).to eq("own")
    end

    it "409 quota_exhausted, só o erro" do
      request = aged!(3, "yellow")
      empty = offer!(provider: external_provider!, quantity: 0)
      json_post "/regulation/requests/#{request.id}/authorize", offer_id: empty.id, version: request.version
      expect([ response.status, json_body ]).to eq([ 409, { "error" => "quota_exhausted" } ])
    end

    it "422 skip_reason_required sem nenhum dado dos outros pedidos (G5)" do
      aged!(10, "yellow")
      request = aged!(3, "yellow")
      json_post "/regulation/requests/#{request.id}/authorize", offer_id: offer.id, version: request.version
      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body).to eq("error" => "skip_reason_required")
    end

    it "422 color_reason_required; 409 stale_version; 422 invalid_offer; 409 invalid_transition" do
      request = aged!(3, "yellow")
      json_post "/regulation/requests/#{request.id}/authorize", offer_id: offer.id, color: "red", version: request.version
      expect([ response.status, json_body ]).to eq([ 422, { "error" => "color_reason_required" } ])
      json_post "/regulation/requests/#{request.id}/authorize", offer_id: offer.id, version: 1
      expect([ response.status, json_body ]).to eq([ 409, { "error" => "stale_version" } ])
      other = offer!(provider: external_provider!, target_code: "225250")
      json_post "/regulation/requests/#{request.id}/authorize", offer_id: other.id, version: request.version
      expect([ response.status, json_body ]).to eq([ 422, { "error" => "invalid_offer" } ])
      json_post "/regulation/requests/#{request.id}/authorize", offer_id: offer.id, version: request.version
      expect(response).to have_http_status(:ok)
      json_post "/regulation/requests/#{request.id}/authorize", offer_id: offer.id, version: 3
      expect([ response.status, json_body ]).to eq([ 409, { "error" => "invalid_transition" } ])
    end

    it "motivos enviados sem necessidade não voltam na resposta nem ficam gravados" do
      request = aged!(3, "yellow")
      json_post "/regulation/requests/#{request.id}/authorize", offer_id: offer.id, version: request.version, color: "yellow",
                                                                 color_reason: "Motivo enviado sem mudança de cor",
                                                                 skip_reason: "Motivo de pular sem ninguém à frente"
      expect(response).to have_http_status(:ok)
      expect(json_body).to include("color" => "yellow", "color_reason" => nil)
      expect(json_body.dig("authorization", "skip_reason")).to be_nil
    end

    it "409 citizen_not_verified na oferta própria sem par validado" do
      request = aged!(3, "yellow")
      citizen = Citizen.find_by!(patient_id: request.patient_id)
      Citizens::RevokeVerification.call(verification: citizen.active_verification, reason: "Documento de outra pessoa",
                                        by: staff_with("adm-revoga-#{SecureRandom.hex(2)}@cidade.gov.br", "municipal_admin"))
      own = offer!(provider: own_provider!(create_unit("Centro de Especialidades Sem Par")))
      json_post "/regulation/requests/#{request.id}/authorize", offer_id: own.id, version: request.version
      expect([ response.status, json_body ]).to eq([ 409, { "error" => "citizen_not_verified" } ])
    end

    it "corpo inválido → 422 invalid_request com path; chave desconhecida também" do
      request = aged!(3, "yellow")
      json_post "/regulation/requests/#{request.id}/authorize", offer_id: offer.id, version: "2"
      expect([ response.status, json_body ]).to eq([ 422, { "error" => "invalid_request", "path" => "version" } ])
      json_post "/regulation/requests/#{request.id}/authorize", offer_id: offer.id, version: 2, color: "purple"
      expect([ response.status, json_body ]).to eq([ 422, { "error" => "invalid_request", "path" => "color" } ])
      json_post "/regulation/requests/#{request.id}/authorize", offer_id: offer.id, version: 2, priority: "x"
      expect([ response.status, json_body ]).to eq([ 422, { "error" => "invalid_request", "path" => "priority" } ])
      expect(request.reload.status).to eq("pending")
    end

    it "dado na query → 422 invalid_request, nada lido da URL" do
      request = aged!(3, "yellow")
      post "/regulation/requests/#{request.id}/authorize?skip_reason=Motivo-na-url-sigiloso",
           params: { offer_id: offer.id, version: request.version }.to_json, headers: { "CONTENT_TYPE" => "application/json" }
      expect([ response.status, json_body ]).to eq([ 422, { "error" => "invalid_request", "path" => "skip_reason" } ])
      expect(request.reload.status).to eq("pending")
    end

    it "id desconhecido, malformado ou de rascunho → 404" do
      draft = regulation_request!(status: "draft")
      [ SecureRandom.uuid, "abc", draft.id ].each do |id|
        json_post "/regulation/requests/#{id}/authorize", offer_id: offer.id, version: 1
        expect([ response.status, json_body ]).to eq([ 404, { "error" => "not_found" } ])
      end
    end

    it "sem Content-Type JSON → 415 json_required" do
      request = aged!(3, "yellow")
      post "/regulation/requests/#{request.id}/authorize", params: { offer_id: offer.id, version: request.version }
      expect([ response.status, json_body ]).to eq([ 415, { "error" => "json_required" } ])
    end

    it "o log não contém o skip_reason nem o color_reason" do
      aged!(10, "red") # à frente da cor resultante (vermelho): o skip_reason vale
      request = aged!(3, "yellow")
      log = capture_log do
        json_post "/regulation/requests/#{request.id}/authorize", offer_id: offer.id, version: request.version, color: "red",
                                                                   color_reason: "Motivo-da-cor-sigiloso", skip_reason: "Motivo-de-pular-sigiloso"
      end
      expect(response).to have_http_status(:ok)
      expect(json_body).to include("color" => "red", "color_reason" => "Motivo-da-cor-sigiloso")
      expect(json_body.dig("authorization", "skip_reason")).to eq("Motivo-de-pular-sigiloso")
      expect(log).to include("authorize")
      expect(log).not_to include("Motivo-da-cor-sigiloso")
      expect(log).not_to include("Motivo-de-pular-sigiloso")
      expect(DomainEvent.where("payload::text LIKE ?", "%sigiloso%")).to be_empty
    end
  end

  # Task 9 (Desvio 9; §13 G1, G7): devolver, negar e cancelar, `{ reason, version }`.
  describe "POST /regulation/requests/:id/{return,deny,cancel}" do
    before { sign_in_as(regulator) }

    let(:reason) { "Motivo-da-decisao-sigiloso" }

    it "os três: 200 com a forma do contrato, o motivo no último evento, a trilha por pessoa e o evento só com ids" do
      { "return" => "returned", "deny" => "denied", "cancel" => "cancelled" }.each do |decision, status|
        request = aged!(3, "yellow")
        json_post "/regulation/requests/#{request.id}/#{decision}", reason: reason, version: request.version
        expect(response).to have_http_status(:ok)
        expect(json_body.keys).to match_array(contract_keys)
        expect(json_body).to include("id" => request.id, "status" => status, "version" => 3)
        expect(json_body["events"].last).to include("status" => status, "reason" => reason, "by" => { "name" => be_present })
        expect(viewed.map(&:payload)).to include(include("access" => "regulation", "patient_id" => request.patient_id,
                                                         "user_id" => regulator.id, "person_ref" => "patient:#{request.patient_id}"))
        expect(DomainEvent.where(name: "regulation_request.#{status}").sole.payload)
          .to eq("regulation_request_id" => request.id, "user_id" => regulator.id)
      end
    end

    it "cancelar depois de autorizar devolve a vaga: outra autorização na mesma oferta passa" do
      single = offer!(provider: external_provider!, quantity: 1)
      request = aged!(3, "yellow")
      json_post "/regulation/requests/#{request.id}/authorize", offer_id: single.id, version: request.version
      expect(response).to have_http_status(:ok)
      json_post "/regulation/requests/#{request.id}/cancel", reason: reason, version: 3
      expect(response).to have_http_status(:ok)
      expect(json_body["authorization"]).to be_nil
      other = aged!(2, "yellow")
      json_post "/regulation/requests/#{other.id}/authorize", offer_id: single.id, version: other.version
      expect([ response.status, json_body["status"] ]).to eq([ 200, "authorized" ])
    end

    it "409 stale_version; 409 invalid_transition; 422 appointment_scheduled (G1)" do
      request = aged!(3, "yellow")
      json_post "/regulation/requests/#{request.id}/return", reason: reason, version: 1
      expect([ response.status, json_body ]).to eq([ 409, { "error" => "stale_version" } ])
      json_post "/regulation/requests/#{request.id}/deny", reason: reason, version: request.version
      expect(response).to have_http_status(:ok)
      json_post "/regulation/requests/#{request.id}/cancel", reason: reason, version: 3
      expect([ response.status, json_body ]).to eq([ 409, { "error" => "invalid_transition" } ])

      unit = create_unit("Centro de Especialidades Cancelamento")
      own = offer!(provider: own_provider!(unit))
      booked = aged!(3, "yellow")
      json_post "/regulation/requests/#{booked.id}/authorize", offer_id: own.id, version: booked.version
      appointment = AppointmentRequest.find_by!(origin_regulation_request_id: booked.id)
      expect(Appointments::Schedule.call(request: appointment, scheduled_at: (now + 5.days).change(hour: 9).iso8601,
                                         health_unit_id: unit.id, by: reception!)).to be_ok
      json_post "/regulation/requests/#{booked.id}/cancel", reason: reason, version: 3
      expect([ response.status, json_body ]).to eq([ 422, { "error" => "appointment_scheduled" } ])
      expect(booked.reload.status).to eq("authorized")
    end

    it "422 invalid_request: motivo curto (path reason), versão não inteira, chave desconhecida" do
      request = aged!(3, "yellow")
      json_post "/regulation/requests/#{request.id}/return", reason: "curto", version: request.version
      expect([ response.status, json_body ]).to eq([ 422, { "error" => "invalid_request", "path" => "reason" } ])
      json_post "/regulation/requests/#{request.id}/return", reason: reason, version: "2"
      expect([ response.status, json_body ]).to eq([ 422, { "error" => "invalid_request", "path" => "version" } ])
      json_post "/regulation/requests/#{request.id}/return", reason: reason, version: 2, color: "red"
      expect([ response.status, json_body ]).to eq([ 422, { "error" => "invalid_request", "path" => "color" } ])
      expect(request.reload.status).to eq("pending")
    end

    it "motivo na query → 422 invalid_request, nada lido da URL" do
      request = aged!(3, "yellow")
      post "/regulation/requests/#{request.id}/deny?reason=Motivo-na-url-sigiloso",
           params: { reason: reason, version: request.version }.to_json, headers: { "CONTENT_TYPE" => "application/json" }
      expect([ response.status, json_body ]).to eq([ 422, { "error" => "invalid_request", "path" => "reason" } ])
      expect(request.reload.status).to eq("pending")
    end

    it "o log não contém o motivo; nenhum evento de domínio o leva" do
      request = aged!(3, "yellow")
      log = capture_log { json_post "/regulation/requests/#{request.id}/return", reason: reason, version: request.version }
      expect(response).to have_http_status(:ok)
      expect(log).to include("return")
      expect(log).not_to include(reason)
      expect(DomainEvent.where("payload::text LIKE ?", "%sigiloso%")).to be_empty
    end

    it "health_professional e municipal_admin → 403 missing_role; id de rascunho → 404" do
      request = aged!(3, "yellow")
      [ doctor!(create_unit("UBS Decisões Devolução")), regulation_admin! ].each do |user|
        sign_in_as(user)
        json_post "/regulation/requests/#{request.id}/return", reason: reason, version: request.version
        expect([ response.status, json_body ]).to eq([ 403, { "error" => "missing_role" } ])
      end
      sign_in_as(regulator)
      draft = regulation_request!(status: "draft")
      json_post "/regulation/requests/#{draft.id}/cancel", reason: reason, version: 1
      expect([ response.status, json_body ]).to eq([ 404, { "error" => "not_found" } ])
      expect(request.reload.status).to eq("pending")
    end
  end

  describe "outros papéis e interruptor" do
    it "health_professional → 403 missing_role; municipal_admin também" do
      request = aged!(3, "yellow")
      [ doctor!(create_unit("UBS Decisões Outra")), regulation_admin! ].each do |user|
        sign_in_as(user)
        json_post "/regulation/requests/#{request.id}/authorize", offer_id: offer.id, version: request.version
        expect([ response.status, json_body ]).to eq([ 403, { "error" => "missing_role" } ])
      end
      expect(request.reload.status).to eq("pending")
    end

    it "interruptor desligado → 403 feature_disabled" do
      request = aged!(3, "yellow")
      Platform::Features.set!(city: city, key: "care_regulation", enabled: false, maintainer: ledi_maintainer!)
      sign_in_as(regulator)
      json_post "/regulation/requests/#{request.id}/authorize", offer_id: offer.id, version: request.version
      expect([ response.status, json_body ]).to eq([ 403, { "error" => "feature_disabled", "feature" => "care_regulation" } ])
    end
  end
end

# Módulo 26b, Task 8 (contrato §4; Q1, Q9, Q13; Valores 10 e 11; Review Focus
# 5): o authorize por laudo pela rota — as chaves novas do corpo, o motivo do
# teto que nunca volta, o step-up do override (o controller lê o interruptor e
# o step-up fora da transação) e a reserva devolvida no cancelamento mesmo com
# o interruptor desligado.
RSpec.describe "Regulação — authorize por laudo (26b)", type: :request do
  include ActiveSupport::Testing::TimeHelpers

  let(:now) { Time.zone.local(2026, 11, 10, 10, 0) }

  before { travel_to now }

  let!(:city) { apac_city! }
  let(:regulator) { apac_regulator! }
  let(:provider) { external_provider! }
  let(:request_row) { laudo_request!(kind: "apac", code: "0305010107") }
  let(:offer) { offer!(provider: provider, target_type: "procedure", target_code: "0305010107") }
  let(:reason) { "Paciente em diálise de urgência com vaga confirmada" }

  before do
    city_profile!.update!(ibge_code: "4106902")
    number_range!(kind: "apac", fifth_digit: "2")
  end

  def line!(amount_cents) = fpo_line!(provider: provider, code: "0305010107", financing: "faec", faec_program: "040017", amount_cents: amount_cents)
  def authorize(**body) = json_post("/regulation/requests/#{request_row.id}/authorize", { offer_id: offer.id, version: request_row.version }.merge(body))

  it "o corpo aceita financing, faec_program, budget_source e ceiling_override_reason; outra chave → 422 path" do
    line!(1_000_000)
    sign_in_as(regulator)
    authorize(fpo_line_id: SecureRandom.uuid)
    expect([ response.status, json_body ]).to eq([ 422, { "error" => "invalid_request", "path" => "fpo_line_id" } ])
    authorize(financing: "faec", faec_program: "040017", budget_source: nil, ceiling_override_reason: nil)
    expect(response).to have_http_status(:ok)
    expect(json_body["authorization"]).to include("budget_source" => nil) # Q74: a chave sempre vai; nula quando não há
    expect(json_body["authorization"]).to include("authorization_kind" => "apac", "stage" => "issued", "financing" => "faec",
                                                  "faec_program" => "040017", "reserved_cents" => 25_157, "ceiling_overridden" => false,
                                                  "valid_from_competence" => "202611", "valid_until_competence" => "202612")
    expect(json_body.dig("authorization", "number")).to match(/\A41262\d{8}\z/)
  end

  it "Q74: o bloco authorization traz budget_source — a fonte gravada nos créditos, nula fora deles" do
    fpo_line!(provider: provider, code: "03", level: "group", financing: "credits", amount_cents: 10_000_000)
    number_range!(kind: "apac", fifth_digit: "9")
    sign_in_as(regulator)
    authorize(financing: "credits", budget_source: "03")
    expect([ response.status, json_body["error"] ]).to eq([ 200, nil ])
    expect(json_body["authorization"]).to include("financing" => "credits", "budget_source" => "03")
    get "/regulation/requests/#{request_row.id}"
    expect(json_body["authorization"]).to include("financing" => "credits", "budget_source" => "03")
  end

  it "409 ceiling_exhausted; override sem step-up → 401 mfa_required; com step-up passa e a resposta não traz o motivo" do
    line!(10_000)
    sign_in_as(regulator)
    authorize
    expect([ response.status, json_body ]).to eq([ 409, { "error" => "ceiling_exhausted" } ])
    authorize(ceiling_override_reason: reason)
    expect([ response.status, json_body ]).to eq([ 401, { "error" => "mfa_required" } ])
    stepped_up!(regulator)
    log = StringIO.new
    capture = ActiveSupport::Logger.new(log).tap { |l| l.level = Logger::DEBUG }
    Rails.logger.broadcast_to(capture)
    authorize(ceiling_override_reason: reason)
    Rails.logger.stop_broadcasting_to(capture)
    expect(response).to have_http_status(:ok)
    expect(json_body.dig("authorization", "ceiling_overridden")).to be(true)
    expect(response.body).not_to include("urgência")
    expect(log.string).not_to include("urgência")
    expect(RegulationAuthorization.sole.ceiling_override_reason).to eq(reason)
  end

  it "Q37: prestador só com linha FAEC → MAC autorizado sem reserva; com linha MAC sem saldo → 409 ceiling_exhausted" do
    line!(1_000_000)
    request_row
    # Promovido depois (relógio parado: o mesmo requested_at desempataria pelo uuid).
    travel_to(now + 1.minute)
    second = laudo_request!(kind: "apac", code: "0305010107")
    travel_to now
    sign_in_as(regulator)
    authorize(financing: "mac")
    expect(response).to have_http_status(:ok)
    expect(json_body["authorization"]).to include("financing" => "mac", "reserved_cents" => nil, "fpo_line" => nil)
    expect(FpoReservation.count).to eq(0)

    fpo_line!(provider: provider, code: "03", level: "group", financing: "mac", amount_cents: 10_000)
    json_post "/regulation/requests/#{second.id}/authorize", offer_id: offer.id, version: second.version, financing: "mac"
    expect([ response.status, json_body ]).to eq([ 409, { "error" => "ceiling_exhausted" } ])
    expect([ RegulationAuthorization.count, FpoReservation.count ]).to eq([ 1, 0 ])
  end

  it "403 authorizer_not_allowed (regulador sem vínculo de nível superior); 409 settings_missing sem IBGE (Q36)" do
    line!(1_000_000)
    sign_in_as(care_regulator!)
    authorize
    expect([ response.status, json_body ]).to eq([ 403, { "error" => "authorizer_not_allowed" } ])
    CityProfile.current.update!(ibge_code: nil)
    sign_in_as(regulator)
    authorize
    expect([ response.status, json_body ]).to eq([ 409, { "error" => "settings_missing" } ])
    expect([ RegulationAuthorization.count, FpoReservation.count ]).to eq([ 0, 0 ])
  end

  it "interruptor desligado: cancelar o pedido apac autorizado devolve a reserva (e authorize por laudo → 422 invalid_target)" do
    line = line!(1_000_000)
    # O outro é promovido depois (relógio parado: mesmo requested_at desempataria pelo uuid) e não fica à frente na fila.
    request_row
    travel_to(now + 1.minute)
    other = laudo_request!(kind: "apac", code: "0305010107")
    travel_to now
    sign_in_as(regulator)
    authorize
    expect(response).to have_http_status(:ok)
    expect(Regulation::Reservations.balance(line)).to eq(1_000_000 - 25_157)
    Platform::Features.set!(city: city, key: Regulation::ApacGate::KEY, enabled: false, maintainer: ledi_maintainer!)
    json_post "/regulation/requests/#{request_row.id}/cancel", reason: "Paciente mudou de cidade", version: request_row.reload.version
    expect(response).to have_http_status(:ok)
    expect(Regulation::Reservations.balance(line)).to eq(1_000_000)
    expect(FpoReservation.sole.released_at).to be_present

    json_post "/regulation/requests/#{other.id}/authorize", offer_id: offer.id, version: other.version
    expect([ response.status, json_body ]).to eq([ 422, { "error" => "invalid_target", "path" => "authorization_kind" } ])
  end
end
