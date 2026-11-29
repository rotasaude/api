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
  # Task 14: o número do boletim de ocorrência da perda do aparelho.
  POLICE_REPORT = "BOQZ-447/2026".freeze
  SECRETS = [ CID10, STOMA, "MotivoSigilosoQuartzo", "Quartzelina", "Quartzolina", COLLECTOR_DOCUMENT, "BOQZ-447" ].freeze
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

  # Task 14: a perda do aparelho em comodato. O boletim nunca vai para o log,
  # para o evento nem para a resposta; a lista por unidade não traz o nome do
  # paciente nem o boletim.
  it "comodato: o boletim da perda fora do log e do evento; a lista por unidade sem o nome do paciente nem o boletim" do
    farmacia = unit_location!(unit)
    pharmacist = pharmacy_staff!(farmacia, "pharmacist")
    patient = Patient.find(draft.patient_id)
    loan = device_loan!(patient: patient, health_unit: unit)
    sign_in_as(pharmacist)
    log = capture_log do
      json_post "/pharmacy/device_loans/#{loan.id}/loss", location_id: farmacia.id, expected_version: 1, police_report_number: SuppliesSecrecy::POLICE_REPORT
      expect(response).to have_http_status(:ok)
      absent!(response.body)
    end
    expect(log).to include("Pharmacy::DeviceLoansController#loss", "UPDATE \"device_loans\"")
    absent!(log)
    expect(DomainEvent.where(name: "device_loan.changed").sole.payload.keys).to match_array(%w[device_loan_id status user_id])
    absent!(payloads)
    expect(loan.reload).to have_attributes(status: "lost", police_report_number: SuppliesSecrecy::POLICE_REPORT)

    log = capture_log do
      get "/pharmacy/device_loans?health_unit_id=#{unit.id}"
      expect(response).to have_http_status(:ok)
      expect(json_body["items"].sole["id"]).to eq(loan.id)
      absent!(response.body)
      expect(response.body).not_to include(patient.full_name, "full_name", "police_report")
    end
    absent!(log)
    expect(loan.inspect).not_to include("BOQZ-447")
  end

  # Task 16 (D14; Q12): a planilha dos pacientes atuais. O CPF, o CNS, o CID e
  # o perfil nunca vão para o log, para os eventos, para as linhas gravadas nem
  # para o relatório; o arquivo fica cifrado e é apagado no apply.
  it "importação: o upload e o apply sem CPF, CNS, CID nem perfil no log, nos eventos, nas linhas e no relatório" do
    unit.update!(cnes: "2384299")
    patient = Patient.find(draft.patient_id).tap { |found| found.update!(cns: valid_cns(971)) }
    pair = verified_citizen!(72)
    header = SupplyEnrollmentImports::Reader::HEADER.join(";")
    csv = [ header,
            [ "estomia", patient.cpf, patient.cns, SuppliesSecrecy::CID10, "", "", "", "ileostomia", (Time.zone.today >> 3).iso8601, "2384299" ].join(";"),
            [ "estomia", pair.cpf, "", SuppliesSecrecy::CID10, "", "", "", "ileostomia", (Time.zone.today >> 3).iso8601, "2384299" ].join(";") ]
          .join("\r\n") + "\r\n"
    # Q29: o valor da planilha (em português) e o enum gravado (SuppliesSecrecy::STOMA) também.
    identifiers = [ patient.cpf, patient.cns, pair.cpf, "ileostomia" ]
    stepped_up!(pharmacy_admin!)

    log = capture_log do
      json_post "/pharmacy/supply_enrollment_imports", file_base64: Base64.strict_encode64(csv)
      expect(response).to have_http_status(:created)
      absent!(response.body)
      json_post "/pharmacy/supply_enrollment_imports/#{json_body['id']}/apply", expected_version: 2
      expect(response).to have_http_status(:ok)
      absent!(response.body)
      identifiers.each { |identifier| expect(response.body).not_to include(identifier) }
    end
    import = SupplyEnrollmentImport.sole
    expect(log).to include("Pharmacy::SupplyEnrollmentImportsController#apply", "INSERT INTO \"supply_enrollments\"")
    absent!(log)
    identifiers.each { |identifier| expect(log).not_to include(identifier) }
    expect(DomainEvent.where(name: %w[supply_enrollment_import.applied supply_enrollment.opened]).count).to eq(3)
    absent!(payloads)
    identifiers.each { |identifier| expect(payloads).not_to include(identifier) }
    stored = [ import.report.to_json, SupplyEnrollmentImportRow.all.map(&:attributes).to_json, import.inspect ].join("\n")
    absent!(stored)
    identifiers.each { |identifier| expect(stored).not_to include(identifier) }
    expect(import).to have_attributes(status: "applied", file_data: nil)
    expect(SupplyEnrollment.where(origin: "import").pluck(:cid10).uniq).to eq([ SuppliesSecrecy::CID10 ])
  end
end
