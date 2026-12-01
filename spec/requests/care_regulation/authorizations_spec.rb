require "rails_helper"

# Módulo 26b, Task 9 (contrato §5; Q10; pré-voo B7): a lista das autorizações
# à espera da revisão (sem laudo, CID, justificativa nem paciente; envelope
# { items, next_before }) e a revisão issue/deny pela rota — só o
# care_regulator, rota só do laudo, corpo com chaves conhecidas, o motivo da
# negativa nunca na resposta nem no log.
RSpec.describe "Regulação — revisão das autorizações (26b)", type: :request do
  include ActiveSupport::Testing::TimeHelpers

  let(:now) { Time.zone.local(2026, 11, 10, 10, 0) }
  let(:reason) { "Atendimento não comprovado pelo prestador" }

  before { travel_to now }

  let!(:city) { apac_city! }
  let(:regulator) { apac_regulator! }
  let(:provider) { external_provider! }
  let(:item_keys) { %w[id regulation_request_id request_ref authorization_kind target_name care_provider performed] }

  before do
    city_profile!.update!(ibge_code: "4106902")
    RegulationApacSetting.current.update!(authorization_moment: "after", version: 2)
    number_range!(kind: "apac", fifth_digit: "2")
    fpo_line!(provider: provider, code: "0305010107", financing: "faec", faec_program: "040017", amount_cents: 1_000_000)
  end

  def awaiting!(kind: "apac", code: "0305010107")
    request = laudo_request!(kind: kind, code: code)
    offer = CareOffer.find_by(care_provider: provider, target_type: "procedure", target_code: code) ||
            offer!(provider: provider, target_type: "procedure", target_code: code, quantity: 10)
    result = CareRegulation::Authorize.call(request: request, offer_id: offer.id, version: request.version, by: regulator, apac: true)
    raise "autorização recusada: #{result.reason}" if result.failure?

    [ request.reload, result.payload.fetch(:authorization).reload ]
  end

  def list(query = {}) = get("/regulation/authorizations", params: { stage: "awaiting_review" }.merge(query))
  def review(authorization, body) = json_post("/regulation/authorizations/#{authorization.id}/review", body)

  describe "GET /regulation/authorizations?stage=awaiting_review" do
    it "lista as à espera, da mais antiga, sem laudo; pagina com next_before; issued e negadas saem" do
      first_request, first = awaiting!
      travel_to(now + 1.minute)
      oci_request, oci = awaiting!(kind: "oci", code: "0901010014")
      travel_to(now + 2.minutes)
      reviewed_request, reviewed = awaiting!
      expect(Regulation::ReviewAuthorization.call(authorization: reviewed, decision: "deny", reason: reason,
                                                  version: reviewed_request.version, by: regulator)).to be_ok
      oci_request.requested_procedures.find_by(sigtap_code: "0204030030")
                 .update_columns(performed_at: now.to_date, performed_source: "manual", performed_by_user_id: regulator.id)

      sign_in_as(regulator)
      list(limit: 1)
      expect(response).to have_http_status(:ok)
      expect(json_body.keys).to match_array(%w[items next_before])
      item = json_body["items"].sole
      expect(item.keys).to match_array(item_keys)
      expect(item).to eq(
        "id" => first.id, "regulation_request_id" => first_request.id,
        "request_ref" => first_request.id.delete("-")[0, 8].upcase, "authorization_kind" => "apac",
        "target_name" => first_request.target_name, "care_provider" => { "id" => provider.id, "name" => provider.name },
        "performed" => { "done" => 0, "total" => 1 }
      )
      expect(json_body["next_before"]).to be_present

      list(limit: 1, before: json_body["next_before"])
      expect(json_body["items"].map { |i| [ i["id"], i["authorization_kind"], i["performed"] ] })
        .to eq([ [ oci.id, "oci", { "done" => 1, "total" => 3 } ] ])
      expect(json_body["next_before"]).to be_nil

      list
      expect(json_body["items"].map { |i| i["id"] }).to eq([ first.id, oci.id ])
      expect(response.body).not_to include(RegulationApacHelpers::LAUDO_SUMMARY)
      expect(response.body).not_to include("I10")
      expect(response.body).not_to include("Indicação documentada")
      expect(response.body).not_to include(first_request.patient.display_name)
      expect(response.body).not_to include(first_request.patient_id)
    end

    it "stage ausente ou outro → 422 path stage; chave desconhecida, limite e cursor inválidos → 422" do
      sign_in_as(regulator)
      get "/regulation/authorizations"
      expect([ response.status, json_body ]).to eq([ 422, { "error" => "invalid_request", "path" => "stage" } ])
      list(stage: "issued")
      expect([ response.status, json_body ]).to eq([ 422, { "error" => "invalid_request", "path" => "stage" } ])
      list(cpf: "12345678909")
      expect([ response.status, json_body ]).to eq([ 422, { "error" => "invalid_request", "path" => "cpf" } ])
      list(limit: 101)
      expect([ response.status, json_body ]).to eq([ 422, { "error" => "invalid_limit" } ])
      list(before: "x")
      expect([ response.status, json_body ]).to eq([ 422, { "error" => "invalid_cursor" } ])
    end

    it "só o care_regulator (403 missing_role); interruptor desligado → 403 feature_disabled" do
      sign_in_as(regulation_admin!)
      list
      expect([ response.status, json_body ]).to eq([ 403, { "error" => "missing_role" } ])
      Platform::Features.set!(city: city, key: Regulation::ApacGate::KEY, enabled: false, maintainer: ledi_maintainer!)
      sign_in_as(regulator)
      list
      expect(response).to have_http_status(:forbidden)
      expect(json_body).to include("error" => "feature_disabled")
    end
  end

  describe "POST /regulation/authorizations/:id/review" do
    it "issue → 200 com o pedido, a autorização numerada e a versão nova" do
      request_row, authorization = awaiting!
      sign_in_as(regulator)
      review(authorization, decision: "issue", version: request_row.version)
      expect(response).to have_http_status(:ok)
      expect(json_body).to include("id" => request_row.id, "status" => "authorized", "version" => request_row.version + 1)
      expect(json_body["authorization"]).to include("stage" => "issued")
      expect(json_body.dig("authorization", "number")).to match(/\A41262\d{8}\z/)
      expect(authorization.reload.number).to eq(json_body.dig("authorization", "number"))
    end

    it "deny → 200; o motivo não volta na resposta nem vai ao log; a reserva sai" do
      request_row, authorization = awaiting!
      sign_in_as(regulator)
      review(authorization, decision: "deny", version: request_row.version)
      expect([ response.status, json_body ]).to eq([ 422, { "error" => "invalid_request", "path" => "reason" } ])

      log = StringIO.new
      capture = ActiveSupport::Logger.new(log).tap { |l| l.level = Logger::DEBUG }
      Rails.logger.broadcast_to(capture)
      review(authorization, decision: "deny", reason: reason, version: request_row.version)
      Rails.logger.stop_broadcasting_to(capture)
      expect(response).to have_http_status(:ok)
      expect(json_body.dig("authorization", "stage")).to eq("review_denied")
      expect(json_body["events"].find { |e| e["status"] == "review_denied" }).to include("reason" => nil)
      expect(response.body).not_to include("comprovado")
      expect(log.string).not_to include("comprovado")
      expect(FpoReservation.live.count).to eq(0)

      # Q38: o detalhe do regulador mostra o motivo, como os do 26a; a lista da
      # revisão não (nem a autorização negada aparece nela).
      get "/regulation/requests/#{request_row.id}"
      expect(response).to have_http_status(:ok)
      expect(json_body["events"].find { |e| e["status"] == "review_denied" }).to include("reason" => reason)

      list
      expect(response).to have_http_status(:ok)
      expect(response.body).not_to include("comprovado")
      expect(DomainEvent.where("payload::text LIKE ?", "%comprovado%")).to be_empty
    end

    # Fix round 1 (Q38): só a resposta do POST da revisão esconde o motivo; as
    # decisões do regulador o mostram; o complemento (lado de quem pede) não.
    it "Q38: a decisão do regulador mostra o motivo do review_denied; o complemento não" do
      request_row, authorization = awaiting!
      expect(Regulation::ReviewAuthorization.call(authorization: authorization, decision: "deny", reason: reason,
                                                  version: request_row.version, by: regulator)).to be_ok
      at = 2.days.from_now.change(hour: 14)
      scheduled = CareRegulation::ScheduleExternal.call(request: request_row.reload, at: at.iso8601, place: "Clínica Contratada",
                                                        notes: nil, version: request_row.version, by: regulator)
      expect(scheduled).to be_ok
      travel_to at
      expect(CareRegulation::RecordOutcome.call(request: request_row.reload, result: "missed", version: request_row.version,
                                                by: regulator)).to be_ok
      expect(request_row.reload.status).to eq("pending")

      sign_in_as(regulator)
      json_post "/regulation/requests/#{request_row.id}/return", reason: "Falta o exame anterior do paciente", version: request_row.version
      expect(response).to have_http_status(:ok)
      expect(json_body["events"].find { |e| e["status"] == "review_denied" }).to include("reason" => reason)

      sign_in_as(User.find(request_row.requester_user_id))
      json_post "/regulation/requests/#{request_row.id}/complement", justification: "Exame anterior anexado ao prontuário",
                                                                     version: request_row.reload.version
      expect(response).to have_http_status(:ok)
      expect(json_body["status"]).to eq("pending")
      expect(json_body["events"].find { |e| e["status"] == "review_denied" }).to include("reason" => nil)
      expect(response.body).not_to include("comprovado")
    end

    it "chave desconhecida → 422 path; id desconhecido → 404; versão velha → 409; revisada → 409 invalid_transition" do
      request_row, authorization = awaiting!
      sign_in_as(regulator)
      review(authorization, decision: "issue", version: request_row.version, number: "4126200000011")
      expect([ response.status, json_body ]).to eq([ 422, { "error" => "invalid_request", "path" => "number" } ])
      json_post "/regulation/authorizations/#{SecureRandom.uuid}/review", decision: "issue", version: 1
      expect([ response.status, json_body ]).to eq([ 404, { "error" => "not_found" } ])
      json_post "/regulation/authorizations/x/review", decision: "issue", version: 1
      expect(response).to have_http_status(:not_found)
      review(authorization, decision: "issue", version: request_row.version - 1)
      expect([ response.status, json_body ]).to eq([ 409, { "error" => "stale_version" } ])
      review(authorization, decision: "issue", version: request_row.version)
      expect(response).to have_http_status(:ok)
      review(authorization, decision: "deny", reason: reason, version: request_row.reload.version)
      expect([ response.status, json_body ]).to eq([ 409, { "error" => "invalid_transition" } ])
    end

    it "403 authorizer_not_allowed; 409 settings_missing sem IBGE; 409 number_range_exhausted" do
      request_row, authorization = awaiting!
      sign_in_as(care_regulator!)
      review(authorization, decision: "issue", version: request_row.version)
      expect([ response.status, json_body ]).to eq([ 403, { "error" => "authorizer_not_allowed" } ])

      sign_in_as(regulator)
      CityProfile.current.update!(ibge_code: nil)
      review(authorization, decision: "issue", version: request_row.version)
      expect([ response.status, json_body ]).to eq([ 409, { "error" => "settings_missing" } ])
      CityProfile.current.update!(ibge_code: "4106902")

      AuthorizationNumberRange.update_all(active: false)
      review(authorization, decision: "issue", version: request_row.version)
      expect([ response.status, json_body ]).to eq([ 409, { "error" => "number_range_exhausted" } ])
      expect(authorization.reload).to have_attributes(stage: "awaiting_review", number: nil)
    end
  end
end
