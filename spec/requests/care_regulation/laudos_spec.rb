require "rails_helper"
require "pdf/reader"

# Módulo 26b, Tasks 13 e 15 (contrato §3; Q50, Q51): GET
# /regulation/requests/:id/laudo.pdf — o regulador e o solicitante baixam;
# qualquer outro recebe o mesmo 404 do pedido que não existe (Q50, como a guia
# do 26a). Sem cache, nome do arquivo sem dado do laudo, nada do laudo no log.
# Laudo assinado: os bytes PAdES gravados, nunca regerados (Q51).
RSpec.describe "Regulação — laudo em PDF", type: :request do
  include ActiveSupport::Testing::TimeHelpers

  before { travel_to Time.zone.local(2026, 11, 10, 10, 0) }

  let!(:city) { apac_city! }
  let!(:profile) { city_profile! }
  let(:unit) { create_unit("UBS Laudo Pdf #{SecureRandom.hex(2)}") }
  let(:author) { doctor!(unit) }
  let!(:laudo_row) { laudo_request!(kind: "apac", code: "0305010107", unit: unit, doctor: author) }

  def laudo(id = laudo_row.id) = get("/regulation/requests/#{id}/laudo.pdf")
  def pdf_text = PDF::Reader.new(StringIO.new(response.body)).pages.map(&:text).join(" ").gsub(/\s+/, " ")
  def viewed = DomainEvent.where(name: "clinical_record.viewed").order(:occurred_at)

  def capture_log
    log = StringIO.new
    capture = ActiveSupport::Logger.new(log).tap { |l| l.level = Logger::DEBUG }
    Rails.logger.broadcast_to(capture)
    yield
    log.string
  ensure
    Rails.logger.stop_broadcasting_to(capture)
  end

  it "o regulador baixa; o solicitante baixa" do
    sign_in_as(apac_regulator!)
    laudo
    expect(response).to have_http_status(:ok)
    expect(response.media_type).to eq("application/pdf")
    expect(response.body).to start_with("%PDF")
    expect(pdf_text).to include("Laudo para solicitação de APAC", RegulationApacHelpers::LAUDO_SUMMARY)
    expect(response.headers["Content-Disposition"]).to include("laudo-regulacao-#{laudo_row.id}.pdf")

    sign_in_as(author)
    laudo
    expect(response).to have_http_status(:ok)
  end

  it "sem acesso → 404 para o laudo real e para o pedido inexistente, com o mesmo corpo; nenhuma trilha (Q50)" do
    sign_in_as(doctor!(create_unit("UBS Outra #{SecureRandom.hex(2)}")))
    expect { laudo }.not_to(change { viewed.count })
    expect([ response.status, json_body ]).to eq([ 404, { "error" => "not_found" } ])
    real = response.body
    expect(real).not_to include(RegulationApacHelpers::LAUDO_SUMMARY)

    laudo(SecureRandom.uuid)
    expect(response).to have_http_status(:not_found)
    expect(response.body).to eq(real)
  end

  it "responde com no-store e o texto do laudo não vai ao log" do
    sign_in_as(author)
    log = capture_log { laudo }
    expect(response.headers["Cache-Control"]).to eq("no-store")
    expect(log).not_to include(RegulationApacHelpers::LAUDO_SUMMARY)
  end

  it "uma trilha clinical_record.viewed por download, só com ids e sem o laudo" do
    sign_in_as(author)
    expect { laudo }.to change { viewed.count }.by(1)
    expect(viewed.last.payload).to eq("patient_id" => laudo_row.patient_id, "user_id" => author.id, "access" => "regulation",
                                      "reason_code" => nil, "person_ref" => "patient:#{laudo_row.patient_id}")
    expect(viewed.last.payload.to_json).not_to include(RegulationApacHelpers::LAUDO_SUMMARY, "I10")
  end

  it "interruptor care_regulation_apac desligado → 403 feature_disabled, sem trilha" do
    Platform::Features.set!(city: city, key: Regulation::ApacGate::KEY, enabled: false, maintainer: ledi_maintainer!)
    CityCatalog.reset_cache!
    sign_in_as(author)
    expect { laudo }.not_to(change { viewed.count })
    expect([ response.status, json_body ]).to eq([ 403, { "error" => "feature_disabled", "feature" => Regulation::ApacGate::KEY } ])
  end

  it "id que não existe ou que não é uuid: 404" do
    sign_in_as(apac_regulator!)
    laudo(SecureRandom.uuid)
    expect(response).to have_http_status(:not_found)
    laudo("nao-e-uuid")
    expect(response).to have_http_status(:not_found)
  end

  it "rascunho por laudo, pedido BPA e pedido sem laudo: 404" do
    consultation = started_consultation!(unit: unit, doctor: author, citizen: regulation_patient!(exam_seq!).last)
    attrs = { "type" => "procedure", "target_code" => "0305010107", "authorization_kind" => "apac", "cid10" => "I10",
              "justification" => "Indicação documentada no prontuário", "suggested_color" => "yellow",
              "laudo" => { "clinical_summary" => RegulationApacHelpers::LAUDO_SUMMARY },
              "procedures" => [ { "sigtap_code" => "0305010107", "role" => "principal", "quantity" => 1 } ] }
    draft = CareRegulation::SaveDraft.call(consultation: consultation, attrs: attrs, by: author, apac: true).payload.fetch(:request)
    bpa = regulation_request!(unit: unit, doctor: author)
    without = laudo_request!(kind: "apac", code: "0305010107", unit: unit, doctor: author)
    RegulationLaudo.where(regulation_request_id: without.id).delete_all

    sign_in_as(apac_regulator!)
    [ draft, bpa, without ].each do |request|
      laudo(request.id)
      expect([ response.status, json_body ]).to eq([ 404, { "error" => "not_found" } ])
    end
  end

  it "complemento que muda o laudo assinado → 422 { error: laudo_signed, path: laudo } (item 5)" do
    returned = CareRegulation::Decide.call(request: laudo_row, decision: "return", reason: "Falta o exame anterior",
                                           version: laudo_row.version, by: apac_regulator!)
    expect(returned).to be_ok
    SignatureRequest.create!(document_type: "RegulationLaudo", document_id: laudo_row.laudo.id, author_user_id: author.id,
                             consultation_id: laudo_row.consultation_id, status: "signed", resolved_at: Time.current)
    sign_in_as(author)
    json_post "/regulation/requests/#{laudo_row.id}/complement",
              { version: laudo_row.reload.version, justification: "Exame anterior anexado ao prontuário",
                laudo: { clinical_summary: "Resumo clínico novo com outro achado relevante" } }
    expect([ response.status, json_body ]).to eq([ 422, { "error" => "laudo_signed", "path" => "laudo" } ])
    expect(response.body).not_to include("Resumo clínico novo")
  end

  it "complemento com a assinatura do laudo em curso (lock_timeout) → 409 stale_version, laudo intocado (item 3)" do
    expect(CareRegulation::Decide.call(request: laudo_row, decision: "return", reason: "Falta o exame anterior",
                                       version: laudo_row.version, by: apac_regulator!)).to be_ok
    SignatureRequest.create!(document_type: "RegulationLaudo", document_id: laudo_row.laudo.id, author_user_id: author.id,
                             consultation_id: laudo_row.consultation_id, status: "pending")
    allow(SignatureRequest).to receive(:lock).and_raise(ActiveRecord::LockWaitTimeout)
    sign_in_as(author)
    json_post "/regulation/requests/#{laudo_row.id}/complement",
              { version: laudo_row.reload.version, justification: "Exame anterior anexado ao prontuário",
                laudo: { clinical_summary: "Resumo clínico novo com outro achado relevante" } }
    expect([ response.status, json_body ]).to eq([ 409, { "error" => "stale_version" } ])
    expect(laudo_row.reload.status).to eq("returned")
    expect(laudo_row.laudo).to have_attributes(version: 1, clinical_summary: RegulationApacHelpers::LAUDO_SUMMARY)
  end

  describe "laudo assinado (Q51)" do
    before do
      Platform::Features.set!(city: city, key: Signatures::Gate::KEY, enabled: true, maintainer: ledi_maintainer!)
      CityCatalog.reset_cache!
      stub_psc!
      stub_signer!
    end

    it "o PDF baixado é byte a byte o PAdES gravado, mesmo com uma release SIGTAP nova com outro nome para o código" do
      signer = signer_doctor!(unit)
      linked_certificate!(signer, leaf: fake_psc.leaf(SignatureHelpers::DOCTOR_CPF))
      request = laudo_request!(kind: "apac", code: "0305010107", unit: unit, doctor: signer)
      signature = sign_document!(request.laudo, author: signer)

      apac_release!("202612", procedures: { "0305010107" => [ "HEMODIALISE NOME NOVO DE DEZEMBRO", %w[06] ] })
      travel_to Time.zone.local(2026, 12, 3, 10, 0)
      sign_in_as(signer)
      expect { laudo(request.id) }.to change { viewed.count }.by(1)
      expect(response).to have_http_status(:ok)
      expect(response.headers["Cache-Control"]).to eq("no-store")
      expect(response.body.b).to eq(signature.signed_pdf_bytes.b)
      expect(response.body.b).to include(FakeSigner::MARKER)
    end
  end

  # Q74: o laudo do detalhe ganha `signed_at` (o instante da assinatura gravada, a mesma fonte do laudo_signed).
  describe "signed_at no laudo do detalhe (Q74)" do
    it "nulo enquanto não assinado; sem pedido de assinatura concluído, nada muda" do
      sign_in_as(apac_regulator!)
      get "/regulation/requests/#{laudo_row.id}"
      expect(response).to have_http_status(:ok)
      expect(json_body["laudo"]).to include("version" => 1, "signed_at" => nil)
      expect(json_body["laudo"].keys).to eq(%w[version clinical_summary cid_principal cid_secondary findings character clinic signed_at])
    end

    context "com o laudo assinado" do
      before do
        Platform::Features.set!(city: city, key: Signatures::Gate::KEY, enabled: true, maintainer: ledi_maintainer!)
        CityCatalog.reset_cache!
        stub_psc!
        stub_signer!
      end

      it "traz o instante da assinatura em ISO 8601 no detalhe do regulador" do
        signer = signer_doctor!(unit)
        linked_certificate!(signer, leaf: fake_psc.leaf(SignatureHelpers::DOCTOR_CPF))
        request = laudo_request!(kind: "apac", code: "0305010107", unit: unit, doctor: signer)
        signature = sign_document!(request.laudo, author: signer)

        sign_in_as(apac_regulator!)
        get "/regulation/requests/#{request.id}"
        expect(response).to have_http_status(:ok)
        expect(json_body.dig("laudo", "signed_at")).to eq(signature.signed_at.iso8601)
      end

      it "traz signed_at na lista da própria consulta e nos devolvidos (leitor do laudo)" do
        signer = signer_doctor!(unit)
        linked_certificate!(signer, leaf: fake_psc.leaf(SignatureHelpers::DOCTOR_CPF))
        request = laudo_request!(kind: "apac", code: "0305010107", unit: unit, doctor: signer)
        signature = sign_document!(request.laudo, author: signer)
        expected = signature.signed_at.iso8601

        sign_in_as(signer)
        get "/attendance/consultations/#{request.consultation_id}/regulation_requests"
        expect(response).to have_http_status(:ok)
        expect(json_body["requests"].map { |r| r.dig("laudo", "signed_at") }).to eq([ expected ])

        returned = CareRegulation::Decide.call(request: request.reload, decision: "return", reason: "Falta o exame anterior",
                                               version: request.version, by: apac_regulator!)
        expect(returned).to be_ok
        sign_in_as(signer)
        get "/regulation/returned", params: { unit_id: unit.id }
        expect(response).to have_http_status(:ok)
        expect(json_body["requests"].map { |r| r.dig("laudo", "signed_at") }).to eq([ expected ])
      end
    end
  end
end
