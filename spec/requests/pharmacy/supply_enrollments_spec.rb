require "rails_helper"

# Módulo 27 (contrato §3–§4; Task 10): a farmácia inscreve com o laudo externo
# (POST /pharmacy/supply_enrollments: farmacêutico de um local `unit` ativo,
# validade até 3 meses; reativa a inativa do programa) e lê as inscrições do
# paciente com o saldo do ciclo de cada cota (GET ?patient_id=, nominal, com
# trilha, sem CID, perfil nem laudo). Review Focus 4: com uma ativa do
# programa (inclusive a que entra depois da leitura, antes da trava, ou no
# índice único), 409 `enrollment_exists` e nada gravado. Relógio fixo
# (travel_to) em todo exemplo: a validade, o laudo e o ciclo saem de `now`.
RSpec.describe "Farmácia — inscrição pelo laudo externo e saldos", type: :request do
  include ActiveSupport::Testing::TimeHelpers

  def now = Time.zone.local(2026, 11, 25, 10)
  around { |example| travel_to(now) { example.run } }

  before do
    city = supplies_city!
    Platform::Features.set!(city: city, key: SupplyPrograms::Gate::KEY, enabled: true, maintainer: ledi_maintainer!)
    CityCatalog.reset_cache!
    cid10_release!
    quota_rules!(program: "diabetes", rules: [ { group: "glucose_strip", kind: "per_prescription", factor_field: "measurements_per_day" },
                                               { group: "lancet", kind: "fixed", quantity: 100 } ])
  end

  let!(:central) { central_location! }
  let(:unit) { create_unit("UBS Jardim das Flores") }
  let!(:farmacia) { unit_location!(unit) }
  let(:pharmacist) { pharmacy_staff!(farmacia, "pharmacist") }
  let(:assistant) { pharmacy_staff!(farmacia, "pharmacy_assistant") }
  let(:consultation) { pharmacy_consultation! }
  let(:patient) { consultation.patient }
  let(:today) { now.to_date }
  let(:report) do
    { "professional_name" => "Dra. Helena Prado", "council" => "CRM", "council_state" => "PR", "council_number" => "123456",
      "issued_on" => (today - 3).iso8601 }
  end
  let(:rules) { SupplyQuotaRule.active.where(program: "diabetes").order(:position).to_a }
  let(:computed) do
    [ { "rule_id" => rules.first.id, "group" => "glucose_strip", "quantity" => 90, "period_days" => 30 },
      { "rule_id" => rules.last.id, "group" => "lancet", "quantity" => 100, "period_days" => 30 } ]
  end

  def body(**over)
    { location_id: farmacia.id, patient_id: patient.id, program: "diabetes", cid10: "E119", profile: SuppliesHelpers::SUPPLY_PROFILES["diabetes"],
      preferred_unit_id: unit.id, valid_until: (today >> 3).iso8601, external_report: report }.merge(over)
  end

  def enroll(**over) = json_post("/pharmacy/supply_enrollments", body(**over))
  def events(name) = DomainEvent.where(name: name)
  def nothing_saved! = expect([ SupplyEnrollment.count, SupplyEnrollmentEvent.count, events(%w[supply_enrollment.opened supply_enrollment.renewed clinical_record.viewed]).count ]).to eq([ 0, 0, 0 ])

  describe "POST /pharmacy/supply_enrollments" do
    it "farmacêutico inscreve com laudo de 3 meses → 201 `origin: external_report`, a cota calculada, evento e trilha só com ids" do
      sign_in_as(pharmacist)
      enroll
      expect(response).to have_http_status(:created)
      enrollment = SupplyEnrollment.sole
      expect(json_body).to eq("id" => enrollment.id, "program" => "diabetes", "status" => "active", "valid_until" => (today >> 3).iso8601,
                              "preferred_unit" => { "id" => unit.id, "name" => unit.name }, "quotas" => computed, "last_withdrawal_at" => nil,
                              "version" => 1)
      expect(enrollment).to have_attributes(origin: "external_report", patient_id: patient.id, cid10: "E119", profile: SuppliesHelpers::SUPPLY_PROFILES["diabetes"],
                                            external_report: report, opened_by_user_id: pharmacist.id, opened_in_consultation_id: nil)
      expect(enrollment.events.sole).to have_attributes(kind: "opened", origin: "external_report", user_id: pharmacist.id, consultation_id: nil)
      expect(events("supply_enrollment.opened").sole.payload).to eq("supply_enrollment_id" => enrollment.id, "consultation_id" => nil,
                                                                    "user_id" => pharmacist.id)
      expect(events("clinical_record.viewed").sole.payload).to include("patient_id" => patient.id, "user_id" => pharmacist.id, "access" => "pharmacy")
    end

    it "validade de 4 meses → `invalid_validity`; hoje também; o último dia do 3º mês passa" do
      sign_in_as(pharmacist)
      enroll(valid_until: (today >> 4).iso8601)
      expect([ response.status, json_body["error"], json_body["path"] ]).to eq([ 422, "invalid_validity", "valid_until" ])
      enroll(valid_until: today.iso8601)
      expect([ response.status, json_body["error"], json_body["path"] ]).to eq([ 422, "invalid_validity", "valid_until" ])
      enroll(valid_until: "2026-02-30")
      expect([ response.status, json_body["path"] ]).to eq([ 422, "valid_until" ])
      nothing_saved!
      enroll(valid_until: (today >> 3).iso8601)
      expect(response).to have_http_status(:created)
    end

    it "conselho `CRO` → path `external_report.council`, com todas as recusas do laudo; nada gravado" do
      sign_in_as(pharmacist)
      enroll(external_report: report.merge("council" => "CRO", "council_state" => "pr", "issued_on" => (today + 1).iso8601, "extra" => "x"))
      expect(response).to have_http_status(:unprocessable_entity)
      expect(json_body["error"]).to eq("invalid_request")
      expect(json_body["path"]).to eq("external_report.extra")
      expect(json_body["problems"].map { |problem| problem["path"] })
        .to eq(%w[external_report.extra external_report.council external_report.council_state external_report.issued_on])
      enroll(external_report: report.merge("council" => "CRO"))
      expect([ response.status, json_body["error"], json_body["path"] ]).to eq([ 422, "invalid_request", "external_report.council" ])
      enroll(external_report: nil)
      expect([ response.status, json_body["path"] ]).to eq([ 422, "external_report" ])
      nothing_saved!
    end

    it "CID fora do programa, perfil inválido, unidade e chave desconhecida → 422 com o path, sem o valor" do
      sign_in_as(pharmacist)
      enroll(cid10: "I10")
      expect([ response.status, json_body["error"], json_body["path"] ]).to eq([ 422, "cid_not_in_program", "cid10" ])
      enroll(cid10: "Z999")
      expect([ response.status, json_body["error"], json_body["path"] ]).to eq([ 422, "invalid_cid10", "cid10" ])
      enroll(profile: { "insulin_type" => "nph" })
      expect([ response.status, json_body["error"], json_body["path"] ]).to eq([ 422, "invalid_profile", "profile.applications_per_day" ])
      enroll(preferred_unit_id: SecureRandom.uuid)
      expect([ response.status, json_body["path"] ]).to eq([ 422, "preferred_unit_id" ])
      enroll(program: "asthma")
      expect([ response.status, json_body["path"] ]).to eq([ 422, "program" ])
      enroll(quota_overrides: [])
      expect([ response.status, json_body["path"] ]).to eq([ 422, "quota_overrides" ])
      enroll(patient_id: SecureRandom.uuid)
      expect([ response.status, json_body["path"] ]).to eq([ 422, "patient_id" ])
      expect(response.body).not_to include("I10", "Z999")
      nothing_saved!
    end

    it "auxiliar → 403; farmacêutico de outro local → 403; sem `supply_programs` → 403 com a chave; chave na query → 422" do
      sign_in_as(assistant)
      enroll
      expect([ response.status, json_body ]).to eq([ 403, { "error" => "missing_role" } ])
      sign_in_as(pharmacy_staff!(unit_location!, "pharmacist"))
      enroll
      expect(response).to have_http_status(:forbidden)
      sign_in_as(pharmacist)
      post "/pharmacy/supply_enrollments?cid10=E119", params: body.to_json, headers: { "CONTENT_TYPE" => "application/json" }
      expect([ response.status, json_body["path"] ]).to eq([ 422, "cid10" ])
      Platform::Features.set!(city: Current.city, key: SupplyPrograms::Gate::KEY, enabled: false, maintainer: ledi_maintainer!)
      CityCatalog.reset_cache!
      enroll
      expect([ response.status, json_body ]).to eq([ 403, { "error" => "feature_disabled", "feature" => "supply_programs" } ])
      nothing_saved!
    end

    it "ativa existente do programa → 409 `enrollment_exists`, nada gravado" do
      existing = supply_enrollment!(patient: patient, program: "diabetes", quotas: [])
      sign_in_as(pharmacist)
      enroll
      expect([ response.status, json_body ]).to eq([ 409, { "error" => "enrollment_exists", "path" => "program" } ])
      expect(SupplyEnrollment.sole).to have_attributes(id: existing.id, version: 1)
      expect([ SupplyEnrollmentEvent.count, events(%w[supply_enrollment.opened clinical_record.viewed]).count ]).to eq([ 0, 0 ])
    end

    # Review Focus 4: a consulta abre a inscrição depois da leitura do pedido e
    # antes da trava do paciente; sob a trava, a farmácia a vê.
    it "ativa criada depois da leitura, antes da trava → 409, nada gravado (Review Focus 4)" do
      allow(SupplyPrograms::ExternalReport).to receive(:parse).and_wrap_original do |original, *args, **kwargs|
        original.call(*args, **kwargs).tap { supply_enrollment!(patient: patient, program: "diabetes", quotas: []) }
      end
      sign_in_as(pharmacist)
      enroll
      expect([ response.status, json_body["error"] ]).to eq([ 409, "enrollment_exists" ])
      expect(SupplyEnrollment.sole.origin).to eq("import")
      expect([ SupplyEnrollmentEvent.count, events(%w[supply_enrollment.opened clinical_record.viewed]).count ]).to eq([ 0, 0 ])
    end

    # A15 da Task 9: a outra ativa entra entre a conferência e a gravação; o
    # índice único parcial recusa no savepoint.
    it "corrida no índice único → 409 pelo savepoint, nada gravado da farmácia" do
      allow(SupplyEnrollment).to receive(:create!).and_wrap_original do |original, *args, **kwargs|
        allow(SupplyEnrollment).to receive(:create!).and_call_original
        supply_enrollment!(patient: patient, program: "diabetes", quotas: [])
        original.call(*args, **kwargs)
      end
      sign_in_as(pharmacist)
      enroll
      expect([ response.status, json_body ]).to eq([ 409, { "error" => "enrollment_exists", "path" => "program" } ])
      expect(SupplyEnrollment.where(origin: "external_report").count).to eq(0)
      expect([ SupplyEnrollmentEvent.count, events(%w[supply_enrollment.opened clinical_record.viewed]).count ]).to eq([ 0, 0 ])
    end

    it "inativa do programa → reativada: mesmo id, `version` +1, a origem fica, laudo e cota novos, sem a consulta da renovação antiga, evento `renewed`" do
      inactive = supply_enrollment!(patient: patient, program: "diabetes", quotas: [], status: "inactive", activated_at: now - 200.days,
                                    valid_until: today - 10, renewed_in_consultation: consultation)
      closed = supply_enrollment!(patient: patient, program: "ostomy", quotas: [])
      closed.update!(status: "closed", version: 2)
      sign_in_as(pharmacist)
      enroll
      expect(response).to have_http_status(:created)
      expect(json_body).to include("id" => inactive.id, "status" => "active", "version" => 2, "quotas" => computed,
                                   "valid_until" => (today >> 3).iso8601)
      expect(inactive.reload).to have_attributes(status: "active", origin: "import", cid10: "E119", external_report: report,
                                                 activated_at: now, version: 2, renewed_in_consultation_id: nil)
      expect(SupplyEnrollment.count).to eq(2)
      expect(inactive.events.sole).to have_attributes(kind: "renewed", origin: "external_report", user_id: pharmacist.id)
      expect(events("supply_enrollment.renewed").sole.payload).to eq("supply_enrollment_id" => inactive.id, "consultation_id" => nil,
                                                                     "user_id" => pharmacist.id)
      expect(events("supply_enrollment.opened").count).to eq(0)
    end
  end

  describe "GET /pharmacy/supply_enrollments?patient_id=" do
    let(:strip) { supply_item!(group: "glucose_strip") }
    let(:quotas) do
      [ { "rule_id" => nil, "group" => "glucose_strip", "quantity" => 100, "period_days" => 30 },
        { "rule_id" => nil, "group" => "lancet", "quantity" => 50, "period_days" => 30 } ]
    end
    let!(:enrollment) { supply_enrollment!(patient: patient, program: "diabetes", quotas: quotas, preferred_unit: unit) }

    def withdraw!(quantity, at:)
      lot = supply_lot!(farmacia, item: strip, quantity: "500")
      dispensation = Dispensation.create!(stock_location: farmacia, patient_id: patient.id, supply_enrollment: enrollment, dispensed_by_user: pharmacist,
                                          dispensed_by_role: "pharmacist", dispensed_at: at)
      line = DispensationItem.create!(dispensation: dispensation, supply_catalog_item_id: strip.id, supply_group: "glucose_strip", stock_lot: lot,
                                      quantity: BigDecimal(quantity.to_s))
      Pharmacy::Ledger.record!(location: farmacia, lot: lot, kind: "dispensing", quantity: BigDecimal(quantity.to_s), by: pharmacist, document: line, at: at)
    end

    it "traz o saldo do ciclo e `expired`; grava trilha; sem CID, perfil nem laudo; encerrada fica fora" do
      withdraw!(60, at: now - 3.days)
      inactive = supply_enrollment!(patient: patient, program: "ostomy", quotas: [ { "rule_id" => nil, "group" => "ostomy_bag", "quantity" => 60, "period_days" => 30 } ],
                                    status: "inactive", valid_until: today - 1, activated_at: now - 200.days)
      closed = supply_enrollment!(patient: patient, program: "ostomy", quotas: [])
      closed.update!(status: "closed", version: 2)
      start = today - 3

      sign_in_as(assistant)
      get "/pharmacy/supply_enrollments?patient_id=#{patient.id}"
      expect(response).to have_http_status(:ok)
      expect(json_body).to eq(
        "items" => [
          { "id" => enrollment.id, "program" => "diabetes", "status" => "active", "valid_until" => enrollment.valid_until.iso8601, "expired" => false,
            "preferred_unit" => { "id" => unit.id, "name" => unit.name }, "last_withdrawal_at" => nil,
            "quotas" => [ { "group" => "glucose_strip", "quantity" => 100, "period_days" => 30, "available" => 40,
                            "period_start" => start.iso8601, "period_end" => (start + 29).iso8601 },
                          { "group" => "lancet", "quantity" => 50, "period_days" => 30, "available" => 50, "period_start" => nil, "period_end" => nil } ],
            "devices" => [] },
          { "id" => inactive.id, "program" => "ostomy", "status" => "inactive", "valid_until" => (today - 1).iso8601, "expired" => true,
            "preferred_unit" => nil, "last_withdrawal_at" => nil,
            "quotas" => [ { "group" => "ostomy_bag", "quantity" => 60, "period_days" => 30, "available" => 60, "period_start" => nil, "period_end" => nil } ],
            "devices" => [] }
        ],
        "next_before" => nil
      )
      expect(response.body).not_to include("E11", "cid10", "profile", "external_report", "nph")
      expect(events("clinical_record.viewed").sole.payload).to include("patient_id" => patient.id, "user_id" => assistant.id, "access" => "pharmacy")
    end

    it "paciente sem inscrição → lista vazia, sem trilha; paciente inexistente → 422 `patient_id`" do
      other = pharmacy_consultation!.patient
      sign_in_as(pharmacist)
      get "/pharmacy/supply_enrollments?patient_id=#{other.id}"
      expect([ response.status, json_body ]).to eq([ 200, { "items" => [], "next_before" => nil } ])
      expect(events("clinical_record.viewed").count).to eq(0)
      get "/pharmacy/supply_enrollments?patient_id=#{SecureRandom.uuid}"
      expect([ response.status, json_body["path"] ]).to eq([ 422, "patient_id" ])
    end

    it "GET com `cpf=` na query → 422; quem não dispensa → 403; sem `supply_programs` → 403" do
      sign_in_as(pharmacist)
      get "/pharmacy/supply_enrollments?patient_id=#{patient.id}&cpf=12345678909"
      expect([ response.status, json_body["error"], json_body["path"] ]).to eq([ 422, "invalid_request", "cpf" ])
      expect(events("clinical_record.viewed").count).to eq(0)
      sign_in_as(pharmacy_staff!(central, "stock_keeper"))
      get "/pharmacy/supply_enrollments?patient_id=#{patient.id}"
      expect([ response.status, json_body ]).to eq([ 403, { "error" => "missing_role" } ])
      Platform::Features.set!(city: Current.city, key: SupplyPrograms::Gate::KEY, enabled: false, maintainer: ledi_maintainer!)
      CityCatalog.reset_cache!
      sign_in_as(pharmacist)
      get "/pharmacy/supply_enrollments?patient_id=#{patient.id}"
      expect([ response.status, json_body ]).to eq([ 403, { "error" => "feature_disabled", "feature" => "supply_programs" } ])
    end
  end
end
