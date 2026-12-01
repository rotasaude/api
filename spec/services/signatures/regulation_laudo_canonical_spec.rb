require "rails_helper"
require "pdf/reader"

# Módulo 26b, Task 15 (contrato §3; Q10, Q12, Q51; pré-voo A-c17, A-n9): o laudo
# do pedido por laudo é assinável (rotasaude.regulation_laudo.v1, esquema da
# clinical-v1.3.0 do contracts, copiado em config/clinical/). O canônico leva o
# cabeçalho do solicitante (unidade, profissional, CBO do pedido, paciente), o
# pedido (id, modalidade, requested_at, procedimentos com o rótulo e a
# competência da SIGTAP vigente no ato) e o laudo. A promoção abre o pedido de
# assinatura; sem certificado, nada (manual); paciente sem CPF, nada (o laudo
# sai impresso e é assinado à mão, Q12).
RSpec.describe "Assinatura do laudo de regulação (rotasaude.regulation_laudo.v1)", type: :model do
  include ActiveSupport::Testing::TimeHelpers

  before do
    travel_to Time.zone.local(2026, 11, 10, 10, 0)
    stub_psc!
    @signer = stub_signer!
  end

  let!(:city) do
    apac_city!.tap do |city|
      Platform::Features.set!(city: city, key: Signatures::Gate::KEY, enabled: true, maintainer: ledi_maintainer!)
      CityCatalog.reset_cache!
    end
  end
  let!(:profile) { city_profile! }
  let(:unit) { create_unit("UBS Laudo Assinado #{SecureRandom.hex(2)}") }
  let(:doctor) { signer_doctor!(unit) }
  let(:schema) { Signatures::Canonical::LAUDO_SCHEMA }

  def laudo_of(kind, code, **opts) = laudo_request!(kind: kind, code: code, unit: unit, doctor: doctor, **opts).laudo
  def laudo_requests = SignatureRequest.where(document_type: "RegulationLaudo")

  it "o canônico do laudo OCI passa no esquema copiado" do
    laudo = laudo_of("oci", "0901010014")
    request = laudo.regulation_request
    built = Signatures::Canonical.regulation_laudo(laudo)
    expect { Signatures::Canonical.validate!(schema, built.document) }.not_to raise_error
    document = built.document
    expect(document.keys).to match_array(%w[schema city unit professional patient request laudo])
    expect(document["schema"]).to eq("rotasaude.regulation_laudo.v1")
    expect(document["unit"]).to eq("cnes" => unit.cnes.presence, "name" => unit.name)
    expect(document["professional"]).to include("cpf" => SignatureHelpers::DOCTOR_CPF, "cbo_code" => request.requester_cbo)
    expect(document["patient"]).to include("cpf" => request.patient.cpf, "display_name" => request.patient.display_name)
    expect(document["request"]).to eq(
      "id" => request.id, "authorization_kind" => "oci", "requested_at" => "2026-11-10T13:00:00Z",
      "procedures" => [
        { "sigtap_code" => "0901010014", "competence" => "202611", "label" => "OCI AVALIACAO DIAGNOSTICA INICIAL DE CANCER DE MAMA",
          "role" => "principal", "quantity" => 1 },
        { "sigtap_code" => "0204030030", "competence" => "202611", "label" => "MAMOGRAFIA", "role" => "secondary", "quantity" => 1 },
        { "sigtap_code" => "0301010072", "competence" => "202611", "label" => "CONSULTA MEDICA EM ATENCAO ESPECIALIZADA",
          "role" => "secondary", "quantity" => 1 }
      ]
    )
    expect(document["laudo"]).to eq("clinical_summary" => RegulationApacHelpers::LAUDO_SUMMARY, "cid_principal" => "I10",
                                    "cid_secondary" => nil, "findings" => nil)
    expect(built.sha256).to eq(Digest::SHA256.hexdigest(built.json))
  end

  it "AIH com `character` e `clinic`; APAC sem as duas chaves" do
    aih = Signatures::Canonical.regulation_laudo(laudo_of("aih", "0407030026")).document
    expect(aih["laudo"]).to include("character" => "elective", "clinic" => "01")
    expect(aih.dig("request", "authorization_kind")).to eq("aih")

    apac = Signatures::Canonical.regulation_laudo(laudo_of("apac", "0305010107")).document
    expect(apac["laudo"].keys).to match_array(%w[clinical_summary cid_principal cid_secondary findings])
    expect(apac.dig("request", "procedures", 0)).to include("sigtap_code" => "0305010107", "label" => "HEMODIALISE (MAXIMO 3 SESSOES POR SEMANA)")
  end

  it "determinístico: o mesmo laudo, o mesmo sha256 (relido e por Canonical.for)" do
    laudo = laudo_of("oci", "0901010014")
    first = Signatures::Canonical.regulation_laudo(laudo)
    expect(Signatures::Canonical.regulation_laudo(RegulationLaudo.find(laudo.id)).sha256).to eq(first.sha256)
    expect(Signatures::Canonical.for(laudo).json).to eq(first.json)
    expect(first.inspect).not_to include(RegulationApacHelpers::LAUDO_SUMMARY)
  end

  it "o rótulo e a competência são os da SIGTAP do ato: uma release posterior não muda o canônico" do
    laudo = laudo_of("apac", "0305010107")
    before = Signatures::Canonical.regulation_laudo(laudo)
    apac_release!("202612", procedures: { "0305010107" => [ "HEMODIALISE NOME NOVO DE DEZEMBRO", %w[06] ] })
    travel_to Time.zone.local(2026, 12, 3, 10, 0)
    expect(Signatures::Canonical.regulation_laudo(RegulationLaudo.find(laudo.id)).json).to eq(before.json)
  end

  it "Q56: código só na release nova; rascunho na competência anterior, promovido depois da carga → o canônico leva o rótulo e o pedido abre" do
    linked_certificate!(doctor, leaf: fake_psc.leaf(SignatureHelpers::DOCTOR_CPF))
    travel_to Time.zone.local(2026, 11, 30, 10, 0)
    consultation = started_consultation!(unit: unit, doctor: doctor, citizen: regulation_patient!(exam_seq!).last)
    principal = { "sigtap_code" => "0305010107", "role" => "principal", "quantity" => 1 }
    attrs = { "type" => "procedure", "target_code" => "0305010107", "authorization_kind" => "apac", "cid10" => "I10",
              "justification" => "Indicação documentada no prontuário", "suggested_color" => "yellow",
              "laudo" => { "clinical_summary" => RegulationApacHelpers::LAUDO_SUMMARY }, "procedures" => [ principal ] }
    draft = CareRegulation::SaveDraft.call(consultation: consultation, attrs: attrs, by: doctor, apac: true).payload.fetch(:request)
    expect(Consultations::SaveDraft.call(consultation: consultation.reload, params: draft_body, by: doctor)).to be_ok

    travel_to Time.zone.local(2026, 12, 2, 10, 0)
    apac_release!("202612", procedures: { "0305010107" => [ "HEMODIALISE DE DEZEMBRO", %w[06] ],
                                          "0202010999" => [ "EXAME SO EM DEZEMBRO", %w[07] ] },
                            compatibilities: [ [ "0305010107", "06", "0202010999", "07", "1" ] ])
    secondary = { "sigtap_code" => "0202010999", "role" => "secondary", "quantity" => 1 }
    saved = CareRegulation::SaveDraft.call(consultation: consultation, attrs: attrs.merge("procedures" => [ principal, secondary ]),
                                           by: doctor, request: draft, apac: true)
    expect(saved).to be_ok
    finalized = Consultations::Finalize.call(consultation: consultation.reload, outcome_params: { "outcome" => "discharged" }, by: doctor)
    expect(finalized).to be_ok
    expect(finalized.payload[:regulation_not_sent]).to eq([])

    laudo = draft.reload.laudo
    procedures = Signatures::Canonical.regulation_laudo(laudo).document.dig("request", "procedures")
    expect(procedures).to eq([
      { "sigtap_code" => "0305010107", "competence" => "202612", "label" => "HEMODIALISE DE DEZEMBRO", "role" => "principal", "quantity" => 1 },
      { "sigtap_code" => "0202010999", "competence" => "202612", "label" => "EXAME SO EM DEZEMBRO", "role" => "secondary", "quantity" => 1 }
    ])
    expect(laudo_requests.where(document_id: laudo.id)).to exist
  end

  it "Q56: a release ativada depois da promoção não muda o canônico (a em vigor no ato)" do
    travel_to Time.zone.local(2026, 12, 2, 10, 0) # só a 202611 em vigor
    laudo = laudo_of("apac", "0305010107")
    before = Signatures::Canonical.regulation_laudo(laudo)
    expect(before.document.dig("request", "procedures", 0, "competence")).to eq("202611")
    travel_to Time.zone.local(2026, 12, 3, 10, 0)
    apac_release!("202612", procedures: { "0305010107" => [ "HEMODIALISE NOME NOVO DE DEZEMBRO", %w[06] ] })
    expect(Signatures::Canonical.regulation_laudo(RegulationLaudo.find(laudo.id)).json).to eq(before.json)
  end

  it "republicação da competência do ato (a anterior vira superseded): canônico e PDF não assinado ficam iguais (fix 2)" do
    linked_certificate!(doctor, leaf: fake_psc.leaf(SignatureHelpers::DOCTOR_CPF))
    laudo = laudo_of("apac", "0305010107") # promovido em 10/nov, na 202611
    expect(laudo_requests.find_by!(document_id: laudo.id).status).to eq("pending")
    before = Signatures::Canonical.regulation_laudo(laudo)
    expect(before.document.dig("request", "procedures", 0))
      .to include("competence" => "202611", "label" => "HEMODIALISE (MAXIMO 3 SESSOES POR SEMANA)")
    pdf_text = ->(record) { PDF::Reader.new(StringIO.new(Regulation::LaudoPdf.call(record))).pages.map(&:text).join(" ").gsub(/\s+/, " ") }
    text_before = pdf_text.call(laudo)

    # Republicação da 202611 como no Terminology::Import.activate!: a anterior
    # vira superseded e a nova entra com activated_at = agora, com outro nome.
    travel_to Time.zone.local(2026, 11, 20, 10, 0)
    TerminologyRelease.active.find_by!(kind: "sigtap", version: "202611").update!(status: "superseded")
    apac_release!("202611", procedures: { "0305010107" => [ "HEMODIALISE REPUBLICADA", %w[06] ] })

    reloaded = RegulationLaudo.find(laudo.id)
    expect(Signatures::Canonical.regulation_laudo(reloaded).json).to eq(before.json)
    expect(pdf_text.call(reloaded)).to eq(text_before)
    expect(text_before).to include("HEMODIALISE (MAXIMO 3 SESSOES POR SEMANA)")
  end

  describe "Q57: o complemento do laudo não assinado é um ato (SIGTAP de hoje)" do
    def returned_laudo!(**opts)
      request = laudo_request!(kind: "apac", code: "0305010107", unit: unit, doctor: doctor, **opts)
      result = CareRegulation::Decide.call(request: request, decision: "return", reason: "Falta o exame anterior",
                                           version: request.version, by: apac_regulator!)
      raise "devolução recusada: #{result.reason}" if result.failure?

      request.reload
    end

    def complement(request, **attrs)
      CareRegulation::Complement.call(request: request, attrs: { "justification" => "Exame anterior anexado ao prontuário" }
                                        .merge(attrs.transform_keys(&:to_s)), version: request.version, by: doctor)
    end

    let(:principal) { { "sigtap_code" => "0305010107", "role" => "principal", "quantity" => 1 } }

    it "depois da carga, código só na release nova é aceito e o canônico passa à competência nova" do
      request = returned_laudo!
      expect(Signatures::Canonical.regulation_laudo(request.laudo).document.dig("request", "procedures", 0, "competence")).to eq("202611")

      travel_to Time.zone.local(2026, 12, 2, 10, 0)
      apac_release!("202612", procedures: { "0305010107" => [ "HEMODIALISE DE DEZEMBRO", %w[06] ],
                                            "0202010999" => [ "EXAME SO EM DEZEMBRO", %w[07] ] },
                              compatibilities: [ [ "0305010107", "06", "0202010999", "07", "1" ] ])
      result = complement(request, procedures: [ principal, { "sigtap_code" => "0202010999", "role" => "secondary", "quantity" => 1 } ])
      expect(result).to be_ok
      laudo = RegulationLaudo.find(request.laudo.id)
      expect(laudo.version).to eq(2)
      expect(Signatures::Canonical.regulation_laudo(laudo).document.dig("request", "procedures")).to eq([
        { "sigtap_code" => "0305010107", "competence" => "202612", "label" => "HEMODIALISE DE DEZEMBRO", "role" => "principal", "quantity" => 1 },
        { "sigtap_code" => "0202010999", "competence" => "202612", "label" => "EXAME SO EM DEZEMBRO", "role" => "secondary", "quantity" => 1 }
      ])
    end

    it "complemento sem mudança também é ato: o canônico passa à release de hoje (uma release por canônico)" do
      request = returned_laudo!
      travel_to Time.zone.local(2026, 12, 2, 10, 0)
      apac_release!("202612", procedures: { "0305010107" => [ "HEMODIALISE DE DEZEMBRO", %w[06] ] })
      expect(complement(request)).to be_ok
      laudo = RegulationLaudo.find(request.laudo.id)
      expect(laudo.version).to eq(1)
      expect(Signatures::Canonical.regulation_laudo(laudo).document.dig("request", "procedures", 0))
        .to include("competence" => "202612", "label" => "HEMODIALISE DE DEZEMBRO")
    end

    it "código que saiu da release de hoje é recusado no complemento" do
      secondary = { "sigtap_code" => "0202010503", "role" => "secondary", "quantity" => 1 }
      request = returned_laudo!(procedures: [ principal, secondary ])
      travel_to Time.zone.local(2026, 12, 2, 10, 0)
      # A 202612 não tem mais a compatibilidade da hemodiálise com a 0202010503.
      apac_release!("202612", procedures: { "0305010107" => [ "HEMODIALISE DE DEZEMBRO", %w[06] ] })
      result = complement(request)
      expect([ result.reason, result.details ]).to eq([ :incompatible_secondary, { path: "procedures[1]" } ])
      expect(request.reload.status).to eq("returned")
      expect(Signatures::Canonical.regulation_laudo(RegulationLaudo.find(request.laudo.id)).document.dig("request", "procedures", 0, "competence"))
        .to eq("202611")
    end
  end

  it "rascunho não se assina (Canonical::Invalid, sem o texto)" do
    consultation = started_consultation!(unit: unit, doctor: doctor, citizen: regulation_patient!(exam_seq!).last)
    attrs = { "type" => "procedure", "target_code" => "0305010107", "authorization_kind" => "apac", "cid10" => "I10",
              "justification" => "Indicação documentada no prontuário", "suggested_color" => "yellow",
              "laudo" => { "clinical_summary" => RegulationApacHelpers::LAUDO_SUMMARY },
              "procedures" => [ { "sigtap_code" => "0305010107", "role" => "principal", "quantity" => 1 } ] }
    draft = CareRegulation::SaveDraft.call(consultation: consultation, attrs: attrs, by: doctor, apac: true).payload.fetch(:request)
    expect { Signatures::Canonical.regulation_laudo(draft.laudo) }
      .to raise_error(Signatures::Canonical::Invalid) { |e| expect(e.message).not_to include(RegulationApacHelpers::LAUDO_SUMMARY) }
  end

  it "`Documents.for` monta canônico e PDF (o LaudoPdf com o rodapé)" do
    certificate = linked_certificate!(doctor, leaf: fake_psc.leaf(SignatureHelpers::DOCTOR_CPF))
    laudo = laudo_of("oci", "0901010014")
    request = laudo_requests.find_by!(document_id: laudo.id)
    prepared = Signatures::Documents.for(request, info: certificate.info, signed_at: Time.current)
    expect(prepared.canonical.sha256).to eq(Signatures::Canonical.regulation_laudo(laudo).sha256)
    text = PDF::Reader.new(StringIO.new(prepared.pdf)).pages.map(&:text).join(" ").gsub(/\s+/, " ")
    expect(text).to include("Laudo para solicitação de OCI", "0901010014")
    expect(text).not_to include("Assinatura e carimbo do solicitante")
  end

  it "assina: CAdES do canônico, PAdES do LaudoPdf; evento signature.signed com regulation_laudo (só ids)" do
    linked_certificate!(doctor, leaf: fake_psc.leaf(SignatureHelpers::DOCTOR_CPF))
    laudo = laudo_of("aih", "0407030026")
    signature = sign_document!(laudo, author: doctor)
    expect(signature).to have_attributes(document_type: "RegulationLaudo", document_id: laudo.id)
    expect(signature.canonical_json).to eq(Signatures::Canonical.regulation_laudo(laudo).json)
    expect(signature.signed_pdf_bytes).to start_with("%PDF")
    event = DomainEvent.where(name: "signature.signed").order(:occurred_at).last
    expect(event.payload).to eq("signature_id" => signature.id, "request_id" => signature.signature_request_id,
                                "document_type" => "regulation_laudo", "document_id" => laudo.id)
    expect(Signatures::Json.signature(signature)[:document_type]).to eq("regulation_laudo")
  end

  it "a fila do 19b lista o laudo com o paciente e a data do pedido" do
    linked_certificate!(doctor, leaf: fake_psc.leaf(SignatureHelpers::DOCTOR_CPF))
    laudo = laudo_of("apac", "0305010107")
    row = Signatures::Json.requests([ laudo_requests.find_by!(document_id: laudo.id) ]).sole
    expect(row).to include(document_type: "regulation_laudo", document_id: laudo.id, status: "pending",
                           consultation_id: laudo.regulation_request.consultation_id,
                           patient_display_name: laudo.regulation_request.patient.display_name,
                           finalized_at: laudo.regulation_request.requested_at.iso8601)
  end

  it "ordem cronológica do lote: o laudo pelo requested_at do pedido" do
    linked_certificate!(doctor, leaf: fake_psc.leaf(SignatureHelpers::DOCTOR_CPF))
    first = laudo_of("apac", "0305010107")
    travel_to Time.zone.local(2026, 11, 10, 11, 0)
    second = laudo_of("apac", "0305010107")
    requests = [ second, first ].map { |laudo| laudo_requests.find_by!(document_id: laudo.id) }
    expect(Signatures::Signing.send(:chronological, requests).map(&:document_id)).to eq([ first.id, second.id ])
  end

  describe "abertura na promoção (Q10, Q12; A-c17)" do
    include ActiveJob::TestHelper

    it "finalizar com certificado abre o pedido de assinatura do laudo e enfileira o SignJob" do
      linked_certificate!(doctor, leaf: fake_psc.leaf(SignatureHelpers::DOCTOR_CPF))
      laudo = laudo_of("oci", "0901010014")
      request = laudo_requests.sole
      expect(request).to have_attributes(document_id: laudo.id, author_user_id: doctor.id, status: "pending",
                                         consultation_id: laudo.regulation_request.consultation_id)
      expect(Signatures::SignJob).to have_been_enqueued.with(city_slug: city.slug, request_id: request.id)
    end

    it "sem certificado → nenhum pedido (manual)" do
      laudo_of("oci", "0901010014")
      expect(laudo_requests).to be_empty
    end

    it "assinatura desligada na cidade → nenhum pedido" do
      linked_certificate!(doctor, leaf: fake_psc.leaf(SignatureHelpers::DOCTOR_CPF))
      Platform::Features.set!(city: city, key: Signatures::Gate::KEY, enabled: false, maintainer: ledi_maintainer!)
      CityCatalog.reset_cache!
      laudo_of("apac", "0305010107")
      expect(laudo_requests).to be_empty
    end

    it "paciente sem CPF → nenhum pedido (o laudo sai impresso para assinar à mão, Q12)" do
      linked_certificate!(doctor, leaf: fake_psc.leaf(SignatureHelpers::DOCTOR_CPF))
      patient, citizen = regulation_patient!(exam_seq!)
      patient_id = patient.id
      allow_any_instance_of(Patient).to receive(:cpf).and_wrap_original do |original, *args|
        original.receiver.id == patient_id ? nil : original.call(*args)
      end
      request = laudo_request!(kind: "apac", code: "0305010107", unit: unit, doctor: doctor, citizen: citizen)
      expect(request.status).to eq("pending")
      expect(laudo_requests).to be_empty
    end

    it "adendo que promove rascunho por laudo também abre o pedido do laudo" do
      linked_certificate!(doctor, leaf: fake_psc.leaf(SignatureHelpers::DOCTOR_CPF))
      consultation = finalized_consultation!(unit: unit, doctor: doctor, citizen: regulation_patient!(exam_seq!).last)
      attrs = { "type" => "procedure", "target_code" => "0305010107", "authorization_kind" => "apac", "cid10" => "I10",
                "justification" => "Indicação documentada no prontuário", "suggested_color" => "yellow",
                "laudo" => { "clinical_summary" => RegulationApacHelpers::LAUDO_SUMMARY },
                "procedures" => [ { "sigtap_code" => "0305010107", "role" => "principal", "quantity" => 1 } ] }
      draft = CareRegulation::SaveDraft.call(consultation: consultation.reload, attrs: attrs, by: doctor, apac: true)
      expect(draft).to be_ok
      added = Consultations::AddAddendum.call(consultation: consultation.reload, by: doctor, reason: "Pedido de hemodiálise após a consulta",
                                              text: "Encaminhado para APAC")
      expect(added).to be_ok
      laudo = draft.payload.fetch(:request).reload.laudo
      expect(laudo.regulation_request.status).to eq("pending")
      expect(laudo_requests.where(document_id: laudo.id)).to exist
    end
  end
end
