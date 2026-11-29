require "rails_helper"

# Módulo 27 (D5; Q7, Q15; contrato §9): o painel do paciente na consulta lê as
# inscrições pela regra do prontuário (contexto ou abertura), com trilha. A
# lista não traz CID, perfil nem laudo; o detalhe traz. Sigilo: o CID e o
# perfil nunca vão para o log da requisição nem para o payload dos eventos.
RSpec.describe "Inscrições nos programas de insumos (prontuário)", type: :request do
  before do
    city = supplies_city!
    Platform::Features.set!(city: city, key: SupplyPrograms::Gate::KEY, enabled: true, maintainer: ledi_maintainer!)
    CityCatalog.reset_cache!
    ciap2_release!; cid10_release!; sigtap_release!
  end

  let(:unit) { create_unit }
  let(:doctor) { doctor!(unit) }
  let!(:draft) { started_consultation!(unit: unit, doctor: doctor, citizen: verified_citizen!(1)) }
  let(:patient) { draft.patient }
  let(:quotas) { [ { "rule_id" => nil, "group" => "lancet", "quantity" => 100, "period_days" => 30 } ] }
  let!(:enrollment) { supply_enrollment!(patient: patient, program: "diabetes", quotas: quotas, preferred_unit: unit) }

  def json_patch(path, params) = patch(path, params: params.to_json, headers: { "CONTENT_TYPE" => "application/json" })
  def viewed = DomainEvent.where(name: "clinical_record.viewed").order(:occurred_at)

  def summary
    { "id" => enrollment.id, "program" => "diabetes", "status" => "active", "valid_until" => enrollment.valid_until.iso8601,
      "preferred_unit" => { "id" => unit.id, "name" => unit.name }, "quotas" => quotas, "last_withdrawal_at" => nil, "version" => 1 }
  end

  it "o médico com acesso vê a lista sem `cid10` nem `profile` e grava trilha" do
    sign_in_as(doctor)
    get "/attendance/patients/#{patient.id}/supply_enrollments"
    expect(response).to have_http_status(:ok)
    expect(json_body).to eq("items" => [ summary ], "next_before" => nil)
    expect(viewed.sole.payload).to include("patient_id" => patient.id, "user_id" => doctor.id, "access" => "in_context")
  end

  it "o detalhe traz o CID (e o perfil, a origem e o laudo), com trilha" do
    sign_in_as(doctor)
    get "/attendance/supply_enrollments/#{enrollment.id}"
    expect(response).to have_http_status(:ok)
    expect(json_body).to eq(summary.merge("cid10" => "E11", "profile" => SuppliesHelpers::SUPPLY_PROFILES["diabetes"],
                                          "origin" => "import", "external_report" => nil))
    expect(viewed.sole.payload).to include("patient_id" => patient.id, "access" => "in_context")
    get "/attendance/supply_enrollments/#{SecureRandom.uuid}"
    expect([ response.status, json_body ]).to eq([ 404, { "error" => "not_found" } ])
    get "/attendance/patients/#{SecureRandom.uuid}/supply_enrollments"
    expect(response).to have_http_status(:not_found)
  end

  it "sem acesso ao prontuário → 403, sem trilha" do
    sign_in_as(doctor!(create_unit("UBS Sul")))
    get "/attendance/patients/#{patient.id}/supply_enrollments"
    expect([ response.status, json_body ]).to eq([ 403, { "error" => "out_of_context" } ])
    get "/attendance/supply_enrollments/#{enrollment.id}"
    expect([ response.status, json_body ]).to eq([ 403, { "error" => "out_of_context" } ])
    expect(viewed.count).to eq(0)
  end

  it "sem `supply_programs` → 403" do
    Platform::Features.set!(city: Current.city, key: SupplyPrograms::Gate::KEY, enabled: false, maintainer: ledi_maintainer!)
    CityCatalog.reset_cache!
    sign_in_as(doctor)
    get "/attendance/patients/#{patient.id}/supply_enrollments"
    expect([ response.status, json_body ]).to eq([ 403, { "error" => "feature_disabled", "feature" => "supply_programs" } ])
    get "/attendance/supply_enrollments/#{enrollment.id}"
    expect(response).to have_http_status(:forbidden)
  end

  # Q15 e sigilo: o PATCH devolve a cota calculada no topo do <consultation>;
  # finalizada, o campo some. Nem o CID nem o perfil no log ou nos eventos.
  it "PATCH com a cota à vista, finalização com os códigos novos; CID e perfil fora do log e dos eventos" do
    quota_rules!(program: "ostomy", rules: [ { group: "ostomy_bag", kind: "fixed", quantity: 60 } ])
    rule = SupplyQuotaRule.active.find_by!(program: "ostomy")
    line = { "action" => "open", "program" => "ostomy", "cid10" => "C61", "profile" => { "stoma_type" => "urostomy" },
             "valid_until" => (Time.zone.today >> 6).iso8601, "preferred_unit_id" => unit.id }
    renew = { "action" => "renew", "program" => "diabetes", "enrollment_id" => enrollment.id, "cid10" => "E119",
              "profile" => { "insulin_type" => "analog", "applications_per_day" => 3, "measurements_per_day" => 4 },
              "valid_until" => (Time.zone.today >> 12).iso8601, "preferred_unit_id" => unit.id }
    sign_in_as(doctor)
    log = capture_log do
      json_patch "/attendance/consultations/#{draft.id}", draft_body.merge("supply_programs" => [ line, renew ])
      expect(response).to have_http_status(:ok)
      expect(json_body["supply_programs"].first["quotas"])
        .to eq([ { "rule_id" => rule.id, "group" => "ostomy_bag", "quantity" => 60, "period_days" => 30 } ])
      get "/attendance/supply_enrollments/#{enrollment.id}"
      expect(json_body["cid10"]).to eq("E11")
      json_post "/attendance/consultations/#{draft.id}/finalize", outcome: { outcome: "discharged" }
      expect(response).to have_http_status(:ok)
      expect(json_body).not_to have_key("supply_programs")
    end
    expect(enrollment.reload).to have_attributes(cid10: "E119", version: 2, renewed_in_consultation_id: draft.id)
    expect(SupplyEnrollment.find_by!(program: "ostomy")).to have_attributes(cid10: "C61", status: "active", opened_in_consultation_id: draft.id)
    events = DomainEvent.where("name LIKE 'supply_enrollment.%'").order(:occurred_at)
    expect(events.map(&:name)).to match_array(%w[supply_enrollment.opened supply_enrollment.renewed])
    expect(events.map { |e| e.payload.keys.sort }.uniq).to eq([ %w[consultation_id supply_enrollment_id user_id] ])
    # O log capturou a requisição (o corpo filtrado e o SQL): a ausência abaixo vale.
    expect(log).to include("ConsultationsController#update", "supply_programs", "INSERT INTO \"supply_enrollments\"")
    payloads = DomainEvent.all.map { |e| e.payload.to_json }.join
    %w[E119 C61 urostomy analog].each do |secret|
      expect(log).not_to include(secret)
      expect(payloads).not_to include(secret)
    end
  end

  # Q22: com `supply_programs` desligado, o PATCH com `[]` limpa o bloco (200)
  # e a consulta finaliza; com uma linha, 403.
  it "desligado: PATCH com `[]` → 200 e o bloco limpo; com uma linha → 403; a consulta finaliza" do
    line = { "action" => "open", "program" => "ostomy", "cid10" => "N390", "profile" => { "stoma_type" => "colostomy" },
             "valid_until" => (Time.zone.today >> 6).iso8601, "preferred_unit_id" => unit.id }
    sign_in_as(doctor)
    json_patch "/attendance/consultations/#{draft.id}", draft_body.merge("supply_programs" => [ line ])
    expect(response).to have_http_status(:ok)
    Platform::Features.set!(city: City.find_by!(slug: TEST_CITY_A.slug), key: SupplyPrograms::Gate::KEY, enabled: false, maintainer: ledi_maintainer!)
    CityCatalog.reset_cache!
    json_post "/attendance/consultations/#{draft.id}/finalize", outcome: { outcome: "discharged" }
    expect([ response.status, json_body ]).to eq([ 403, { "error" => "feature_disabled", "feature" => "supply_programs" } ])
    json_patch "/attendance/consultations/#{draft.id}", "supply_programs" => [ line ]
    expect([ response.status, json_body ]).to eq([ 403, { "error" => "feature_disabled", "feature" => "supply_programs" } ])
    json_patch "/attendance/consultations/#{draft.id}", "supply_programs" => []
    expect(response).to have_http_status(:ok)
    expect(json_body["supply_programs"]).to eq([])
    json_post "/attendance/consultations/#{draft.id}/finalize", outcome: { outcome: "discharged" }
    expect(response).to have_http_status(:ok)
    expect(SupplyEnrollment.where(program: "ostomy")).to be_empty
  end

  it "códigos da consulta: `enrollment_exists` 409 e `enroller_not_allowed` 403 (A13)" do
    line = { "action" => "open", "program" => "diabetes", "cid10" => "E119", "valid_until" => (Time.zone.today >> 6).iso8601,
             "profile" => { "insulin_type" => "none", "applications_per_day" => 0, "measurements_per_day" => 2 }, "preferred_unit_id" => unit.id }
    sign_in_as(doctor)
    json_patch "/attendance/consultations/#{draft.id}", "supply_programs" => [ line ]
    expect([ response.status, json_body ]).to eq([ 409, { "error" => "enrollment_exists", "path" => "supply_programs[0].program" } ])

    nutritionist = doctor!(unit, cbo: "223710")
    nursing = started_consultation!(unit: unit, doctor: nutritionist, citizen: verified_citizen!(2))
    sign_in_as(nutritionist)
    json_patch "/attendance/consultations/#{nursing.id}", "supply_programs" => [ line ]
    expect([ response.status, json_body ]).to eq([ 403, { "error" => "enroller_not_allowed", "path" => "supply_programs" } ])
  end
end
