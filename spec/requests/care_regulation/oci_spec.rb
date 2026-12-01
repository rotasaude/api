require "rails_helper"

# Módulo 26b, Task 11 (contrato §6; Q7, Q21, Q23): a OCI em andamento pela
# regulação —
#   GET  /regulation/oci?before=&limit= → { items, next_before }: as OCIs
#        abertas, sem laudo, CID, justificativa nem paciente; dias desde o 1º
#        realizado (nulo sem nenhum), alarme da oncologia (principal em
#        oci_oncology.yml e mais de 25 dias) e vencida (`expired`);
#   POST /regulation/requests/:id/procedures/:pid/performed { performed_at, version }
#        → a marca à mão (OCI, ou APAC/AIH de prestador externo), na validade
#        e até hoje; a reserva migra pela competência do realizado;
#   POST /regulation/requests/:id/oci_close { outcome, exit_reason, version }.
# Só o care_regulator, rota só do laudo (403 feature_disabled).
RSpec.describe "Regulação — OCI em andamento (26b)", type: :request do
  include ActiveSupport::Testing::TimeHelpers

  let(:now) { Time.zone.local(2026, 11, 10, 10, 0) }

  before { travel_to now }

  let!(:city) { apac_city! }
  let(:regulator) { apac_regulator! }
  let(:contracted) { external_provider! }
  let(:unit) { create_unit("Policlínica #{SecureRandom.hex(3)}", kind: "other", cnes: regulation_cnes) }
  let(:own) { own_provider!(unit) }
  let(:item_keys) do
    %w[id request_ref target_name care_provider authorization_number valid_until_competence secondaries days_open oncology_alert
       expired version]
  end

  before do
    city_profile!.update!(ibge_code: "4106902")
    number_range!(kind: "apac", fifth_digit: "7")
    number_range!(kind: "apac", fifth_digit: "2")
  end

  def authorized!(provider:, kind: "oci", code: "0901010014", month: Date.new(2026, 11, 1), citizen: nil)
    request = laudo_request!(kind: kind, code: code, citizen: citizen)
    offer = CareOffer.find_by(care_provider: provider, target_type: "procedure", target_code: code, month: month) ||
            offer!(provider: provider, target_type: "procedure", target_code: code, month: month, quantity: 10)
    result = CareRegulation::Authorize.call(request: request, offer_id: offer.id, version: request.version, by: regulator, apac: true)
    raise "autorização recusada: #{result.reason}" if result.failure?

    request.reload
  end

  def row(request, code) = request.requested_procedures.reload.find { |r| r.sigtap_code == code }
  def mark(request, code, body) = json_post("/regulation/requests/#{request.id}/procedures/#{row(request, code).id}/performed", body)
  def list(query = {}) = get("/regulation/oci", params: query)
  def item_of(request) = json_body["items"].find { |i| i["id"] == request.id }

  describe "POST /regulation/requests/:id/procedures/:pid/performed" do
    it "marca à mão um secundário de prestador externo; a reserva migra para a competência do realizado" do
      fpo_line!(provider: contracted, code: "0901010014", financing: "faec", faec_program: "040086", amount_cents: 500_000)
      fpo_line!(provider: contracted, code: "0901010014", financing: "faec", faec_program: "040086", amount_cents: 500_000,
                competence: "202612")
      request = authorized!(provider: contracted)
      expect(Regulation::Reservations.live_for(request).sole.competence).to eq("202611")
      sign_in_as(regulator)

      mark(request, "0301010072", { performed_at: "2026-11-09", version: request.version })
      expect(response).to have_http_status(:ok)
      expect(json_body["version"]).to eq(request.version + 1)
      consultation = json_body["procedures"].find { |p| p["sigtap_code"] == "0301010072" }
      expect(consultation).to include("performed_at" => "2026-11-09", "performed_source" => "manual")
      expect(row(request, "0301010072")).to have_attributes(performed_by_user_id: regulator.id, performed_procedure_id: nil)
      expect(json_body["oci"]).to eq("outcome" => nil, "exit_reason" => nil, "closed_at" => nil)

      travel_to Time.zone.local(2026, 12, 3, 10, 0)
      mark(request, "0204030030", { performed_at: "2026-12-02", version: request.reload.version })
      expect(response).to have_http_status(:ok)
      expect(Regulation::Reservations.live_for(request).sole.competence).to eq("202612")
      expect(DomainEvent.where(name: "fpo_reservation.moved").count).to eq(1)

      mark(request, "0204030030", { performed_at: "2026-12-02", version: request.reload.version })
      expect([ response.status, json_body ]).to eq([ 409, { "error" => "invalid_transition" } ])
    end

    it "data fora da validade, no futuro ou malformada → 422 path performed_at; versão → path/409; nada gravado" do
      request = authorized!(provider: contracted)
      sign_in_as(regulator)
      version = request.version
      [ "2026-10-31", "2026-11-11", "09/11/2026", "2026-11-31", nil, 20_261_109 ].each do |value|
        mark(request, "0301010072", { performed_at: value, version: version })
        expect([ response.status, json_body ]).to eq([ 422, { "error" => "invalid_request", "path" => "performed_at" } ]), value.inspect
      end
      mark(request, "0301010072", { performed_at: "2026-11-09", version: "1" })
      expect([ response.status, json_body ]).to eq([ 422, { "error" => "invalid_request", "path" => "version" } ])
      mark(request, "0301010072", { performed_at: "2026-11-09", version: version - 1 })
      expect([ response.status, json_body ]).to eq([ 409, { "error" => "stale_version" } ])
      mark(request, "0301010072", { performed_at: "2026-11-09", version: version, cid10: "I10" })
      expect([ response.status, json_body ]).to eq([ 422, { "error" => "invalid_request", "path" => "cid10" } ])

      # Validade 202611..202612: em janeiro, dezembro ainda vale e janeiro não.
      travel_to Time.zone.local(2027, 1, 8, 10, 0)
      mark(request, "0301010072", { performed_at: "2027-01-04", version: version })
      expect([ response.status, json_body ]).to eq([ 422, { "error" => "invalid_request", "path" => "performed_at" } ])
      expect(row(request, "0301010072").performed_at).to be_nil
      expect(request.reload.version).to eq(version)
      mark(request, "0301010072", { performed_at: "2026-12-31", version: version })
      expect(response).to have_http_status(:ok)
    end

    it "o secundário já ligado pelo prontuário, o principal da OCI e a APAC de prestador próprio → 409 invalid_transition" do
      request = authorized!(provider: own)
      request.patient.update!(BillingHelpers::DEMOGRAPHICS)
      performer = doctor!(unit)
      Billing::Record.insert!(patient: request.patient, establishment: Billing::Establishment.for_unit(unit), professional: performer,
                              cbo_code: "225125", source: "manual", performed_on: Date.new(2026, 11, 9), sigtap_code: "0301010072",
                              quantity: 1, cid10: nil, character: "elective", recorded_by: performer)
      expect(row(request, "0301010072").performed_source).to eq("performed_procedure")
      sign_in_as(regulator)
      version = request.reload.version
      mark(request, "0301010072", { performed_at: "2026-11-09", version: version })
      expect([ response.status, json_body ]).to eq([ 409, { "error" => "invalid_transition" } ])
      mark(request, "0901010014", { performed_at: "2026-11-09", version: version })
      expect([ response.status, json_body ]).to eq([ 409, { "error" => "invalid_transition" } ])

      apac = authorized!(provider: own, kind: "apac", code: "0305010107")
      mark(apac, "0305010107", { performed_at: "2026-11-09", version: apac.version })
      expect([ response.status, json_body ]).to eq([ 409, { "error" => "invalid_transition" } ])
      external_apac = authorized!(provider: contracted, kind: "apac", code: "0305010107")
      mark(external_apac, "0305010107", { performed_at: "2026-11-09", version: external_apac.version })
      expect(response).to have_http_status(:ok)
      expect(json_body).not_to have_key("oci")
    end

    it "procedimento de outro pedido ou id desconhecido → 404" do
      first = authorized!(provider: contracted)
      second = authorized!(provider: contracted)
      sign_in_as(regulator)
      json_post("/regulation/requests/#{first.id}/procedures/#{row(second, '0301010072').id}/performed",
                { performed_at: "2026-11-09", version: first.version })
      expect([ response.status, json_body ]).to eq([ 404, { "error" => "not_found" } ])
      json_post("/regulation/requests/#{first.id}/procedures/x/performed", { performed_at: "2026-11-09", version: first.version })
      expect(response).to have_http_status(:not_found)
    end
  end

  describe "GET /regulation/oci" do
    it "lista as OCIs abertas sem laudo nem CID; pagina com next_before; encerrada, pendente e APAC ficam fora" do
      first = authorized!(provider: contracted)
      travel_to(now + 1.minute)
      second = authorized!(provider: contracted)
      travel_to(now + 2.minutes)
      closed = authorized!(provider: contracted)
      closed.update_columns(oci_outcome: "not_concluded", oci_exit_reason: "1.1", oci_closed_at: Time.current)
      laudo_request!(kind: "oci", code: "0901010014")
      authorized!(provider: contracted, kind: "apac", code: "0305010107")
      sign_in_as(regulator)

      list(limit: 1)
      expect(response).to have_http_status(:ok)
      expect(json_body.keys).to match_array(%w[items next_before])
      item = json_body["items"].sole
      expect(item.keys).to match_array(item_keys)
      authorization = first.current_authorization
      expect(item).to include(
        "id" => first.id, "request_ref" => first.id.delete("-")[0, 8].upcase, "target_name" => first.target_name,
        "care_provider" => { "id" => contracted.id, "name" => contracted.name }, "authorization_number" => authorization.number,
        "valid_until_competence" => "202612", "days_open" => nil, "oncology_alert" => false, "expired" => false,
        "version" => first.version
      )
      expect(authorization.number).to be_present
      expect(item["secondaries"].map { |s| s.slice("sigtap_code", "performed_at") })
        .to eq([ { "sigtap_code" => "0204030030", "performed_at" => nil }, { "sigtap_code" => "0301010072", "performed_at" => nil } ])
      expect(item["secondaries"].map(&:keys)).to all(match_array(%w[id sigtap_code name performed_at]))
      expect(item["secondaries"].last["name"]).to be_present

      list(limit: 1, before: json_body["next_before"])
      expect(json_body["items"].map { |i| i["id"] }).to eq([ second.id ])
      expect(json_body["next_before"]).to be_nil

      list
      expect(json_body["items"].map { |i| i["id"] }).to eq([ first.id, second.id ])
      expect(response.body).not_to include(RegulationApacHelpers::LAUDO_SUMMARY)
      expect(response.body).not_to include("I10")
      expect(response.body).not_to include("Indicação documentada")
      expect(response.body).not_to include(first.patient.display_name)
      expect(response.body).not_to include(first.patient_id)
    end

    it "oncologia: oncology_alert no 26º dia do 1º realizado e não no 25º; sem realizado → days_open nulo, sem alerta" do
      request = authorized!(provider: contracted)
      untouched = authorized!(provider: contracted)
      sign_in_as(regulator)
      mark(request, "0301010072", { performed_at: "2026-11-09", version: request.version })
      expect(response).to have_http_status(:ok)

      travel_to Time.zone.local(2026, 12, 4, 12, 0) # 25 dias depois de 9/11
      list
      expect(item_of(request).slice("days_open", "oncology_alert")).to eq("days_open" => 25, "oncology_alert" => false)
      expect(item_of(untouched).slice("days_open", "oncology_alert")).to eq("days_open" => nil, "oncology_alert" => false)

      travel_to Time.zone.local(2026, 12, 5, 12, 0)
      list
      expect(item_of(request).slice("days_open", "oncology_alert")).to eq("days_open" => 26, "oncology_alert" => true)
      expect(item_of(untouched).slice("days_open", "oncology_alert")).to eq("days_open" => nil, "oncology_alert" => false)
    end

    # Q21: 0905010051 (oncologia oftalmológica) está em oci_oncology.yml. O
    # recorte da SIGTAP dos specs não tem essa OCI: o principal gravado é
    # trocado direto na linha (o alarme lê o principal do pedido).
    it "Q21: OCI 0905010051 aberta há 26 dias entra no alarme; OCI fora da lista não" do
      request = authorized!(provider: contracted)
      other = authorized!(provider: contracted)
      row(request, "0901010014").update_columns(sigtap_code: "0905010051")
      row(other, "0901010014").update_columns(sigtap_code: "0907010016")
      [ request, other ].each do |r|
        row(r, "0301010072").update_columns(performed_at: Date.new(2026, 11, 9), performed_source: "manual",
                                            performed_by_user_id: regulator.id)
      end
      sign_in_as(regulator)
      travel_to Time.zone.local(2026, 12, 5, 9, 0)
      list
      expect(item_of(request).slice("days_open", "oncology_alert")).to eq("days_open" => 26, "oncology_alert" => true)
      expect(item_of(other).slice("days_open", "oncology_alert")).to eq("days_open" => 26, "oncology_alert" => false)
    end

    it "vencida (hoje depois de valid_until_competence) aparece com expired" do
      request = authorized!(provider: contracted)
      sign_in_as(regulator)
      travel_to Time.zone.local(2026, 12, 31, 12, 0)
      list
      expect(item_of(request)["expired"]).to be(false)
      travel_to Time.zone.local(2027, 1, 1, 12, 0)
      list
      expect(item_of(request)).to include("expired" => true, "valid_until_competence" => "202612")
    end

    it "chave desconhecida, limite e cursor inválidos → 422; só o care_regulator; interruptor desligado → 403" do
      sign_in_as(regulator)
      list(cpf: "12345678909")
      expect([ response.status, json_body ]).to eq([ 422, { "error" => "invalid_request", "path" => "cpf" } ])
      list(limit: 0)
      expect([ response.status, json_body ]).to eq([ 422, { "error" => "invalid_limit" } ])
      list(before: "x")
      expect([ response.status, json_body ]).to eq([ 422, { "error" => "invalid_cursor" } ])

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

  describe "POST /regulation/requests/:id/oci_close" do
    it "concluded com os secundários feitos → 200 com oci; recusas com código; a encerrada sai da lista" do
      request = authorized!(provider: contracted)
      sign_in_as(regulator)
      json_post("/regulation/requests/#{request.id}/oci_close", { outcome: "concluded", exit_reason: "1.1", version: request.version })
      expect([ response.status, json_body ]).to eq([ 422, { "error" => "oci_needs_two_secondaries" } ])
      json_post("/regulation/requests/#{request.id}/oci_close", { outcome: "concluded", version: request.version })
      expect([ response.status, json_body ]).to eq([ 422, { "error" => "invalid_request", "path" => "exit_reason" } ])
      json_post("/regulation/requests/#{request.id}/oci_close", { outcome: "concluded", exit_reason: "1.1", version: request.version,
                                                                  note: "x" })
      expect([ response.status, json_body ]).to eq([ 422, { "error" => "invalid_request", "path" => "note" } ])

      %w[0204030030 0301010072].each do |code|
        mark(request, code, { performed_at: "2026-11-09", version: request.reload.version })
        expect(response).to have_http_status(:ok)
      end
      json_post("/regulation/requests/#{request.id}/oci_close", { outcome: "concluded", exit_reason: "1.1", version: request.reload.version })
      expect(response).to have_http_status(:ok)
      expect(json_body["oci"]).to include("outcome" => "concluded", "exit_reason" => "1.1")
      expect(json_body["oci"]["closed_at"]).to be_present
      expect(json_body["version"]).to eq(request.reload.version)

      json_post("/regulation/requests/#{request.id}/oci_close", { outcome: "concluded", exit_reason: "1.1", version: request.version })
      expect([ response.status, json_body ]).to eq([ 409, { "error" => "invalid_transition" } ])
      list
      expect(json_body["items"]).to eq([])

      sign_in_as(regulation_admin!)
      json_post("/regulation/requests/#{request.id}/oci_close", { outcome: "concluded", exit_reason: "1.1", version: request.version })
      expect([ response.status, json_body ]).to eq([ 403, { "error" => "missing_role" } ])
    end
  end
end
