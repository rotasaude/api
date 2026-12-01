require "rails_helper"

# Módulo 26b, Task 15, fix 1 (Q50, Q25): a assinatura gravada do laudo de
# regulação só se lê pelo solicitante e pelo regulador, em todas as rotas de
# /signature/signatures/:id (conteúdo, PDF, pacote, revalidação). Qualquer
# outro — inclusive o profissional com acesso ao prontuário da consulta e o
# municipal_admin — recebe o mesmo 404 do id que não existe. A assinatura da
# própria consulta segue a regra do 19a.
RSpec.describe "Leitura da assinatura do laudo de regulação", type: :request do
  include ActiveSupport::Testing::TimeHelpers

  before do
    travel_to Time.zone.local(2026, 11, 10, 10, 0)
    stub_psc!
    stub_signer!
  end

  let!(:city) do
    apac_city!.tap do |city|
      Platform::Features.set!(city: city, key: Signatures::Gate::KEY, enabled: true, maintainer: ledi_maintainer!)
      CityCatalog.reset_cache!
    end
  end
  let!(:profile) { city_profile! }
  let(:unit) { create_unit("UBS Laudo Leitura #{SecureRandom.hex(2)}") }
  let(:requester) { signer_doctor!(unit) }
  let(:request_row) do
    linked_certificate!(requester, leaf: fake_psc.leaf(SignatureHelpers::DOCTOR_CPF))
    laudo_request!(kind: "apac", code: "0305010107", unit: unit, doctor: requester)
  end
  let(:signature) { sign_document!(request_row.laudo, author: requester) }
  let(:paths) do
    id = signature.id
    %W[/signature/signatures/#{id} /signature/signatures/#{id}/pdf /signature/signatures/#{id}/package]
  end

  def body = JSON.parse(response.body)
  def viewed = DomainEvent.where(name: "clinical_record.viewed").order(:created_at, :id)

  def missing_body
    get "/signature/signatures/#{SecureRandom.uuid}"
    expect(response).to have_http_status(:not_found)
    response.body
  end

  it "o solicitante lê o conteúdo, o PDF, o pacote e revalida; trilha access regulation" do
    signature
    sign_in_as(requester)
    get paths.first
    expect(response).to have_http_status(:ok)
    expect(body).to include("document_type" => "regulation_laudo", "document_id" => request_row.laudo.id)
    expect(body["content"]).to eq(JSON.parse(signature.canonical_json))
    expect(viewed.last.payload).to eq("patient_id" => request_row.patient_id, "user_id" => requester.id, "access" => "regulation",
                                      "reason_code" => nil, "person_ref" => "patient:#{request_row.patient_id}")
    paths.drop(1).each do |path|
      get path
      expect(response).to have_http_status(:ok), path
    end
    json_post "/signature/signatures/#{signature.id}/verify", {}
    expect([ response.status, body["verification"] ]).to eq([ 200, "valid" ])
  end

  it "o regulador lê o conteúdo, o PDF e o pacote" do
    signature
    sign_in_as(apac_regulator!)
    paths.each do |path|
      get path
      expect(response).to have_http_status(:ok), path
    end
    get paths.first
    expect(body).to include("document_type" => "regulation_laudo")
    expect(body["content"]["laudo"]).to include("clinical_summary" => RegulationApacHelpers::LAUDO_SUMMARY)
  end

  it "outro profissional com acesso ao prontuário da consulta: 404 igual ao do id inexistente, sem trilha; a assinatura da consulta segue lida" do
    signature
    other = doctor!(unit)
    consultation = request_row.consultation
    consulting_attendance!(unit, citizen: consultation.attendance.citizen, doctor: other) # em contexto (19a)
    consultation_signature = sign_document!(consultation, author: requester)

    sign_in_as(other)
    expected = missing_body
    trails = viewed.count
    paths.each do |path|
      get path
      expect([ response.status, response.body ]).to eq([ 404, expected ]), path
    end
    json_post "/signature/signatures/#{signature.id}/verify", {}
    expect([ response.status, response.body ]).to eq([ 404, expected ])
    expect(viewed.count).to eq(trails)

    get "/signature/signatures/#{consultation_signature.id}"
    expect(response).to have_http_status(:ok)
    expect(body["document_type"]).to eq("consultation")
  end

  it "municipal_admin com step-up: 404 nas três rotas, sem leitura administrativa (Q55)" do
    signature
    admin = staff_with("adm-laudo-#{SecureRandom.hex(3)}@cidade.gov.br", "municipal_admin").tap do |user|
      Mfa::Enroll.call(user)
      user.update!(otp_enabled: true)
    end
    sign_in_as(admin).update!(mfa_verified_at: Time.current)
    expected = missing_body
    paths.each do |path|
      get path
      expect([ response.status, response.body ]).to eq([ 404, expected ]), path
    end
    expect(ClinicalRecordAdministrativeRead.where(user_id: admin.id)).to be_empty
  end
end
