require "rails_helper"

# Módulo 26a, Task 5 (ADR 0044; contrato §3, §13 G1, G4, G12 #3–#5): os
# rascunhos de regulação valem na finalização e no adendo; "encaminhado" sem
# unidade passa pela regulação; o rascunho que deixou de valer fica em draft e
# volta no regulation_not_sent, sem travar a finalização nem o adendo.
RSpec.describe "Promoção dos pedidos de regulação (consulta e adendo)" do
  include ActiveSupport::Testing::TimeHelpers

  before { regulation_city! }
  let(:unit) { HealthUnit.create!(name: "UBS Promove #{SecureRandom.hex(2)}", kind: "ubs") }
  let(:doctor) { doctor!(unit) }
  let(:citizen) { verified_citizen!(11) }
  let(:attrs) { { "type" => "specialty", "target_code" => "225120", "cid10" => "I10",
                  "justification" => "Hipertensão resistente a três fármacos", "suggested_color" => "yellow" } }

  def draft!(consultation, by: doctor, **over)
    CareRegulation::SaveDraft.call(consultation: consultation, attrs: attrs.merge(over.transform_keys(&:to_s)), by: by).payload.fetch(:request)
  end

  # Designação a outro profissional pelo caminho real (o trigger da consulta
  # recusa trocar autora e CBO por update_columns).
  def reassign!(consultation, user)
    result = ConsultationDrafts::Reassign.call(consultation_id: consultation.id, user_id: user.id, reason: "Profissional saiu da unidade",
                                               by: staff_with("adm-#{SecureRandom.hex(2)}@cidade.gov.br", "municipal_admin"))
    raise "designação recusada: #{result.reason}" if result.failure?

    consultation.reload
  end

  def finalize!(consultation, outcome: { "outcome" => "referred" }, by: doctor)
    Consultations::SaveDraft.call(consultation: consultation, params: draft_body, by: by)
    Consultations::Finalize.call(consultation: consultation.reload, outcome_params: outcome, by: by)
  end

  it "finalizar com 'encaminhado' sem unidade promove o rascunho e não abre o referral do 17" do
    travel_to Time.zone.parse("2026-10-28 10:00") do
      consultation = started_consultation!(unit: unit, doctor: doctor, citizen: citizen)
      request = draft!(consultation)
      result = finalize!(consultation)
      expect(result).to be_ok
      expect(request.reload).to have_attributes(status: "pending", due_on: Date.new(2026, 11, 27), requester_user_id: doctor.id,
                                                requester_cbo: "225125", requested_at: Time.current, version: 2)
      expect(request.events.map(&:status)).to eq([ "pending" ])
      expect(request.events.sole.by_user_id).to eq(doctor.id)
      expect(result.payload[:appointment_request]).to be_nil
      expect(result.payload[:regulation_not_sent]).to eq([])
      expect(consultation.attendance.reload).to have_attributes(outcome: "referred", referral_regulated: true, referral_note: nil,
                                                                referral_unit_id: nil)
      expect(DomainEvent.where(name: "regulation_request.created").last.payload).to eq("regulation_request_id" => request.id, "user_id" => doctor.id)
    end
  end

  it "'encaminhado' sem unidade e sem pedido, com o interruptor ligado → regulation_request_required; com unidade, o referral de hoje" do
    consultation = started_consultation!(unit: unit, doctor: doctor, citizen: citizen)
    expect(finalize!(consultation, outcome: { "outcome" => "referred", "referral_note" => "Cardiologia" }).reason).to eq(:regulation_request_required)
    expect(consultation.reload.status).to eq("draft")
    other = HealthUnit.create!(name: "UBS Destino #{SecureRandom.hex(2)}", kind: "ubs")
    result = finalize!(consultation.reload, outcome: { "outcome" => "referred", "referral_unit_id" => other.id })
    expect(result.payload[:appointment_request].kind).to eq("referral")
    expect(result.payload[:attendance]).to have_attributes(referral_unit_id: other.id, referral_regulated: false)
  end

  it "falha do Close desfaz a promoção junto com a finalização (unidade de encaminhamento inexistente)" do
    consultation = started_consultation!(unit: unit, doctor: doctor, citizen: citizen)
    request = draft!(consultation)
    result = finalize!(consultation, outcome: { "outcome" => "referred", "referral_unit_id" => SecureRandom.uuid })
    expect(result.reason).to eq(:invalid_unit)
    expect(consultation.reload.status).to eq("draft")
    expect(request.reload).to have_attributes(status: "draft", version: 1, requested_at: nil)
    expect(request.events).to be_empty
    expect(DomainEvent.where(name: "regulation_request.created")).to be_empty
  end

  it "regulado pelo estado nasce external, fora da fila" do
    consultation = started_consultation!(unit: unit, doctor: doctor, citizen: citizen)
    request = draft!(consultation, state_regulated: true)
    finalize!(consultation, outcome: { "outcome" => "discharged" })
    expect(request.reload).to have_attributes(status: "external", state_regulated: true)
    expect(request.due_on).to be_present
    expect(request.events.map(&:status)).to eq([ "external" ])
    expect(DomainEvent.where(name: "regulation_request.created").last.payload).to eq("regulation_request_id" => request.id, "user_id" => doctor.id)
    expect(DomainEvent.where(name: "regulation_request.external")).to be_empty
  end

  it "adendo promove rascunho criado depois da finalização" do
    consultation = finalized_consultation!(unit: unit, doctor: doctor, citizen: citizen)
    request = draft!(consultation)
    result = Consultations::AddAddendum.call(consultation: consultation, by: doctor, reason: "Pedido de cardiologia esquecido",
                                             text: "Acrescento encaminhamento à cardiologia.")
    expect(result).to be_ok
    expect(request.reload).to have_attributes(status: "pending", addendum_id: result.payload[:addendum].id)
    expect(result.payload[:regulation_not_sent]).to eq([])
  end

  it "adendo nunca falha por rascunho inválido: o item saiu da lista do enfermeiro, o rascunho fica draft e aparece com index" do
    admin = staff_with("adm-#{SecureRandom.hex(2)}@cidade.gov.br", "municipal_admin")
    nurse = screener!(unit, cbo: "223505")
    consultation = finalized_consultation!(unit: unit, doctor: nurse, citizen: citizen)
    CareRegulation::NurseItems.add(target_type: "specialty", target_code: "225120", by: admin)
    request = draft!(consultation, by: nurse, cid10: nil, ciap2: "K86")
    CareRegulation::NurseItems.remove(target_type: "specialty", target_code: "225120", by: admin)
    result = Consultations::AddAddendum.call(consultation: consultation, by: nurse, reason: "Pedido de cardiologia esquecido",
                                             text: "Acrescento encaminhamento à cardiologia.")
    expect(result).to be_ok
    expect(result.payload[:regulation_not_sent]).to eq([ { index: 0, id: request.id, error: "cbo_not_allowed", path: "target_code" } ])
    expect(request.reload).to have_attributes(status: "draft", version: 1, addendum_id: nil)
    expect(DomainEvent.where(name: "regulation_request.created")).to be_empty
  end

  it "Review Focus 5: consulta designada à enfermeira finaliza; o pedido fora da lista fica draft com index; descartada apaga o rascunho" do
    consultation = started_consultation!(unit: unit, doctor: doctor, citizen: citizen)
    request = draft!(consultation)
    nurse = screener!(unit, cbo: "223505")
    reassign!(consultation, nurse)
    result = finalize!(consultation.reload, outcome: { "outcome" => "discharged" }, by: nurse)
    expect(result).to be_ok
    expect(consultation.reload.status).to eq("finalized")
    expect(result.payload[:regulation_not_sent]).to eq([ { index: 0, id: request.id, error: "cbo_not_allowed", path: "target_code" } ])
    expect(request.reload).to have_attributes(status: "draft", version: 1)
    expect(DomainEvent.where(name: "regulation_request.created")).to be_empty
    other = started_consultation!(unit: unit, doctor: doctor, citizen: verified_citizen!(12))
    orphan = draft!(other)
    ConsultationDrafts::Discard.call(consultation_id: other.id, reason: "Rascunho órfão da médica",
                                     by: staff_with("adm-#{SecureRandom.hex(2)}@cidade.gov.br", "municipal_admin"))
    expect(RegulationRequest.exists?(orphan.id)).to be(false)
  end

  it "válido e inválido na mesma finalização: um vai, o outro fica com index 1" do
    admin = staff_with("adm-#{SecureRandom.hex(2)}@cidade.gov.br", "municipal_admin")
    CareRegulation::NurseItems.add(target_type: "specialty", target_code: "225120", by: admin)
    consultation = started_consultation!(unit: unit, doctor: doctor, citizen: citizen)
    ok = draft!(consultation)                              # 225120, da lista do enfermeiro
    ok.update!(cid10: nil, ciap2: "K86")                   # o diagnóstico que vale para a enfermeira
    bad = draft!(consultation, target_code: "225250")      # fora da lista
    nurse = screener!(unit, cbo: "223505")
    reassign!(consultation, nurse)
    result = finalize!(consultation.reload, outcome: { "outcome" => "discharged" }, by: nurse)
    expect(result).to be_ok
    expect(ok.reload).to have_attributes(status: "pending", requester_user_id: nurse.id, requester_cbo: "223505")
    expect(result.payload[:regulation_not_sent]).to eq([ { index: 1, id: bad.id, error: "cbo_not_allowed", path: "target_code" } ])
    expect(bad.reload.status).to eq("draft")
  end

  it "diagnóstico que deixou de valer (G10): o rascunho do médico sem CID-10 válido para a enfermeira fica com o path do diagnóstico" do
    admin = staff_with("adm-#{SecureRandom.hex(2)}@cidade.gov.br", "municipal_admin")
    CareRegulation::NurseItems.add(target_type: "specialty", target_code: "225120", by: admin)
    consultation = started_consultation!(unit: unit, doctor: doctor, citizen: citizen)
    request = draft!(consultation)                         # cid10 I10, da médica
    nurse = screener!(unit, cbo: "223505")
    reassign!(consultation, nurse)
    result = finalize!(consultation.reload, outcome: { "outcome" => "referred" }, by: nurse)
    expect(result).to be_ok
    expect(result.payload[:regulation_not_sent]).to eq([ { index: 0, id: request.id, error: "cid10_not_allowed_for_cbo", path: "cid10" } ])
    expect(consultation.attendance.reload.outcome).to eq("referred") # G12 #4: o rascunho presente conta
  end

  it "interruptor desligado: o rascunho fica rascunho e o 'encaminhado' segue a regra de hoje" do
    consultation = started_consultation!(unit: unit, doctor: doctor, citizen: citizen)
    request = draft!(consultation)
    Platform::Features.set!(city: Current.city, key: "care_regulation", enabled: false, maintainer: ledi_maintainer!)
    result = finalize!(consultation, outcome: { "outcome" => "referred", "referral_note" => "Cardiologia" })
    expect(result).to be_ok
    expect(result.payload).not_to have_key(:regulation_not_sent)
    expect(request.reload.status).to eq("draft")
    expect(consultation.attendance.reload).to have_attributes(referral_note: "Cardiologia", referral_regulated: false)
  end

  describe "CareRegulation::Transition" do
    let(:request) { regulation_request! }

    it "grava situação, versão, andamento e publica só ids; versão velha → stale_version" do
      result = CareRegulation::Transition.call(request: request.lock!, to: "returned", by: doctor, reason: "Falta o exame de base",
                                               version: request.version)
      expect(result).to be_ok
      expect(request.reload).to have_attributes(status: "returned", version: 3)
      expect(request.events.last).to have_attributes(status: "returned", by_user_id: doctor.id)
      expect(DomainEvent.where(name: "regulation_request.returned").last.payload)
        .to eq("regulation_request_id" => request.id, "user_id" => doctor.id)
      expect(CareRegulation::Transition.call(request: request.lock!, to: "pending", by: doctor, version: 2).reason).to eq(:stale_version)
      expect(request.reload.status).to eq("returned")
    end

    it "pending do complemento publica complemented; sem autor, user_id nulo; publish: false não publica" do
      CareRegulation::Transition.call(request: request.lock!, to: "returned", by: doctor, reason: "Falta o exame de base")
      CareRegulation::Transition.call(request: request.lock!, to: "pending", by: nil, event: "complemented")
      expect(DomainEvent.where(name: "regulation_request.complemented").last.payload)
        .to eq("regulation_request_id" => request.id, "user_id" => nil)
      expect { CareRegulation::Transition.call(request: request.lock!, to: "returned", by: doctor, publish: false) }
        .not_to(change { DomainEvent.where(name: "regulation_request.returned").count })
      expect(request.reload.events.map(&:status)).to eq(%w[pending returned pending returned])
    end

    it "G1: missed nunca é situação atual; record_event! só grava o andamento e publica" do
      expect { CareRegulation::Transition.call(request: request.lock!, to: "missed", by: doctor) }.to raise_error(ArgumentError)
      version = request.reload.version
      CareRegulation::Transition.record_event!(request: request, status: "missed", by: nil)
      expect(request.reload).to have_attributes(status: "pending", version: version)
      expect(request.events.last.status).to eq("missed")
      expect(DomainEvent.where(name: "regulation_request.missed").last.payload)
        .to eq("regulation_request_id" => request.id, "user_id" => nil)
    end
  end
end

# Módulo 26b, Task 5 (contrato §3; Q6, Q13; pré-voo A-c17, A-n11, A13): o
# rascunho por laudo vale na finalização com o interruptor (lido fora da
# transação); o complemento troca o laudo e os procedimentos.
RSpec.describe "Pedido por laudo: promoção e complemento (26b)" do
  include ActiveSupport::Testing::TimeHelpers

  let!(:city) { apac_city! }
  let(:unit) { HealthUnit.create!(name: "UBS Laudo #{SecureRandom.hex(2)}", kind: "ubs") }
  let(:doctor) { doctor!(unit) }
  let(:regulator) { care_regulator! }

  def principal(code) = { "sigtap_code" => code, "role" => "principal", "quantity" => 1 }
  def secondary(code) = { "sigtap_code" => code, "role" => "secondary", "quantity" => 1 }

  let(:aih_attrs) do
    { "type" => "procedure", "target_code" => "0407030026", "authorization_kind" => "aih", "cid10" => "I10",
      "justification" => "Colelitíase sintomática com cólicas de repetição", "suggested_color" => "yellow",
      "laudo" => { "clinical_summary" => "Colelitíase com três episódios de cólica biliar", "character" => "elective", "clinic" => "01" },
      "procedures" => [ principal("0407030026") ] }
  end
  let(:oci_attrs) do
    { "type" => "procedure", "target_code" => "0901010014", "authorization_kind" => "oci", "cid10" => "I10",
      "justification" => "Nódulo palpável em mama esquerda", "suggested_color" => "yellow",
      "laudo" => { "clinical_summary" => "Nódulo de 2 cm no quadrante superior externo" },
      "procedures" => [ principal("0901010014"), secondary("0204030030"), secondary("0301010072") ] }
  end

  def draft!(attrs, consultation)
    result = CareRegulation::SaveDraft.call(consultation: consultation, attrs: attrs, by: doctor, apac: true)
    raise "rascunho recusado: #{result.reason} #{result.details}" if result.failure?

    result.payload.fetch(:request)
  end

  def finalize!(consultation)
    Consultations::SaveDraft.call(consultation: consultation, params: draft_body, by: doctor)
    Consultations::Finalize.call(consultation: consultation.reload, outcome_params: { "outcome" => "discharged" }, by: doctor)
  end

  def consultation! = started_consultation!(unit: unit, doctor: doctor, citizen: regulation_patient!(exam_seq!).last)

  def returned!(attrs = oci_attrs)
    consultation = consultation!
    request = draft!(attrs, consultation)
    expect(finalize!(consultation)).to be_ok
    request.reload
    result = CareRegulation::Decide.call(request: request, decision: "return", reason: "Falta a mamografia anterior",
                                         version: request.version, by: regulator)
    raise "devolução recusada: #{result.reason}" if result.failure?

    request.reload
  end

  def complement(request, **attrs)
    CareRegulation::Complement.call(request: request, attrs: { "justification" => "Mamografia anterior anexada ao prontuário" }
                                      .merge(attrs.transform_keys(&:to_s)), version: request.version, by: doctor)
  end

  def switch!(enabled) = Platform::Features.set!(city: city, key: Regulation::ApacGate::KEY, enabled: enabled, maintainer: ledi_maintainer!)

  it "finalizar promove o rascunho `aih` a `pending` com o laudo" do
    consultation = consultation!
    request = draft!(aih_attrs, consultation)
    result = finalize!(consultation)
    expect(result).to be_ok
    expect(result.payload[:regulation_not_sent]).to eq([])
    expect(request.reload).to have_attributes(status: "pending", authorization_kind: "aih")
    expect(request.laudo).to have_attributes(version: 1, character: "elective", clinic: "01", cid_principal: "I10")
    expect(request.requested_procedures.map(&:sigtap_code)).to eq(%w[0407030026])
    expect(DomainEvent.where(name: "regulation_request.created").last.payload).to eq("regulation_request_id" => request.id, "user_id" => doctor.id)
  end

  it "interruptor desligado entre o rascunho e a finalização → not_sent invalid_target, rascunho intocado (Review Focus 5)" do
    consultation = consultation!
    request = draft!(aih_attrs, consultation)
    switch!(false)
    result = finalize!(consultation)
    expect(result).to be_ok
    expect(result.payload[:regulation_not_sent]).to eq([ { index: 0, id: request.id, error: "invalid_target", path: "authorization_kind" } ])
    expect(request.reload).to have_attributes(status: "draft", version: 1)
    expect(request.laudo.version).to eq(1)
    expect(request.events).to be_empty
  end

  it "o laudo que deixou de valer na finalização volta no not_sent com o path do laudo (sem o texto)" do
    consultation = consultation!
    request = draft!(oci_attrs, consultation)
    request.laudo.update!(clinical_summary: "curto")
    result = finalize!(consultation)
    expect(result.payload[:regulation_not_sent]).to eq([ { index: 0, id: request.id, error: "invalid_request", path: "laudo.clinical_summary" } ])
    expect(request.reload.status).to eq("draft")
  end

  describe "complemento (Q13, A13, A-n11)" do
    it "complemento de pedido `oci` devolvido troca laudo e procedimentos" do
      request = returned!
      result = complement(request, laudo: { "clinical_summary" => "Nódulo de 2 cm, mamografia BI-RADS 4 anexada" },
                                   procedures: [ principal("0901010014"), secondary("0205020097"), secondary("0301010307") ])
      expect(result).to be_ok
      expect(request.reload.status).to eq("pending")
      expect(request.laudo).to have_attributes(version: 2, clinical_summary: "Nódulo de 2 cm, mamografia BI-RADS 4 anexada")
      expect(request.requested_procedures.map(&:sigtap_code)).to eq(%w[0901010014 0205020097 0301010307])
    end

    it "sem laudo nem procedimentos no corpo, mantém os guardados (A13)" do
      request = returned!
      expect(complement(request)).to be_ok
      expect(request.reload.laudo).to have_attributes(version: 1, clinical_summary: "Nódulo de 2 cm no quadrante superior externo")
      expect(request.requested_procedures.map(&:sigtap_code)).to eq(%w[0901010014 0204030030 0301010072])
    end

    it "recusa do LaudoRules no complemento volta com o path; nada muda" do
      request = returned!
      result = complement(request, procedures: [ principal("0901010014"), secondary("0301010072") ])
      expect([ result.reason, result.details ]).to eq([ :oci_needs_two_secondaries, { path: "procedures" } ])
      expect(request.reload).to have_attributes(status: "returned")
      expect(request.requested_procedures.size).to eq(3)
    end

    # Q35 (Task 15): com a assinatura do laudo CONCLUÍDA, o complemento não
    # muda CID principal/secundário, resumo, achados, caráter, clínica nem
    # procedimentos → 422 laudo_signed path laudo; só a justificativa do 26a.
    # Pendente ou recusada: a regra da Task 5 (o pendente assina o laudo novo).
    def laudo_signature!(request, status: "signed")
      SignatureRequest.create!(document_type: "RegulationLaudo", document_id: request.laudo.id, author_user_id: doctor.id,
                               consultation_id: request.consultation_id, status: status,
                               resolved_at: (Time.current if %w[signed returned_to_paper].include?(status)))
    end

    def expect_laudo_signed(request, **attrs)
      before = [ request.laudo.reload.version, request.requested_procedures.reload.map(&:sigtap_code), request.cid10 ]
      result = complement(request, **attrs)
      expect([ result.reason, result.details ]).to eq([ :laudo_signed, { path: "laudo" } ])
      request.reload
      expect([ request.status, request.laudo.version, request.requested_procedures.map(&:sigtap_code), request.cid10 ])
        .to eq([ "returned", *before ])
    end

    it "laudo assinado: outro CID principal (cid10) → laudo_signed" do
      request = returned!
      laudo_signature!(request)
      expect_laudo_signed(request, cid10: "E119")
    end

    it "laudo assinado: outro CID secundário → laudo_signed" do
      request = returned!
      laudo_signature!(request)
      expect_laudo_signed(request, laudo: { "clinical_summary" => "Nódulo de 2 cm no quadrante superior externo", "cid_secondary" => "E11" })
    end

    it "laudo assinado: outro resumo clínico → laudo_signed" do
      request = returned!
      laudo_signature!(request)
      expect_laudo_signed(request, laudo: { "clinical_summary" => "Nódulo de 3 cm com retração de pele" })
    end

    it "laudo assinado: achados novos → laudo_signed" do
      request = returned!
      laudo_signature!(request)
      expect_laudo_signed(request, laudo: { "clinical_summary" => "Nódulo de 2 cm no quadrante superior externo",
                                            "findings" => "Mamografia BI-RADS 4" })
    end

    it "laudo assinado: outra clínica (AIH) → laudo_signed" do
      request = returned!(aih_attrs)
      laudo_signature!(request)
      expect_laudo_signed(request, laudo: aih_attrs["laudo"].merge("clinic" => "03"))
    end

    it "laudo assinado: outro caráter (AIH) → laudo_signed" do
      request = returned!(aih_attrs)
      laudo_signature!(request)
      expect_laudo_signed(request, laudo: aih_attrs["laudo"].merge("character" => "urgent"))
    end

    it "laudo assinado: outros procedimentos → laudo_signed" do
      request = returned!
      laudo_signature!(request)
      expect_laudo_signed(request, procedures: [ principal("0901010014"), secondary("0205020097"), secondary("0301010307") ])
    end

    it "laudo assinado: só a justificativa muda; o laudo reenviado igual não sobe a versão" do
      request = returned!
      laudo_signature!(request)
      result = complement(request, laudo: oci_attrs["laudo"], procedures: oci_attrs["procedures"], cid10: "I10")
      expect(result).to be_ok
      expect(request.reload).to have_attributes(status: "pending", justification: "Mamografia anterior anexada ao prontuário")
      expect(request.laudo.version).to eq(1)
    end

    it "assinatura pendente: o complemento troca o laudo e o pedido pendente assina o laudo novo" do
      request = returned!
      signature = laudo_signature!(request, status: "pending")
      result = complement(request, cid10: "E119", laudo: { "clinical_summary" => "Nódulo de 3 cm com retração de pele" })
      expect(result).to be_ok
      expect(request.reload.laudo).to have_attributes(version: 2, cid_principal: "E119", clinical_summary: "Nódulo de 3 cm com retração de pele")
      expect(signature.reload.status).to eq("pending")
      doctor.professional.update!(cpf: SignatureHelpers::DOCTOR_CPF) # o esquema exige o CPF do solicitante
      expect(Signatures::Canonical.regulation_laudo(request.laudo).document["laudo"])
        .to include("cid_principal" => "E119", "clinical_summary" => "Nódulo de 3 cm com retração de pele")
    end

    it "assinatura recusada (de volta ao papel): o complemento troca, como na Task 5" do
      request = returned!
      laudo_signature!(request, status: "returned_to_paper")
      expect(complement(request, cid10: "E119")).to be_ok
      expect(request.reload.laudo).to have_attributes(cid_principal: "E119", version: 2)
    end

    it "laudo assinado: outro ciap2 é aceito (Q54: fora do canônico); outro cid10 → laudo_signed" do
      request = returned!
      laudo_signature!(request)
      expect_laudo_signed(request, cid10: "E119")
      result = complement(request.reload, ciap2: "K86")
      expect(result).to be_ok
      expect(request.reload).to have_attributes(status: "pending", ciap2: "K86", cid10: "I10")
      expect(request.laudo.version).to eq(1)
    end

    it "laudo assinado e SIGTAP nova que invalida um código: o complemento só com a justificativa passa (item 2)" do
      request = returned!
      laudo_signature!(request)
      # A OCI de dezembro perde a compatibilidade com a mamografia (0204030030).
      apac_release!(Time.zone.today.next_month.strftime("%Y%m"),
                    procedures: { "0901010014" => [ "OCI DE DEZEMBRO", %w[06] ], "0301010072" => [ "CONSULTA", %w[07] ] },
                    compatibilities: [ [ "0901010014", "06", "0301010072", "07", "1" ] ])
      travel_to Time.zone.today.next_month.beginning_of_month.in_time_zone.change(hour: 10)
      expect(complement(request)).to be_ok
      expect(request.reload).to have_attributes(status: "pending", justification: "Mamografia anterior anexada ao prontuário")
      expect(request.laudo.version).to eq(1)
    end

    it "laudo assinado: procedimentos reenviados em outra ordem passam (item 4)" do
      request = returned!
      laudo_signature!(request)
      result = complement(request, laudo: oci_attrs["laudo"],
                                   procedures: [ secondary("0301010072"), principal("0901010014"), secondary("0204030030") ])
      expect(result).to be_ok
      expect(request.reload.laudo.version).to eq(1)
    end

    it "laudo AIH assinado reenviado idêntico, com caráter e clínica: passa (item 4)" do
      request = returned!(aih_attrs)
      laudo_signature!(request)
      result = complement(request, cid10: "I10", laudo: aih_attrs["laudo"].merge("clinical_summary" => " #{aih_attrs['laudo']['clinical_summary']} "),
                                   procedures: aih_attrs["procedures"])
      expect(result).to be_ok
      expect(request.reload.laudo).to have_attributes(version: 1, character: "elective", clinic: "01")
    end

    it "laudo assinado: quantidade como texto (\"1\") recebe a recusa do LaudoRules, não laudo_signed (fix 2)" do
      request = returned!
      laudo_signature!(request)
      procedures = oci_attrs["procedures"].map { |item| item.merge("quantity" => "1") }
      result = complement(request, procedures: procedures)
      expect([ result.reason, result.details ]).to eq([ :invalid_request, { path: "procedures[0].quantity" } ])
      expect(request.reload).to have_attributes(status: "returned")
      expect(request.laudo.version).to eq(1)
    end

    it "trava do pedido de assinatura esgota (lock_timeout) → stale_version, nada gravado (item 3)" do
      request = returned!
      laudo_signature!(request, status: "pending")
      allow(SignatureRequest).to receive(:lock).and_raise(ActiveRecord::LockWaitTimeout)
      result = complement(request, laudo: { "clinical_summary" => "Nódulo de 3 cm com retração de pele" })
      expect(result.reason).to eq(:stale_version)
      expect(request.reload).to have_attributes(status: "returned", justification: "Nódulo palpável em mama esquerda")
      expect(request.laudo).to have_attributes(version: 1, clinical_summary: "Nódulo de 2 cm no quadrante superior externo")
    end

    it "sem assinatura, o cid10 troca" do
      other = returned!
      expect(complement(other, cid10: "E119")).to be_ok
      expect(other.reload).to have_attributes(cid10: "E119")
      expect(other.laudo).to have_attributes(cid_principal: "E119", version: 2)
    end

    it "interruptor desligado → invalid_target path authorization_kind (A-n11)" do
      request = returned!
      switch!(false)
      result = complement(request)
      expect([ result.reason, result.details ]).to eq([ :invalid_target, { path: "authorization_kind" } ])
      expect(request.reload.status).to eq("returned")
    end
  end
end
