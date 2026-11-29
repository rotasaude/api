require "rails_helper"

# Módulo 27 insumos (contrato §9; Q22): o sigilo dos programas de insumos. A
# Task 19 estende este arquivo (dispensação, quem retira, laudo, comodato,
# importação). Aqui, o bloco `supply_programs` do rascunho da consulta: o CID,
# o perfil e o motivo da exceção de cota ficam em claro em
# `consultations.draft_items` só enquanto a consulta é rascunho (Q22). Nunca
# vão para o log da requisição, para a URL nem para o payload de um evento; a
# finalização e o descarte do rascunho zeram o bloco.
module SuppliesSecrecy
  # Palavras únicas: a varredura compara bytes.
  CID10 = "N185".freeze
  STOMA = "ileostomy".freeze
  REASON = "MotivoSigilosoQuartzo da exceção de cota".freeze
  # Task 10: o nome do profissional do laudo externo.
  PROFESSIONAL = "Dra. Quartzelina Sigilosa".freeze
  # Task 11: quem retira (nome e documento) na retirada pela inscrição.
  COLLECTOR_NAME = "Joana Quartzolina".freeze
  COLLECTOR_DOCUMENT = "RGQZ98765".freeze
  SECRETS = [ CID10, STOMA, "MotivoSigilosoQuartzo", "Quartzelina", "Quartzolina", COLLECTOR_DOCUMENT ].freeze
end

RSpec.describe "Sigilo dos insumos", type: :request do
  before do
    @city = supplies_city!
    Platform::Features.set!(city: @city, key: SupplyPrograms::Gate::KEY, enabled: true, maintainer: ledi_maintainer!)
    CityCatalog.reset_cache!
    ciap2_release!; cid10_release!; sigtap_release!
    quota_rules!(program: "ostomy", rules: [ { group: "ostomy_bag", kind: "fixed", quantity: 60 } ])
  end

  let(:unit) { create_unit }
  let(:doctor) { doctor!(unit) }
  let!(:draft) { started_consultation!(unit: unit, doctor: doctor, citizen: verified_citizen!(1)) }
  let(:line) do
    { "action" => "open", "program" => "ostomy", "cid10" => SuppliesSecrecy::CID10, "profile" => { "stoma_type" => SuppliesSecrecy::STOMA },
      "valid_until" => (Time.zone.today >> 6).iso8601, "preferred_unit_id" => unit.id,
      "quota_overrides" => [ { "group" => "ostomy_bag", "quantity" => 90 } ], "override_reason" => SuppliesSecrecy::REASON }
  end

  def json_patch(path, params) = patch(path, params: params.to_json, headers: { "CONTENT_TYPE" => "application/json" })
  def payloads = DomainEvent.all.map { |event| event.payload.to_json }.join("\n")

  def save_draft!
    json_patch "/attendance/consultations/#{draft.id}", draft_body.merge("supply_programs" => [ line ])
    expect(response).to have_http_status(:ok)
    # O marcador é real: a resposta ao autor traz o bloco.
    expect(json_body["supply_programs"].sole).to include("cid10" => SuppliesSecrecy::CID10, "override_reason" => SuppliesSecrecy::REASON)
  end

  def absent!(text)
    SuppliesSecrecy::SECRETS.each { |secret| expect(text).not_to include(secret) }
  end

  it "salvar e finalizar: o bloco nunca no log nem nos eventos; a finalização zera o bloco" do
    sign_in_as(doctor)
    log = capture_log do
      save_draft!
      json_post "/attendance/consultations/#{draft.id}/finalize", outcome: { outcome: "discharged" }
      expect(response).to have_http_status(:ok)
      expect(json_body).not_to have_key("supply_programs")
    end
    # O log capturou as duas requisições (corpo filtrado e SQL).
    expect(log).to include("ConsultationsController#update", "ConsultationsController#finalize", "INSERT INTO \"supply_enrollments\"")
    absent!(log)
    expect(DomainEvent.where(name: %w[consultation.finalized supply_enrollment.opened]).count).to eq(2)
    absent!(payloads)
    expect(DomainEvent.find_by!(name: "supply_enrollment.opened").payload.keys).to match_array(%w[supply_enrollment_id consultation_id user_id])
    expect(draft.reload).to have_attributes(status: "finalized", draft_items: {})
    expect(SupplyEnrollment.sole).to have_attributes(cid10: SuppliesSecrecy::CID10, override_reason: SuppliesSecrecy::REASON)
  end

  it "descartar o rascunho zera o bloco; nem o log nem o evento do descarte o levam" do
    sign_in_as(doctor)
    log = capture_log { save_draft! }
    expect(log).to include("ConsultationsController#update")
    absent!(log)
    expect(draft.reload.draft_items["supply_programs"]).to be_present

    admin = staff_with("admin-#{SecureRandom.hex(3)}@cidade.gov.br", "municipal_admin")
    discarded = ConsultationDrafts::Discard.call(consultation_id: draft.id, reason: "Profissional desligada da unidade, rascunho sem dono",
                                                 by: admin, city: @city)
    expect(discarded).to be_ok
    expect(draft.reload).to have_attributes(status: "discarded", draft_items: {})
    expect(DomainEvent.where(name: "consultation.draft_discarded").count).to eq(1)
    absent!(payloads)
    expect(SupplyEnrollment.count).to eq(0)
  end

  # Task 10: a inscrição pela farmácia com o laudo externo. O CID, o perfil e
  # o nome do profissional do laudo nunca vão para o log nem para o payload
  # dos eventos (opened e a trilha); a lista da farmácia não traz o CID.
  it "farmácia: o POST do laudo fora do log e dos eventos; a lista sem o CID" do
    farmacia = unit_location!(unit)
    pharmacist = pharmacy_staff!(farmacia, "pharmacist")
    report = { "professional_name" => SuppliesSecrecy::PROFESSIONAL, "council" => "COREN", "council_state" => "PR", "council_number" => "98765",
               "issued_on" => Time.zone.today.iso8601 }
    sign_in_as(pharmacist)
    log = capture_log do
      json_post "/pharmacy/supply_enrollments", location_id: farmacia.id, patient_id: draft.patient_id, program: "ostomy", cid10: SuppliesSecrecy::CID10,
                                                profile: { "stoma_type" => SuppliesSecrecy::STOMA }, preferred_unit_id: unit.id,
                                                valid_until: (Time.zone.today >> 3).iso8601, external_report: report
      expect(response).to have_http_status(:created)
      absent!(response.body)
    end
    expect(log).to include("Pharmacy::SupplyEnrollmentsController#create", "INSERT INTO \"supply_enrollments\"")
    absent!(log)
    expect(DomainEvent.where(name: %w[supply_enrollment.opened clinical_record.viewed]).count).to eq(2)
    absent!(payloads)
    expect(SupplyEnrollment.sole).to have_attributes(cid10: SuppliesSecrecy::CID10, external_report: report, origin: "external_report")

    log = capture_log do
      get "/pharmacy/supply_enrollments?patient_id=#{draft.patient_id}"
      expect(response).to have_http_status(:ok)
      expect(json_body["items"].size).to eq(1)
      absent!(response.body)
    end
    absent!(log)
    absent!(payloads)
  end

  # Task 11: a retirada pelo auxiliar, por terceiro, acima da cota com o
  # código do farmacêutico. Nome e documento de quem retira, o motivo da
  # exceção e o código TOTP nunca no log nem nos eventos; a resposta traz só
  # o nome de quem retira.
  it "retirada: coletor, motivo da exceção e o código TOTP fora do log e dos eventos; a resposta só com o nome" do
    # Task 13 (D12): a bolsa só sai no ponto de estomia (nunca a UBS).
    farmacia = unit_location!(HealthUnit.create!(name: "Ambulatório de Estomia", kind: "other", ostomy_service: true))
    pharmacist = step_up_enrolled!(pharmacy_staff!(farmacia, "pharmacist"))
    assistant = pharmacy_staff!(farmacia, "pharmacy_assistant")
    bag = supply_item!(group: "ostomy_bag")
    lot = supply_lot!(farmacia, item: bag, quantity: "200")
    enrollment = supply_enrollment!(patient: Patient.find(draft.patient_id), program: "ostomy",
                                    quotas: [ { "rule_id" => nil, "group" => "ostomy_bag", "quantity" => 60, "period_days" => 30 } ])
    code = ROTP::TOTP.new(pharmacist.reload.otp_secret).now
    sign_in_as(assistant)
    log = capture_log do
      json_post "/pharmacy/supply_dispensations", location_id: farmacia.id, enrollment_id: enrollment.id,
                                                  items: [ { supply_catalog_item_id: bag.id, lot_id: lot.id, quantity: "90" } ],
                                                  collector: { name: SuppliesSecrecy::COLLECTOR_NAME, document: SuppliesSecrecy::COLLECTOR_DOCUMENT },
                                                  override: { reason: SuppliesSecrecy::REASON, pharmacist_user_id: pharmacist.id, code: code }
      expect(response).to have_http_status(:created)
      expect(json_body["collector"]).to eq("name" => SuppliesSecrecy::COLLECTOR_NAME)
      expect(response.body).not_to include(SuppliesSecrecy::COLLECTOR_DOCUMENT, "MotivoSigilosoQuartzo")
    end
    expect(log).to include("Pharmacy::SupplyDispensationsController#create", "INSERT INTO \"dispensations\"", "INSERT INTO \"dispensation_items\"")
    absent!(log)
    expect(log).not_to include("\"#{code}\"")
    expect(log.lines.grep(/Parameters:/).join).not_to include(code)
    expect(DomainEvent.where(name: "dispensation.recorded").count).to eq(1)
    absent!(payloads)
    expect(payloads).not_to include(code)
    expect(Dispensation.sole).to have_attributes(collector_name: SuppliesSecrecy::COLLECTOR_NAME, collector_document: SuppliesSecrecy::COLLECTOR_DOCUMENT)
    expect(DispensationItem.sole).to have_attributes(quota_override_reason: SuppliesSecrecy::REASON, override_by_user_id: pharmacist.id)
  end
end
