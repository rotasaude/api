require "rails_helper"

# Módulo 26a, Task 4 (ADR 0044; contrato §3, §13 G4, G10, G12): o pedido de
# regulação em rascunho na consulta. Só a autora escreve; rascunho e promovido
# aparecem na lista; sem trilha; nada clínico no log.
RSpec.describe "Regulação — pedido na consulta", type: :request do
  let!(:city) { regulation_city! }
  let(:unit) { create_unit("UBS Pedido") }
  let(:doctor) { doctor!(unit) }
  let(:citizen) { regulation_patient!(exam_seq!).last }
  let!(:consultation) { started_consultation!(unit: unit, doctor: doctor, citizen: citizen) }
  let(:path) { "/attendance/consultations/#{consultation.id}/regulation_requests" }
  let(:body) { RegulationHelpers::REGULATION_DEFAULTS.dup }

  def viewed_events = DomainEvent.where(name: "clinical_record.viewed")

  def post_draft(payload = body, to: path) = post(to, params: payload.to_json, headers: { "CONTENT_TYPE" => "application/json" })

  def draft_count(on = consultation) = RegulationRequest.where(consultation_id: on.id, status: "draft").count

  # Promove os rascunhos como a finalização fará (Task 5), sem ela.
  def promote_all!(on = consultation)
    RegulationRequest.where(consultation_id: on.id, status: "draft")
                     .update_all(status: "pending", requested_at: Time.current, due_on: Time.zone.today + 30)
  end

  describe "POST" do
    it "a médica autora cria o rascunho: 201, forma do contrato" do
      sign_in_as(doctor)
      trail = viewed_events.count
      post_draft
      expect(response).to have_http_status(:created)
      expect(json_body).to include(
        "status" => "draft", "type" => "specialty", "requested_at" => nil, "due_on" => nil, "overdue" => false,
        "target" => { "code" => "225120", "name" => "Cardiologia" }, "cid10" => "I10", "ciap2" => nil,
        "justification" => body["justification"], "suggested_color" => "yellow", "color" => nil, "color_reason" => nil,
        "consultation_id" => consultation.id, "authorization" => nil, "appointment_request_id" => nil, "schedule" => nil,
        "outcome" => nil, "misses" => 0, "external" => nil, "state_regulated" => false, "version" => 1, "events" => []
      )
      expect(json_body.fetch("patient").keys).to eq(%w[id display_name has_cpf cns_masked])
      expect(json_body.fetch("patient")).to include("id" => consultation.patient_id, "display_name" => "Maria Aparecida da Silva")
      expect(json_body.fetch("requester")).to eq("name" => Screenings::Json.staff_name(doctor), "cbo" => "225125",
                                                 "unit" => { "id" => unit.id, "name" => unit.name })
      expect(json_body.keys).to eq(%w[id patient type authorization_kind target cid10 ciap2 justification suggested_color color
                                      color_reason status requested_at due_on overdue requester consultation_id authorization
                                      appointment_request_id schedule outcome misses external state_regulated version procedures
                                      laudo events])
      expect(json_body).to include("authorization_kind" => "bpa", "procedures" => [], "laudo" => nil)
      expect(viewed_events.count).to eq(trail)

      row = RegulationRequest.find(json_body["id"])
      expect([ row.status, row.requester_user_id, row.requester_cbo, row.requester_unit_id, row.patient_id, row.target_name ])
        .to eq([ "draft", doctor.id, "225125", unit.id, consultation.patient_id, "Cardiologia" ])
    end

    it "state_regulated verdadeiro vale; não booleano → 422 invalid_request em state_regulated" do
      sign_in_as(doctor)
      post_draft(body.merge("state_regulated" => true))
      expect(response).to have_http_status(:created)
      expect(json_body["state_regulated"]).to be(true)
      post_draft(body.merge("state_regulated" => "sim"))
      expect([ response.status, json_body ]).to eq([ 422, { "error" => "invalid_request", "path" => "state_regulated" } ])
    end

    it "consulta finalizada aceita o rascunho (adendo)" do
      finalized = finalized_consultation!(unit: unit, doctor: doctor, citizen: regulation_patient!(exam_seq!).last)
      sign_in_as(doctor)
      post_draft(body, to: "/attendance/consultations/#{finalized.id}/regulation_requests")
      expect(response).to have_http_status(:created)
    end

    it "consulta descartada → 404 not_found; consulta inexistente ou id inválido também" do
      orphan = started_consultation!(unit: unit, doctor: doctor!(unit), citizen: regulation_patient!(exam_seq!).last)
      discarded = ConsultationDrafts::Discard.call(consultation_id: orphan.id, reason: "Rascunho órfão sem profissional ativo",
                                                   by: regulation_admin!)
      expect(discarded).to be_ok
      sign_in_as(doctor)
      [ orphan.id, SecureRandom.uuid, "nao-e-uuid" ].each do |id|
        post_draft(body, to: "/attendance/consultations/#{id}/regulation_requests")
        expect([ response.status, json_body ]).to eq([ 404, { "error" => "not_found" } ])
      end
    end

    it "outra médica → 403 not_author, nada gravado" do
      sign_in_as(doctor!(unit))
      post_draft
      expect([ response.status, json_body ]).to eq([ 403, { "error" => "not_author" } ])
      expect(draft_count).to eq(0)
    end

    it "quem não é profissional de saúde → 403 missing_role" do
      sign_in_as(care_regulator!)
      post_draft
      expect([ response.status, json_body ]).to eq([ 403, { "error" => "missing_role" } ])
    end

    it "enfermeira autora pedindo 225120 (fora da lista) → 403 cbo_not_allowed" do
      nurse = nurse!(unit)
      mine = started_consultation!(unit: unit, doctor: nurse, citizen: regulation_patient!(exam_seq!).last)
      sign_in_as(nurse)
      post_draft(body.merge("ciap2" => "K86"), to: "/attendance/consultations/#{mine.id}/regulation_requests")
      expect([ response.status, json_body ]).to eq([ 403, { "error" => "cbo_not_allowed" } ])
    end

    it "a recusa de CBO sai antes da de diagnóstico (enfermeira, alvo fora da lista, sem diagnóstico)" do
      nurse = nurse!(unit)
      mine = started_consultation!(unit: unit, doctor: nurse, citizen: regulation_patient!(exam_seq!).last)
      sign_in_as(nurse)
      post_draft(body.except("cid10"), to: "/attendance/consultations/#{mine.id}/regulation_requests")
      expect([ response.status, json_body ]).to eq([ 403, { "error" => "cbo_not_allowed" } ])
    end

    context "com a enfermeira autora e um alvo da lista municipal (G10, G12)" do
      let(:nurse) { nurse!(unit) }
      let!(:mine) { started_consultation!(unit: unit, doctor: nurse, citizen: regulation_patient!(exam_seq!).last) }
      let(:nurse_path) { "/attendance/consultations/#{mine.id}/regulation_requests" }
      let(:nurse_body) { body.except("cid10") }

      before do
        expect(CareRegulation::NurseItems.add(target_type: "specialty", target_code: "225120", by: regulation_admin!)).to be_ok
        sign_in_as(nurse)
      end

      it "ciap2 sem cid10 → 201 com ciap2 e cid10 nulo" do
        post_draft(nurse_body.merge("ciap2" => "K86"), to: nurse_path)
        expect(response).to have_http_status(:created)
        expect(json_body).to include("ciap2" => "K86", "cid10" => nil)
        expect(json_body.fetch("requester")).to include("cbo" => "223505")
      end

      it "sem ciap2 → 422 diagnosis_required (path ciap2); com cid10 → 422 cid10_not_allowed_for_cbo (path cid10)" do
        post_draft(nurse_body, to: nurse_path)
        expect([ response.status, json_body ]).to eq([ 422, { "error" => "diagnosis_required", "path" => "ciap2" } ])
        post_draft(nurse_body.merge("cid10" => "I10"), to: nurse_path)
        expect([ response.status, json_body ]).to eq([ 422, { "error" => "cid10_not_allowed_for_cbo", "path" => "cid10" } ])
        expect(draft_count(mine)).to eq(0)
      end
    end

    it "médica só com ciap2 → 422 diagnosis_required (path cid10); com os dois → 201 com os dois" do
      sign_in_as(doctor)
      post_draft(body.except("cid10").merge("ciap2" => "K86"))
      expect([ response.status, json_body ]).to eq([ 422, { "error" => "diagnosis_required", "path" => "cid10" } ])
      post_draft(body.merge("cid10" => "I10", "ciap2" => "K86"))
      expect(response).to have_http_status(:created)
      expect(json_body).to include("cid10" => "I10", "ciap2" => "K86")
    end

    it "cid10 e ciap2 saem normalizados (maiúsculo, sem ponto)" do
      sign_in_as(doctor)
      post_draft(body.merge("cid10" => "i10", "ciap2" => "k86"))
      expect(json_body).to include("cid10" => "I10", "ciap2" => "K86")
    end

    it "ciap2 fora da release → 422 invalid_ciap2 (path ciap2); cid10 Z999 → 422 invalid_cid10 (path cid10)" do
      sign_in_as(doctor)
      post_draft(body.merge("ciap2" => "K99"))
      expect([ response.status, json_body ]).to eq([ 422, { "error" => "invalid_ciap2", "path" => "ciap2" } ])
      post_draft(body.merge("cid10" => "Z999"))
      expect([ response.status, json_body ]).to eq([ 422, { "error" => "invalid_cid10", "path" => "cid10" } ])
    end

    it "justificativa com 2001 caracteres é recusada, não cortada; 9 também; 2000 vale" do
      sign_in_as(doctor)
      post_draft(body.merge("justification" => "a" * 2001))
      expect([ response.status, json_body ]).to eq([ 422, { "error" => "invalid_request", "path" => "justification" } ])
      post_draft(body.merge("justification" => "a" * 9))
      expect([ response.status, json_body ]).to eq([ 422, { "error" => "invalid_request", "path" => "justification" } ])
      post_draft(body.merge("justification" => 12_345_678_901))
      expect([ response.status, json_body ]).to eq([ 422, { "error" => "invalid_request", "path" => "justification" } ])
      post_draft(body.merge("justification" => "a" * 2000))
      expect(response).to have_http_status(:created)
      expect(json_body["justification"].size).to eq(2000)
      expect(draft_count).to eq(1)
    end

    it "cor sugerida fora de COLORS ou ausente → 422 invalid_request (path suggested_color)" do
      sign_in_as(doctor)
      [ body.merge("suggested_color" => "purple"), body.except("suggested_color") ].each do |payload|
        post_draft(payload)
        expect([ response.status, json_body ]).to eq([ 422, { "error" => "invalid_request", "path" => "suggested_color" } ])
      end
    end

    it "chave desconhecida → 422 invalid_request com o path da chave" do
      sign_in_as(doctor)
      post_draft(body.merge("color" => "red"))
      expect([ response.status, json_body ]).to eq([ 422, { "error" => "invalid_request", "path" => "color" } ])
    end

    it "procedimento só de APAC → 422 invalid_target (path target_code); o regulável vale" do
      sign_in_as(doctor)
      post_draft(body.merge("type" => "procedure", "target_code" => "0305010107"))
      expect([ response.status, json_body ]).to eq([ 422, { "error" => "invalid_target", "path" => "target_code" } ])
      post_draft(body.merge("type" => "procedure", "target_code" => "0209010037"))
      expect(response).to have_http_status(:created)
      expect(json_body).to include("type" => "procedure", "target" => { "code" => "0209010037", "name" => "ESOFAGOGASTRODUODENOSCOPIA" })
    end

    it "tipo ausente ou desconhecido → 422 invalid_target" do
      sign_in_as(doctor)
      [ body.except("type"), body.merge("type" => "exam") ].each do |payload|
        post_draft(payload)
        expect([ response.status, json_body ]).to eq([ 422, { "error" => "invalid_target", "path" => "target_code" } ])
      end
    end

    it "G4: 10 rascunhos e o 11º → 422 invalid_request (path consultation)" do
      sign_in_as(doctor)
      10.times do
        post_draft
        expect(response).to have_http_status(:created)
      end
      post_draft
      expect([ response.status, json_body ]).to eq([ 422, { "error" => "invalid_request", "path" => "consultation" } ])
      expect(draft_count).to eq(10)
    end

    it "G4: o limite conta só rascunhos: com 10 pedidos pending (promovidos), mais um rascunho → 201" do
      sign_in_as(doctor)
      10.times { post_draft }
      promote_all!
      expect(draft_count).to eq(0)
      post_draft
      expect(response).to have_http_status(:created)
      expect(RegulationRequest.where(consultation_id: consultation.id).count).to eq(11)
    end

    it "corpo text/plain → 415 json_required" do
      sign_in_as(doctor)
      post path, params: body.to_json, headers: { "CONTENT_TYPE" => "text/plain" }
      expect([ response.status, json_body ]).to eq([ 415, { "error" => "json_required" } ])
      expect(draft_count).to eq(0)
    end

    it "dado do paciente na query não vale (só o corpo)" do
      sign_in_as(doctor)
      post "#{path}?justification=#{'x' * 20}&cid10=I10&type=specialty&target_code=225120", params: {}.to_json,
                                                                                        headers: { "CONTENT_TYPE" => "application/json" }
      expect([ response.status, json_body ]).to eq([ 422, { "error" => "invalid_target", "path" => "target_code" } ])
    end

    it "interruptor desligado → 403 feature_disabled" do
      Platform::Features.set!(city: city, key: "care_regulation", enabled: false, maintainer: ledi_maintainer!)
      CityCatalog.reset_cache!
      sign_in_as(doctor)
      post_draft
      expect([ response.status, json_body ]).to eq([ 403, { "error" => "feature_disabled", "feature" => "care_regulation" } ])
      get path
      expect(response).to have_http_status(:forbidden)
    end

    it "sem sessão → 401" do
      post_draft
      expect(response).to have_http_status(:unauthorized)
    end

    it "o log da requisição não contém a justificativa, o CID-10 nem o CIAP-2; nenhum clinical_record.viewed" do
      sign_in_as(doctor)
      trail = viewed_events.count
      marker = "SEGREDO#{SecureRandom.hex(4)} paciente com quadro grave"
      log = capture_log do
        post_draft(body.merge("justification" => marker, "cid10" => "I10", "ciap2" => "K86"))
        id = json_body.fetch("id")
        json_patch("#{path}/#{id}", body.merge("justification" => "#{marker} editado", "cid10" => "I10", "ciap2" => "K86"))
        get path
        json_delete("#{path}/#{id}")
        post_draft(body.merge("justification" => marker, "cid10" => "Z999", "ciap2" => "K99"))
      end
      expect(log).to include("regulation_requests") # o log foi capturado
      expect(log).not_to include("SEGREDO")
      expect(log).not_to include("I10")
      expect(log).not_to include("K86")
      expect(log).not_to include("Z999")
      expect(viewed_events.count).to eq(trail)
    end
  end

  describe "PATCH" do
    let(:created) do
      sign_in_as(doctor)
      post_draft
      json_body
    end

    it "substitui o rascunho inteiro (200; chave ausente vira nulo; versão sobe)" do
      id = created.fetch("id")
      json_patch("#{path}/#{id}", { "type" => "specialty", "target_code" => "225250", "cid10" => "I10", "ciap2" => "K86",
                                    "justification" => "Dor torácica atípica em investigação", "suggested_color" => "red" })
      expect(response).to have_http_status(:ok)
      expect(json_body).to include("id" => id, "status" => "draft", "version" => 2, "ciap2" => "K86", "suggested_color" => "red",
                                   "justification" => "Dor torácica atípica em investigação", "state_regulated" => false)
      expect(json_body["target"]["code"]).to eq("225250")

      json_patch("#{path}/#{id}", body.except("ciap2"))
      expect(response).to have_http_status(:ok)
      expect(json_body).to include("ciap2" => nil, "version" => 3, "target" => { "code" => "225120", "name" => "Cardiologia" })
      expect(RegulationRequest.where(consultation_id: consultation.id).count).to eq(1)
    end

    it "valida como o POST (CBO, alvo, diagnóstico, texto) e não grava nada na recusa" do
      id = created.fetch("id")
      {
        body.merge("target_code" => "999999") => [ 422, { "error" => "invalid_target", "path" => "target_code" } ],
        body.merge("cid10" => "Z999") => [ 422, { "error" => "invalid_cid10", "path" => "cid10" } ],
        body.merge("justification" => "curta") => [ 422, { "error" => "invalid_request", "path" => "justification" } ],
        body.merge("foo" => 1) => [ 422, { "error" => "invalid_request", "path" => "foo" } ]
      }.each do |payload, expected|
        json_patch("#{path}/#{id}", payload)
        expect([ response.status, json_body ]).to eq(expected)
      end
      expect(RegulationRequest.find(id)).to have_attributes(version: 1, cid10: "I10")
    end

    it "outra médica → 403 not_author" do
      id = created.fetch("id")
      sign_in_as(doctor!(unit))
      json_patch("#{path}/#{id}", body)
      expect([ response.status, json_body ]).to eq([ 403, { "error" => "not_author" } ])
    end

    it "pedido já pending → 409 invalid_transition, intacto" do
      id = created.fetch("id")
      promote_all!
      json_patch("#{path}/#{id}", body.merge("justification" => "Outra justificativa suficiente"))
      expect([ response.status, json_body ]).to eq([ 409, { "error" => "invalid_transition" } ])
      expect(RegulationRequest.find(id)).to have_attributes(status: "pending", version: 1)
    end

    it "id de outra consulta, inexistente ou inválido → 404" do
      other = started_consultation!(unit: unit, doctor: doctor, citizen: regulation_patient!(exam_seq!).last)
      foreign = RegulationRequest.find(created.fetch("id"))
      [ SecureRandom.uuid, "nao-e-uuid" ].each do |rid|
        json_patch("#{path}/#{rid}", body)
        expect([ response.status, json_body ]).to eq([ 404, { "error" => "not_found" } ])
      end
      json_patch("/attendance/consultations/#{other.id}/regulation_requests/#{foreign.id}", body)
      expect([ response.status, json_body ]).to eq([ 404, { "error" => "not_found" } ])
    end

    it "corpo text/plain → 415 json_required" do
      id = created.fetch("id")
      patch "#{path}/#{id}", params: body.to_json, headers: { "CONTENT_TYPE" => "text/plain" }
      expect(response).to have_http_status(:unsupported_media_type)
    end
  end

  describe "DELETE" do
    let(:created) do
      sign_in_as(doctor)
      post_draft
      json_body
    end

    it "apaga o rascunho: 204 sem corpo" do
      id = created.fetch("id")
      json_delete("#{path}/#{id}")
      expect(response).to have_http_status(:no_content)
      expect(response.body).to be_empty
      expect(RegulationRequest.where(id: id)).to be_empty
    end

    it "outra médica → 403 not_author; pedido já pending → 409 invalid_transition" do
      id = created.fetch("id")
      sign_in_as(doctor!(unit))
      json_delete("#{path}/#{id}")
      expect([ response.status, json_body ]).to eq([ 403, { "error" => "not_author" } ])
      sign_in_as(doctor)
      promote_all!
      json_delete("#{path}/#{id}")
      expect([ response.status, json_body ]).to eq([ 409, { "error" => "invalid_transition" } ])
      expect(RegulationRequest.where(id: id)).to exist
    end

    it "consulta finalizada: apaga o rascunho não enviado (pedido não enviado, G4); o promovido segue 409" do
      finalized = finalized_consultation!(unit: unit, doctor: doctor, citizen: regulation_patient!(exam_seq!).last)
      base = "/attendance/consultations/#{finalized.id}/regulation_requests"
      sign_in_as(doctor)
      post_draft(body, to: base)
      unsent = json_body.fetch("id")
      post_draft(body, to: base)
      sent = json_body.fetch("id")
      RegulationRequest.where(id: sent).update_all(status: "pending", requested_at: Time.current, due_on: Time.zone.today + 30)
      json_delete("#{base}/#{unsent}")
      expect(response).to have_http_status(:no_content)
      expect(RegulationRequest.where(id: unsent)).to be_empty
      json_delete("#{base}/#{sent}")
      expect([ response.status, json_body ]).to eq([ 409, { "error" => "invalid_transition" } ])
    end

    it "id inexistente → 404" do
      created
      json_delete("#{path}/#{SecureRandom.uuid}")
      expect([ response.status, json_body ]).to eq([ 404, { "error" => "not_found" } ])
    end
  end

  describe "GET" do
    it "lista rascunhos e promovidos em created_at, id; sem trilha; sem pedido de outra consulta" do
      sign_in_as(doctor)
      post_draft
      first = json_body.fetch("id")
      post_draft(body.merge("target_code" => "225250", "justification" => "Segundo pedido da mesma consulta"))
      second = json_body.fetch("id")
      other = started_consultation!(unit: unit, doctor: doctor, citizen: regulation_patient!(exam_seq!).last)
      post_draft(body, to: "/attendance/consultations/#{other.id}/regulation_requests")
      # created_at fixo e invertido em relação aos ids: o mais antigo tem o maior id.
      older, newer = [ first, second ].sort.reverse
      RegulationRequest.where(id: older).update_all(created_at: 2.hours.ago)
      RegulationRequest.where(id: newer).update_all(created_at: 1.hour.ago)
      RegulationRequest.where(id: first).update_all(status: "pending", requested_at: Time.current, due_on: Time.zone.today + 30)

      trail = viewed_events.count
      get path
      expect(response).to have_http_status(:ok)
      expect(json_body.keys).to eq([ "requests" ])
      expect(json_body["requests"].map { |r| r["id"] }).to eq([ older, newer ])
      expect(json_body["requests"].map { |r| r["status"] }).to match_array(%w[pending draft])
      promoted = json_body["requests"].find { |r| r["id"] == first }
      expect(promoted).to include("requested_at" => a_string_matching(/\A\d{4}-\d\d-\d\dT/), "due_on" => (Time.zone.today + 30).iso8601, "events" => [])
      expect(viewed_events.count).to eq(trail)
    end

    it "empate em created_at desempata por id" do
      sign_in_as(doctor)
      2.times { post_draft }
      ids = RegulationRequest.where(consultation_id: consultation.id).pluck(:id)
      RegulationRequest.where(id: ids).update_all(created_at: Time.zone.parse("2026-10-01 12:00"))
      get path
      expect(json_body["requests"].map { |r| r["id"] }).to eq(ids.sort)
    end

    it "consulta sem pedido → lista vazia" do
      sign_in_as(doctor)
      get path
      expect([ response.status, json_body ]).to eq([ 200, { "requests" => [] } ])
    end

    it "outra médica → 403 not_author; consulta descartada ou inexistente → 404" do
      sign_in_as(doctor!(unit))
      get path
      expect([ response.status, json_body ]).to eq([ 403, { "error" => "not_author" } ])
      get "/attendance/consultations/#{SecureRandom.uuid}/regulation_requests"
      expect(response).to have_http_status(:not_found)
    end

    it "pedido enviado devolve o andamento, a autorização e o externo na forma do contrato" do
      sign_in_as(doctor)
      post_draft
      row = RegulationRequest.find(json_body.fetch("id"))
      row.update_columns(status: "external", requested_at: Time.current, due_on: Time.zone.today - 1,
                         external_system: "sisreg", external_number: "SIS-123", state_regulated: true)
      RegulationRequestEvent.create!(regulation_request: row, status: "pending", by_user: doctor)
      RegulationRequestEvent.create!(regulation_request: row, status: "external", by_user: nil, reason: "Regulado pelo estado")
      get path
      item = json_body["requests"].first
      expect(item).to include("status" => "external", "overdue" => true, "external" => { "system" => "sisreg", "number" => "SIS-123" })
      expect(item["events"].map { |e| e["status"] }).to eq(%w[pending external])
      expect(item["events"].first["by"]).to eq("name" => Screenings::Json.staff_name(doctor))
      expect(item["events"].last).to include("by" => nil)
      expect(item["events"].last["reason"]).to eq("Regulado pelo estado")
    end
  end
end

# Módulo 26b, Task 5 (contrato §3, §11; Q6, Q13, Q16, Q25, Q32, Q34; pré-voo
# A-n12): o pedido por laudo no POST/PATCH da consulta. O laudo aparece na lista
# da própria consulta, no detalhe e nos devolvidos de quem pediu; nunca na fila
# nem no log.
RSpec.describe "Regulação — pedido por laudo na consulta (26b)", type: :request do
  let!(:city) { apac_city! }
  let(:unit) { create_unit("UBS Laudo") }
  let(:doctor) { doctor!(unit) }
  let(:citizen) { regulation_patient!(exam_seq!).last }
  let!(:consultation) { started_consultation!(unit: unit, doctor: doctor, citizen: citizen) }
  let(:path) { "/attendance/consultations/#{consultation.id}/regulation_requests" }
  let(:summary) { "Nódulo de 2 cm no quadrante superior externo da mama esquerda" }

  def principal(code) = { "sigtap_code" => code, "role" => "principal", "quantity" => 1 }
  def secondary(code) = { "sigtap_code" => code, "role" => "secondary", "quantity" => 1 }

  let(:oci_body) do
    { "type" => "procedure", "target_code" => "0901010014", "authorization_kind" => "oci", "cid10" => "I10",
      "justification" => "Nódulo palpável em mama esquerda", "suggested_color" => "yellow",
      "laudo" => { "clinical_summary" => summary, "cid_secondary" => "E119" },
      "procedures" => [ principal("0901010014"), secondary("0204030030"), secondary("0301010072") ] }
  end
  let(:apac_body) do
    oci_body.merge("target_code" => "0305010107", "authorization_kind" => "apac",
                   "laudo" => { "clinical_summary" => "Doença renal crônica estádio 5 em hemodiálise" },
                   "procedures" => [ principal("0305010107"), secondary("0202010503") ])
  end

  def post_draft(payload, to: path) = post(to, params: payload.to_json, headers: { "CONTENT_TYPE" => "application/json" })
  def switch!(enabled) = Platform::Features.set!(city: city, key: Regulation::ApacGate::KEY, enabled: enabled, maintainer: ledi_maintainer!)

  def finalize!(on = consultation)
    Consultations::SaveDraft.call(consultation: on, params: draft_body, by: doctor)
    result = Consultations::Finalize.call(consultation: on.reload, outcome_params: { "outcome" => "discharged" }, by: doctor)
    raise "finalização recusada: #{result.reason}" if result.failure?

    result
  end

  def leftovers(id) = [ RegulationLaudo.where(regulation_request_id: id).count, RegulationRequestedProcedure.where(regulation_request_id: id).count ]

  def capture_log
    log = StringIO.new
    capture = ActiveSupport::Logger.new(log).tap { |l| l.level = Logger::DEBUG }
    Rails.logger.broadcast_to(capture)
    yield
    log.string
  ensure
    Rails.logger.stop_broadcasting_to(capture)
  end

  it "médico cria rascunho `oci` com laudo e procedimentos → 201 com o laudo (cid_principal = cid10, Q6)" do
    sign_in_as(doctor)
    post_draft(oci_body)
    expect(response).to have_http_status(:created)
    expect(json_body).to include("status" => "draft", "authorization_kind" => "oci", "type" => "procedure", "version" => 1)
    expect(json_body["laudo"]).to eq("version" => 1, "clinical_summary" => summary, "cid_principal" => "I10", "cid_secondary" => "E119",
                                     "findings" => nil, "character" => nil, "clinic" => nil, "signed_at" => nil)
    expect(json_body["procedures"].map { |p| p.except("id") }).to eq([
      { "sigtap_code" => "0901010014", "name" => "OCI AVALIACAO DIAGNOSTICA INICIAL DE CANCER DE MAMA", "role" => "principal",
        "quantity" => 1, "performed_at" => nil, "performed_source" => nil },
      { "sigtap_code" => "0204030030", "name" => "MAMOGRAFIA", "role" => "secondary", "quantity" => 1, "performed_at" => nil,
        "performed_source" => nil },
      { "sigtap_code" => "0301010072", "name" => "CONSULTA MEDICA EM ATENCAO ESPECIALIZADA", "role" => "secondary", "quantity" => 1,
        "performed_at" => nil, "performed_source" => nil }
    ])
    row = RegulationRequest.find(json_body["id"])
    expect([ row.authorization_kind, row.laudo.cid_principal, row.laudo.clinical_summary ]).to eq([ "oci", "I10", summary ])
    expect(leftovers(row.id)).to eq([ 1, 3 ])
  end

  it "com o interruptor desligado → 422 invalid_target path authorization_kind, nada gravado" do
    switch!(false)
    sign_in_as(doctor)
    post_draft(oci_body)
    expect([ response.status, json_body ]).to eq([ 422, { "error" => "invalid_target", "path" => "authorization_kind" } ])
    expect(RegulationRequest.where(consultation_id: consultation.id)).to be_empty
    expect(RegulationLaudo.count).to eq(0)
  end

  it "`apac` com alvo de BPA → 422 invalid_target path target_code; tipo desconhecido → invalid_request" do
    sign_in_as(doctor)
    post_draft(apac_body.merge("target_code" => "0209010037", "procedures" => [ principal("0209010037") ]))
    expect([ response.status, json_body ]).to eq([ 422, { "error" => "invalid_target", "path" => "target_code" } ])
    post_draft(apac_body.merge("authorization_kind" => "sus"))
    expect([ response.status, json_body ]).to eq([ 422, { "error" => "invalid_request", "path" => "authorization_kind" } ])
  end

  it "BPA com laudo ou procedimentos → 422 invalid_request no path da chave" do
    sign_in_as(doctor)
    bpa = RegulationHelpers::REGULATION_DEFAULTS
    post_draft(bpa.merge("laudo" => oci_body["laudo"]))
    expect([ response.status, json_body ]).to eq([ 422, { "error" => "invalid_request", "path" => "laudo" } ])
    post_draft(bpa.merge("authorization_kind" => "bpa", "procedures" => oci_body["procedures"]))
    expect([ response.status, json_body ]).to eq([ 422, { "error" => "invalid_request", "path" => "procedures" } ])
  end

  it "recusa do LaudoRules volta com o path do laudo ou do procedimento (o dashboard mapeia)" do
    sign_in_as(doctor)
    post_draft(oci_body.merge("laudo" => { "clinical_summary" => "curto" }))
    expect([ response.status, json_body ]).to eq([ 422, { "error" => "invalid_request", "path" => "laudo.clinical_summary" } ])
    post_draft(oci_body.merge("procedures" => [ principal("0901010014"), secondary("0204030030"), secondary("0205020097") ]))
    expect([ response.status, json_body ]).to eq([ 422, { "error" => "oci_needs_consultation", "path" => "procedures" } ])
    post_draft(oci_body.merge("procedures" => oci_body["procedures"] + [ secondary("0204010039") ]))
    expect([ response.status, json_body ]).to eq([ 422, { "error" => "incompatible_secondary", "path" => "procedures[3]" } ])
    post_draft(oci_body.merge("procedures" => [ principal("0901010014").merge("quantity" => 0) ]))
    expect([ response.status, json_body ]).to eq([ 422, { "error" => "invalid_request", "path" => "procedures[0].quantity" } ])
    expect(RegulationRequest.where(consultation_id: consultation.id)).to be_empty
  end

  it "Q34: a enfermeira não pede por laudo → 422 cid10_not_allowed_for_cbo path laudo.cid10" do
    nurse = nurse!(unit)
    mine = started_consultation!(unit: unit, doctor: nurse, citizen: regulation_patient!(exam_seq!).last)
    sign_in_as(nurse)
    post_draft(apac_body.except("cid10").merge("ciap2" => "U99"), to: "/attendance/consultations/#{mine.id}/regulation_requests")
    expect([ response.status, json_body ]).to eq([ 422, { "error" => "cid10_not_allowed_for_cbo", "path" => "laudo.cid10" } ])
  end

  describe "Q34: o dentista (dental_care utilizável)" do
    let(:dentist) { dentist!(unit) }

    before do
      Platform::Features.set!(city: city, key: "dental_care", enabled: true, maintainer: ledi_maintainer!)
      DentalAuxiliaryProcedure.ensure_defaults!
      CityCatalog.reset_cache!
    end

    it "na consulta odontológica cria o rascunho `apac` → 201; fora dela → 422 cid10_not_allowed_for_cbo path laudo.cid10" do
      dental = dental_consultation!(unit: unit, by: dentist, citizen: regulation_patient!(exam_seq!).last)
      expect(dental.kind).to eq("dental")
      sign_in_as(dentist)
      post_draft(apac_body, to: "/attendance/consultations/#{dental.id}/regulation_requests")
      expect(response).to have_http_status(:created)
      expect(json_body).to include("authorization_kind" => "apac", "cid10" => "I10")
      expect(json_body.fetch("requester")).to include("cbo" => "223208")
      expect(json_body["laudo"]).to include("cid_principal" => "I10")

      general = dental_draft_row!(unit: unit, by: dentist, citizen: regulation_patient!(exam_seq!).last, kind: "general")
      post_draft(apac_body, to: "/attendance/consultations/#{general.id}/regulation_requests")
      expect([ response.status, json_body ]).to eq([ 422, { "error" => "cid10_not_allowed_for_cbo", "path" => "laudo.cid10" } ])
      expect(RegulationRequest.where(consultation_id: general.id)).to be_empty
    end
  end

  describe "PATCH" do
    it "substitui o laudo e os procedimentos e sobe as versões" do
      sign_in_as(doctor)
      post_draft(oci_body)
      id = json_body.fetch("id")
      json_patch("#{path}/#{id}", oci_body.merge("laudo" => { "clinical_summary" => "#{summary} — revisto", "findings" => "BI-RADS 4" },
                                                 "procedures" => [ principal("0901010014"), secondary("0204030030"), secondary("0301010307") ]))
      expect(response).to have_http_status(:ok)
      expect(json_body["version"]).to eq(2)
      expect(json_body["laudo"]).to include("version" => 2, "clinical_summary" => "#{summary} — revisto", "cid_secondary" => nil,
                                            "findings" => "BI-RADS 4")
      expect(json_body["procedures"].map { |p| p["sigtap_code"] }).to eq(%w[0901010014 0204030030 0301010307])
      expect(leftovers(id)).to eq([ 1, 3 ])
    end

    it "Q32: APAC com um secundário mantém o secundário depois de editar (a lista inteira vem de novo)" do
      sign_in_as(doctor)
      post_draft(apac_body)
      id = json_body.fetch("id")
      expect(json_body["procedures"].map { |p| [ p["sigtap_code"], p["role"] ] }).to eq([ %w[0305010107 principal], %w[0202010503 secondary] ])
      json_patch("#{path}/#{id}", apac_body.merge("justification" => "Hemodiálise com acesso vascular novo"))
      expect(response).to have_http_status(:ok)
      expect(json_body["procedures"].map { |p| [ p["sigtap_code"], p["role"] ] }).to eq([ %w[0305010107 principal], %w[0202010503 secondary] ])
      expect(json_body["laudo"]["version"]).to eq(2)
    end

    it "de laudo para BPA: o laudo e os procedimentos do rascunho somem" do
      sign_in_as(doctor)
      post_draft(oci_body)
      id = json_body.fetch("id")
      json_patch("#{path}/#{id}", RegulationHelpers::REGULATION_DEFAULTS)
      expect(response).to have_http_status(:ok)
      expect(json_body).to include("authorization_kind" => "bpa", "laudo" => nil, "procedures" => [])
      expect(leftovers(id)).to eq([ 0, 0 ])
    end
  end

  describe "DELETE (Q16)" do
    it "rascunho `oci` com laudo e procedimentos → 204, sem sobra nas duas tabelas" do
      sign_in_as(doctor)
      post_draft(oci_body)
      id = json_body.fetch("id")
      json_delete("#{path}/#{id}")
      expect(response).to have_http_status(:no_content)
      expect(RegulationRequest.where(id: id)).to be_empty
      expect(leftovers(id)).to eq([ 0, 0 ])
    end

    it "pedido por laudo fora de `draft` segue recusado (409 invalid_transition), laudo intacto" do
      sign_in_as(doctor)
      post_draft(oci_body)
      id = json_body.fetch("id")
      finalize!
      sign_in_as(doctor)
      json_delete("#{path}/#{id}")
      expect([ response.status, json_body ]).to eq([ 409, { "error" => "invalid_transition" } ])
      expect(leftovers(id)).to eq([ 1, 3 ])
    end
  end

  describe "onde o laudo aparece (A-n12, Q25)" do
    let(:regulator) { care_regulator! }

    def sent!
      sign_in_as(doctor)
      post_draft(oci_body)
      id = json_body.fetch("id")
      finalize!
      RegulationRequest.find(id)
    end

    it "a lista da fila não traz o laudo (só authorization_kind); o detalhe traz" do
      request = sent!
      expect(request.status).to eq("pending")
      sign_in_as(regulator)
      get "/regulation/requests"
      item = json_body["requests"].find { |r| r["id"] == request.id }
      expect(item).to include("authorization_kind" => "oci")
      expect(item.keys).not_to include("laudo", "procedures")
      expect(response.body).not_to include(summary)
      get "/regulation/requests/#{request.id}"
      expect(json_body["laudo"]).to include("clinical_summary" => summary, "version" => 1)
      expect(json_body["procedures"].size).to eq(3)
    end

    it "a lista da consulta da autora traz o laudo" do
      request = sent!
      sign_in_as(doctor)
      get path
      expect(json_body["requests"].sole).to include("id" => request.id, "laudo" => a_hash_including("clinical_summary" => summary))
    end

    # Um pedido `oci` devolvido, numa consulta nova da médica (cada um com o seu paciente).
    def returned_laudo!
      mine = started_consultation!(unit: unit, doctor: doctor, citizen: regulation_patient!(exam_seq!).last)
      sign_in_as(doctor)
      post_draft(oci_body, to: "/attendance/consultations/#{mine.id}/regulation_requests")
      id = json_body.fetch("id")
      finalize!(mine)
      request = RegulationRequest.find(id)
      expect(CareRegulation::Decide.call(request: request, decision: "return", reason: "Falta a mamografia anterior",
                                         version: request.version, by: regulator)).to be_ok
      request.reload
    end

    # Q67 (a): só quem lê o laudo (laudo_reader?: quem pediu OU o regulador) e
    # passa na regra de complemento do 26a complementa o pedido por laudo; a
    # colega da unidade (com CID permitido) recebe o 404 do pedido que não
    # existe (Q50) e nada muda.
    it "Q67: a colega da unidade complementa o oci devolvido → 404 not_found, nada muda; quem pediu complementa e lê o laudo" do
      colleague_case = returned_laudo!
      version = colleague_case.version
      laudo = colleague_case.laudo.reload.attributes
      procedures = colleague_case.requested_procedures.reload.map(&:attributes)
      events = colleague_case.events.count
      sign_in_as(doctor!(unit))
      json_post "/regulation/requests/#{colleague_case.id}/complement", justification: "Mamografia anterior anexada ao prontuário",
                                                                        cid10: "E119", version: version
      expect([ response.status, json_body ]).to eq([ 404, { "error" => "not_found" } ])
      expect(colleague_case.reload).to have_attributes(status: "returned", version: version, cid10: "I10")
      expect(colleague_case.laudo.reload.attributes).to eq(laudo)
      expect(colleague_case.requested_procedures.reload.map(&:attributes)).to eq(procedures)
      expect(colleague_case.events.count).to eq(events)
      json_post "/regulation/requests/#{SecureRandom.uuid}/complement", justification: "Mamografia anterior anexada ao prontuário",
                                                                        version: version
      not_found_body = response.body
      json_post "/regulation/requests/#{colleague_case.id}/complement", justification: "x", version: "1"
      expect([ response.status, response.body ]).to eq([ 404, not_found_body ])

      own_case = returned_laudo!
      sign_in_as(doctor)
      json_post "/regulation/requests/#{own_case.id}/complement", justification: "Mamografia anterior anexada ao prontuário",
                                                                  version: own_case.version
      expect(response).to have_http_status(:ok)
      expect(json_body["laudo"]).to include("clinical_summary" => summary, "version" => 1)
    end

    it "Q25: o devolvido traz o laudo a quem pediu; a colega da mesma unidade vê a linha sem o laudo" do
      request = sent!
      returned = CareRegulation::Decide.call(request: request, decision: "return", reason: "Falta a mamografia anterior",
                                             version: request.version, by: regulator)
      expect(returned).to be_ok
      sign_in_as(doctor)
      get "/regulation/returned", params: { unit_id: unit.id }
      expect(json_body["requests"].sole["laudo"]).to include("clinical_summary" => summary)
      sign_in_as(doctor!(unit))
      get "/regulation/returned", params: { unit_id: unit.id }
      item = json_body["requests"].sole
      expect(item["id"]).to eq(request.id)
      expect(item.keys).not_to include("laudo")
      expect(response.body).not_to include(summary)
    end
  end

  it "o log não tem o resumo clínico, os achados nem os CIDs do laudo" do
    sign_in_as(doctor)
    marker = "SEGREDO#{SecureRandom.hex(4)} nódulo espiculado"
    log = capture_log do
      post_draft(oci_body.merge("laudo" => { "clinical_summary" => marker, "cid_secondary" => "E119", "findings" => "#{marker} achado" }))
      id = json_body.fetch("id")
      json_patch("#{path}/#{id}", oci_body.merge("laudo" => { "clinical_summary" => "#{marker} editado", "cid_secondary" => "N390" }))
      post_draft(oci_body.merge("laudo" => { "clinical_summary" => marker, "cid_secondary" => "Z999" }))
    end
    expect(log).to include("regulation_requests")
    expect(log).not_to include("SEGREDO")
    expect(log).not_to include("E119")
    expect(log).not_to include("N390")
    expect(log).not_to include("Z999")
  end
end
