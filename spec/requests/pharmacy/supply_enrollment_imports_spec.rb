require "rails_helper"

# Módulo 27 insumos, Task 16 (D14; Q12; rulings A13 e A17): a importação dos
# pacientes atuais dos programas, REST na cidade. Só o municipal_admin, com o
# `supply_programs` utilizável; step-up no apply; `expected_version` no apply
# e no discard. A conferência roda em dry_run (o paciente só nasce no apply) e
# nenhuma resposta traz o arquivo, o CPF, o CNS nem o CID.
RSpec.describe "Farmácia — importação dos pacientes dos programas", type: :request do
  include ActiveSupport::Testing::TimeHelpers

  def now = Time.zone.local(2026, 11, 25, 10)
  around { |example| travel_to(now) { example.run } }

  let!(:city) do
    supplies_city!.tap do |found|
      Platform::Features.set!(city: found, key: SupplyPrograms::Gate::KEY, enabled: true, maintainer: ledi_maintainer!)
      CityCatalog.reset_cache!
    end
  end
  let(:today) { now.to_date }
  let!(:unit) { create_unit("UBS Importação", cnes: "2384299") }
  let(:admin) { pharmacy_admin! }
  let(:header_line) { SupplyEnrollmentImports::Reader::HEADER.join(";") }
  let!(:patient) { registry_patient!.tap { |found| found.update!(cns: valid_cns(961)) } }
  let!(:citizen) { verified_citizen!(62) }
  let(:csv) do
    [ header_line,
      [ "diabetes", patient.cpf, patient.cns, "E11.9", "nph", "2", "3", "", (today >> 6).iso8601, "2384299" ].join(";"),
      [ "estomia", citizen.cpf, "", "N185", "", "", "", "ileostomia", (today >> 3).iso8601, "2384299" ].join(";"),
      [ "diabetes", valid_cpf(9_961), "", "E11.9", "nph", "2", "3", "", (today >> 6).iso8601, "9999999" ].join(";") ]
      .join("\r\n") + "\r\n"
  end

  before do
    cid10_release!
    quota_rules!(program: "ostomy", rules: [ { group: "ostomy_bag", kind: "fixed", quantity: 60 } ])
  end

  def upload(bytes = csv) = json_post("/pharmacy/supply_enrollment_imports", file_base64: Base64.strict_encode64(bytes))
  def act(id, action, version) = json_post("/pharmacy/supply_enrollment_imports/#{id}/#{action}", expected_version: version)

  it "admin envia, confere e aplica com step-up" do
    stepped_up!(admin)

    expect { upload }.not_to change(Patient, :count)
    expect(response).to have_http_status(:created)
    body = json_body
    expect(body.except("id", "rows")).to eq(
      "status" => "validated", "version" => 2, "rows_total" => 3, "rows_valid" => 2, "created_at" => now.iso8601, "applied_at" => nil,
      "uploaded_by" => { "name" => "—" },
      "report" => { "rows_valid" => 2, "rows_applied" => 0, "rows_error" => 1, "errors_by_code" => { "person_not_found" => 1, "unit_unknown" => 1 } },
      "next_before" => nil
    )
    expect(body["rows"]).to eq([ { "line" => 2, "status" => "valid", "error_codes" => [] },
                                 { "line" => 3, "status" => "valid", "error_codes" => [] },
                                 { "line" => 4, "status" => "error", "error_codes" => %w[person_not_found unit_unknown] } ])
    expect(SupplyEnrollment.count).to eq(0)

    get "/pharmacy/supply_enrollment_imports/#{body['id']}"
    expect(response).to have_http_status(:ok)
    expect(json_body).to eq(body)

    expect { act(body["id"], "apply", 2) }.to change(Patient, :count).by(1)
    expect(response).to have_http_status(:ok)
    applied = json_body
    expect(applied).to include("status" => "applied", "version" => 3, "rows_valid" => 2, "applied_at" => now.iso8601)
    expect(applied["report"]).to include("rows_applied" => 2, "rows_valid" => 0, "rows_error" => 1)
    expect(applied["rows"].map { |row| row["status"] }).to eq(%w[applied applied error])
    created = Patient.find_by!(cpf: citizen.cpf)
    expect(SupplyEnrollment.order(:program).pluck(:program, :patient_id, :origin, :quotas))
      .to eq([ [ "diabetes", patient.id, "import", [] ],
               [ "ostomy", created.id, "import", [ { "rule_id" => SupplyQuotaRule.active.sole.id, "group" => "ostomy_bag", "quantity" => 60,
                                                     "period_days" => 30 } ] ] ])
    expect(SupplyEnrollmentImportRow.where(status: "applied").pluck(:supply_enrollment_id)).to match_array(SupplyEnrollment.pluck(:id))
  end

  it "apply sem step-up → 401 mfa_required, nada gravado" do
    sign_in_as(step_up_enrolled!(admin))
    upload
    act(json_body["id"], "apply", 2)
    expect([ response.status, json_body ]).to eq([ 401, { "error" => "mfa_required" } ])
    expect([ SupplyEnrollment.count, SupplyEnrollmentImport.sole.status ]).to eq([ 0, "validated" ])
  end

  it "farmacêutico → 403 missing_role; supply_programs desligado → 403 feature_disabled com a chave" do
    sign_in_as(pharmacy_staff!(unit_location!(unit), "pharmacist"))
    upload
    expect([ response.status, json_body ]).to eq([ 403, { "error" => "missing_role" } ])
    get "/pharmacy/supply_enrollment_imports/template.csv"
    expect(response).to have_http_status(:forbidden)

    Platform::Features.set!(city: city, key: SupplyPrograms::Gate::KEY, enabled: false, maintainer: ledi_maintainer!)
    CityCatalog.reset_cache!
    sign_in_as(admin)
    upload
    expect([ response.status, json_body ]).to eq([ 403, { "error" => "feature_disabled", "feature" => "supply_programs" } ])
    expect(SupplyEnrollmentImport.count).to eq(0)
  end

  it "template.csv é o cabeçalho exato" do
    sign_in_as(admin)
    get "/pharmacy/supply_enrollment_imports/template.csv"
    expect(response).to have_http_status(:ok)
    expect(response.media_type).to eq("text/csv")
    expect(response.body).to eq("programa;cpf;cns;cid10;tipo_insulina;aplicacoes_dia;medicoes_dia;tipo_estoma;validade;cnes_unidade\r\n")
  end

  # Q30: sem trilha `person_viewed!` porque o relatório nunca mostra dado do
  # paciente achado no banco: a linha só tem o número, a situação e os códigos.
  it "o relatório não traz campo nem dado do paciente; nenhuma trilha nominal" do
    stepped_up!(admin)
    upload
    id = json_body["id"]
    bodies = [ json_body ]
    get "/pharmacy/supply_enrollment_imports/#{id}"
    bodies << json_body
    act(id, "apply", 2)
    bodies << json_body
    bodies.each do |body|
      expect(body.keys).to match_array(%w[id status version rows_total rows_valid created_at applied_at uploaded_by report rows next_before])
      expect(body["rows"].map(&:keys).uniq).to eq([ %w[line status error_codes] ])
      text = body.to_json
      expect(text).not_to include("patient", "full_name", "display_name", "enrollment_id")
      expect(text).not_to include(*SupplyEnrollment.pluck(:id))
      [ patient, Patient.find_by!(cpf: citizen.cpf) ].each { |found| expect(text).not_to include(found.id, found.full_name) }
    end
    expect(DomainEvent.where(name: "clinical_record.viewed")).to be_empty
  end

  it "o relatório não traz CPF, CNS nem CID (nem o arquivo)" do
    stepped_up!(admin)
    encoded = Base64.strict_encode64(csv)
    json_post "/pharmacy/supply_enrollment_imports", file_base64: encoded
    created = response.body
    id = json_body["id"]
    get "/pharmacy/supply_enrollment_imports/#{id}"
    shown = response.body
    act(id, "apply", 2)
    [ created, shown, response.body ].each do |text|
      expect(text).not_to include(patient.cpf, patient.cns, citizen.cpf, valid_cpf(9_961), "E11", "N185", "ileostomia", "ileostomy", "nph")
      expect(text).not_to include(encoded, header_line, "file_data", "file_sha256")
    end
  end

  it "latin-1, base64 inválido → 422 invalid_file; acima de 2 MB → 413 file_too_large (como no saldo inicial); nada gravado" do
    sign_in_as(admin)
    upload(File.binread(Rails.root.join("spec/fixtures/supply_enrollment_imports/latin1.csv")))
    expect([ response.status, json_body ]).to eq([ 422, { "error" => "invalid_file", "path" => "file_base64" } ])
    json_post "/pharmacy/supply_enrollment_imports", file_base64: "não é base64"
    expect([ response.status, json_body ]).to eq([ 422, { "error" => "invalid_file", "path" => "file_base64",
                                                         "problems" => [ { "path" => "file_base64", "error" => "invalid_file" } ] } ])
    upload("#{header_line}\n".ljust(SupplyEnrollmentImports::Reader::MAX_BYTES + 1, "x"))
    expect([ response.status, json_body ]).to eq([ 413, { "error" => "file_too_large", "path" => "file_base64" } ])
    upload("#{header_line}\n".ljust(3 * 1024 * 1024, "x"))
    expect([ response.status, json_body ]).to eq([ 413, { "error" => "file_too_large", "path" => "file_base64" } ])
    line = [ "diabetes", patient.cpf, "", "E11.9", "nph", "2", "3", "", (today >> 6).iso8601, "2384299" ].join(";")
    upload("#{header_line}\n" + ("#{line}\n" * (SupplyEnrollmentImports::Reader::MAX_ROWS + 1)))
    expect([ response.status, json_body ]).to eq([ 413, { "error" => "file_too_large", "path" => "file_base64" } ])
    expect(SupplyEnrollmentImport.count).to eq(0)
  end

  it "versão velha → 409 supply_enrollment_import_changed (apply e discard); sem versão → 422; discard apaga o arquivo" do
    stepped_up!(admin)
    upload
    id = json_body["id"]
    act(id, "apply", 1)
    expect([ response.status, json_body ]).to eq([ 409, { "error" => "supply_enrollment_import_changed" } ])
    act(id, "discard", 1)
    expect([ response.status, json_body ]).to eq([ 409, { "error" => "supply_enrollment_import_changed" } ])
    json_post "/pharmacy/supply_enrollment_imports/#{id}/discard", {}
    expect([ response.status, json_body ]).to eq([ 422, { "error" => "expected_version_required", "path" => "expected_version" } ])

    act(id, "discard", 2)
    expect(response).to have_http_status(:ok)
    expect(json_body).to include("status" => "discarded", "version" => 3)
    expect(SupplyEnrollmentImport.find(id).file_data).to be_nil
    act(id, "apply", 3)
    expect([ response.status, json_body["error"] ]).to eq([ 409, "supply_enrollment_import_changed" ])
    expect(SupplyEnrollment.count).to eq(0)
  end

  # Q31 (I4, opção b): depois da aplicação interrompida (linha `applied`), o
  # descarte é aceito: discarded, version + 1, sem o arquivo; a inscrição e a
  # linha aplicadas ficam; a pendente não entra mais. A versão velha segue 409.
  it "descarte depois da aplicação interrompida → 200 discarded; a aplicada e a inscrição ficam; o apply depois → 409" do
    stepped_up!(admin)
    upload
    id = json_body["id"]
    enrollment = supply_enrollment!(patient: patient, program: "diabetes", quotas: [])
    SupplyEnrollmentImportRow.where(supply_enrollment_import_id: id, line: 2).update_all(status: "applied", supply_enrollment_id: enrollment.id)

    act(id, "discard", 1)
    expect([ response.status, json_body ]).to eq([ 409, { "error" => "supply_enrollment_import_changed" } ])
    act(id, "discard", 2)
    expect(response).to have_http_status(:ok)
    body = json_body
    expect(body.except("id", "created_at")).to eq(
      "status" => "discarded", "version" => 3, "rows_total" => 3, "rows_valid" => 2, "applied_at" => nil, "uploaded_by" => { "name" => "—" },
      # Q32: rows_applied vem das linhas `applied` (o resto do relatório é o retrato da conferência).
      "report" => { "rows_valid" => 2, "rows_applied" => 1, "rows_error" => 1, "errors_by_code" => { "person_not_found" => 1, "unit_unknown" => 1 } },
      "rows" => [ { "line" => 2, "status" => "applied", "error_codes" => [] },
                  { "line" => 3, "status" => "valid", "error_codes" => [] },
                  { "line" => 4, "status" => "error", "error_codes" => %w[person_not_found unit_unknown] } ],
      "next_before" => nil
    )
    expect(response.body).not_to include(patient.cpf, patient.cns, citizen.cpf, "E11.9", "N185")
    expect(SupplyEnrollmentImport.find(id).file_data).to be_nil
    expect(enrollment.reload.status).to eq("active")

    act(id, "apply", 3)
    expect([ response.status, json_body ]).to eq([ 409, { "error" => "supply_enrollment_import_changed" } ])
    expect(SupplyEnrollment.sole).to eq(enrollment)
    expect(SupplyEnrollmentImportRow.where(supply_enrollment_import_id: id).order(:line).pluck(:status)).to eq(%w[applied valid error])
  end

  it "linha com CID-10 inválido grava invalid_cid10 e entra no relatório (sem 500)" do
    stepped_up!(admin)
    bad = [ header_line, [ "diabetes", patient.cpf, "", "Q999", "nph", "2", "3", "", (today >> 6).iso8601, "2384299" ].join(";") ].join("\r\n") + "\r\n"

    upload(bad)

    expect(response).to have_http_status(:created)
    expect(json_body["rows"]).to eq([ { "line" => 2, "status" => "error", "error_codes" => [ "invalid_cid10" ] } ])
    expect(json_body["report"]["errors_by_code"]).to eq("invalid_cid10" => 1)
  end

  it "as linhas paginam por before/limit e filtram por status; id desconhecido → 404" do
    sign_in_as(admin)
    upload
    id = json_body["id"]
    get "/pharmacy/supply_enrollment_imports/#{id}", params: { limit: 2 }
    expect(json_body["rows"].map { |row| row["line"] }).to eq([ 2, 3 ])
    get "/pharmacy/supply_enrollment_imports/#{id}", params: { limit: 2, before: json_body["next_before"] }
    expect([ json_body["rows"].map { |row| row["line"] }, json_body["next_before"] ]).to eq([ [ 4 ], nil ])
    get "/pharmacy/supply_enrollment_imports/#{id}", params: { status: "error" }
    expect(json_body["rows"].map { |row| row["line"] }).to eq([ 4 ])
    get "/pharmacy/supply_enrollment_imports/#{id}", params: { status: "x" }
    expect([ response.status, json_body["path"] ]).to eq([ 422, "status" ])
    get "/pharmacy/supply_enrollment_imports/#{SecureRandom.uuid}"
    expect(response).to have_http_status(:not_found)
  end
end
