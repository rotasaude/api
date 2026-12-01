require "rails_helper"

# Módulo 26b, Task 7 (contrato §4; Q2, Q9, Q10, Q13; Valor 11): o espelho da FPO.
#   GET|POST /regulation/admin/fpo_lines, PATCH …/:id (`expected_version`);
#   GET /regulation/admin/fpo_imports/template.csv, POST /regulation/admin/fpo_imports
#   (`{ file_base64 }`, até 5 MB), GET …/:id, POST …/:id/apply (step-up) e …/:id/discard.
# Escrita só do municipal_admin (linhas com step-up); a lista das linhas também ao
# care_regulator. Rotas só do laudo: interruptor care_regulation_apac desligado →
# 403 feature_disabled.
RSpec.describe "Regulação — espelho da FPO", type: :request do
  let!(:city) { apac_city! }
  let(:admin) { regulation_admin! }
  let(:regulator) { care_regulator! }
  let!(:contracted) { external_provider!(cnes: "2384299", name: "Hospital Contratado") }
  let!(:own) { own_provider!(create_unit("Hospital Municipal FPO", cnes: "0765432")) }
  let(:lines_path) { "/regulation/admin/fpo_lines" }
  let(:imports_path) { "/regulation/admin/fpo_imports" }
  let(:header) { "competencia;cnes;nivel;codigo;financiamento;programa_faec;quantidade;valor;complemento_unitario" }
  let(:body) do
    { competence: "202612", care_provider_id: contracted.id, level: "procedure", code: "0407030026", financing: "mac",
      quantity: 10, amount_cents: 1_000_000, complement_cents_per_unit: 500 }
  end

  def fixture(name) = File.binread(Rails.root.join("spec/fixtures/regulation", name))
  def upload(bytes) = json_post(imports_path, { file_base64: Base64.strict_encode64(bytes) })

  def line!(**over)
    FpoLine.create!({ competence: "202612", care_provider: contracted, level: "procedure", code: "0407030026", financing: "mac",
                      quantity: 1, amount_cents: 100, created_by_user: admin, updated_by_user: admin }.merge(over))
  end

  describe "linhas" do
    it "admin cria linha (201, com o nome SIGTAP, reservado 0 e saldo); duplicada → 409 `duplicate_fpo_line`" do
      stepped_up!(admin)
      json_post lines_path, body
      expect(response).to have_http_status(:created)
      expect(json_body).to eq(
        "id" => json_body["id"], "competence" => "202612",
        "care_provider" => { "id" => contracted.id, "name" => "Hospital Contratado", "kind" => "contracted" },
        "level" => "procedure", "code" => "0407030026", "name" => "COLECISTECTOMIA", "financing" => "mac", "faec_program" => nil,
        "quantity" => 10, "amount_cents" => 1_000_000, "complement_cents_per_unit" => 500, "reserved_cents" => 0,
        "balance_cents" => 1_000_000, "version" => 1
      )
      line = FpoLine.find(json_body["id"])
      expect([ line.created_by_user_id, line.updated_by_user_id ]).to eq([ admin.id, admin.id ])
      json_post lines_path, body.merge(quantity: 3)
      expect([ response.status, json_body ]).to eq([ 409, { "error" => "duplicate_fpo_line" } ])
      json_post lines_path, body.merge(financing: "credits")
      expect(response).to have_http_status(:created)
      expect(FpoLine.count).to eq(2)
    end

    it "linha FAEC só por procedimento e com programa da lista; complemento ausente = 0" do
      stepped_up!(admin)
      json_post lines_path, body.merge(code: "0305010107", financing: "faec", faec_program: "040017").except(:complement_cents_per_unit)
      expect(response).to have_http_status(:created)
      expect(json_body).to include("financing" => "faec", "faec_program" => "040017", "complement_cents_per_unit" => 0)
    end

    it "campo inválido → 422 invalid_request com o path (prestador `ppi` → path `care_provider_id`)" do
      ppi = external_provider!(kind: "ppi")
      stepped_up!(admin)
      [
        [ body.merge(care_provider_id: ppi.id), "care_provider_id" ],
        [ body.merge(care_provider_id: SecureRandom.uuid), "care_provider_id" ],
        [ body.merge(care_provider_id: "nao-e-uuid"), "care_provider_id" ],
        [ body.except(:care_provider_id), "care_provider_id" ],
        [ body.merge(competence: "202613"), "competence" ], [ body.merge(competence: 202_612), "competence" ],
        [ body.merge(level: "rubric"), "level" ],
        [ body.merge(code: "0399999999"), "code" ], [ body.merge(code: 407_030_026), "code" ],
        [ body.merge(level: "subgroup"), "code" ],
        [ body.merge(financing: "other"), "financing" ],
        [ body.merge(code: "0305010107", financing: "faec"), "faec_program" ],
        [ body.merge(code: "0305010107", financing: "faec", faec_program: "999999"), "faec_program" ],
        [ body.merge(faec_program: "040017"), "faec_program" ],
        [ body.merge(quantity: -1), "quantity" ], [ body.merge(quantity: "10"), "quantity" ], [ body.except(:quantity), "quantity" ],
        [ body.merge(amount_cents: 1.5), "amount_cents" ], [ body.merge(amount_cents: -1), "amount_cents" ],
        [ body.merge(complement_cents_per_unit: -1), "complement_cents_per_unit" ],
        [ body.merge(version: 1), "version" ]
      ].each do |payload, field|
        json_post lines_path, payload
        expect([ payload, response.status, json_body ]).to eq([ payload, 422, { "error" => "invalid_request", "path" => field } ])
      end
      expect(FpoLine.count).to eq(0)
    end

    # Onda final (1): FAEC fora do nível de procedimento tem código próprio.
    it "FAEC por subgrupo → 422 faec_not_procedure com path level (não invalid_request); nada gravado" do
      stepped_up!(admin)
      json_post lines_path, body.merge(level: "subgroup", code: "0305", financing: "faec", faec_program: "040017")
      expect([ response.status, json_body ]).to eq([ 422, { "error" => "faec_not_procedure", "path" => "level" } ])
      json_post lines_path, body.merge(competence: "202613", level: "subgroup", code: "0305", financing: "faec", faec_program: "040017")
      expect([ response.status, json_body ]).to eq([ 422, { "error" => "invalid_request", "path" => "competence" } ])
      expect(FpoLine.count).to eq(0)
    end

    it "PATCH sem `expected_version` → 422; velha → 409 `fpo_line_changed`; só quantidade, valor e complemento" do
      line = line!
      stepped_up!(admin)
      json_patch "#{lines_path}/#{line.id}", { quantity: 20 }
      expect([ response.status, json_body ]).to eq([ 422, { "error" => "expected_version_required" } ])
      json_patch "#{lines_path}/#{line.id}", { quantity: 20, amount_cents: 5_000, complement_cents_per_unit: 7, expected_version: 1 }
      expect(response).to have_http_status(:ok)
      expect(json_body).to include("quantity" => 20, "amount_cents" => 5_000, "complement_cents_per_unit" => 7, "version" => 2)
      json_patch "#{lines_path}/#{line.id}", { quantity: 30, expected_version: 1 }
      expect([ response.status, json_body ]).to eq([ 409, { "error" => "fpo_line_changed" } ])
      json_patch "#{lines_path}/#{line.id}", { amount_cents: 6_000, expected_version: 2 }
      expect(json_body).to include("quantity" => 20, "amount_cents" => 6_000, "version" => 3)
      [ [ { level: "group", expected_version: 3 }, "level" ], [ { code: "04", expected_version: 3 }, "code" ],
        [ { quantity: -2, expected_version: 3 }, "quantity" ], [ { amount_cents: "1", expected_version: 3 }, "amount_cents" ] ].each do |payload, field|
        json_patch "#{lines_path}/#{line.id}", payload
        expect([ response.status, json_body ]).to eq([ 422, { "error" => "invalid_request", "path" => field } ])
      end
      expect(line.reload.attributes.slice("quantity", "amount_cents", "version", "level")).to eq(
        "quantity" => 20, "amount_cents" => 6_000, "version" => 3, "level" => "procedure"
      )
      json_patch "#{lines_path}/#{SecureRandom.uuid}", { quantity: 1, expected_version: 1 }
      expect(response).to have_http_status(:not_found)
    end

    it "POST e PATCH sem step-up → 401 mfa_required" do
      line = line!
      sign_in_as(admin)
      json_post lines_path, body.merge(code: "0409050083")
      expect([ response.status, json_body ]).to eq([ 401, { "error" => "mfa_required" } ])
      json_patch "#{lines_path}/#{line.id}", { quantity: 5, expected_version: 1 }
      expect([ response.status, json_body ]).to eq([ 401, { "error" => "mfa_required" } ])
      expect([ FpoLine.count, line.reload.quantity ]).to eq([ 1, 1 ])
    end

    # Ordem: competência, código (o grupo `04` antes dos procedimentos `04…`) e id.
    it "GET no envelope { items, next_before }, com competence, care_provider_id, before e limit; o regulador lê" do
      a = line!(code: "0409050083")
      b = line!(code: "0407030026")
      c = line!(level: "group", code: "04")
      other = line!(care_provider: own, code: "0305010107", financing: "faec", faec_program: "040017")
      line!(competence: "202701")
      sign_in_as(regulator)
      get lines_path, params: { competence: "202612", limit: 2 }
      expect(response).to have_http_status(:ok)
      first = json_body
      expect(first["items"].map { |i| i["id"] }).to eq([ other.id, c.id ])
      expect(first["next_before"]).to be_a(String)
      get lines_path, params: { competence: "202612", limit: 2, before: first["next_before"] }
      expect(json_body["items"].map { |i| i["id"] }).to eq([ b.id, a.id ])
      expect(json_body["next_before"]).to be_nil
      get lines_path, params: { competence: "202612", care_provider_id: own.id }
      expect(json_body).to eq("items" => [ json_body["items"].first ], "next_before" => nil)
      expect(json_body["items"].first).to include("id" => other.id, "name" => "HEMODIALISE (MAXIMO 3 SESSOES POR SEMANA)")
      get lines_path
      expect(json_body["items"].size).to eq(5)
      [ [ { competence: "2026-12" }, "competence" ], [ { care_provider_id: "x" }, "care_provider_id" ], [ { cpf: "1" }, "cpf" ] ].each do |query, field|
        get lines_path, params: query
        expect([ response.status, json_body ]).to eq([ 422, { "error" => "invalid_request", "path" => field } ])
      end
      get lines_path, params: { before: "lixo" }
      expect([ response.status, json_body ]).to eq([ 422, { "error" => "invalid_cursor" } ])
    end

    it "regulador não escreve (403 missing_role); sem sessão → 401" do
      get lines_path
      expect(response).to have_http_status(:unauthorized)
      stepped_up!(regulator)
      json_post lines_path, body
      expect([ response.status, json_body ]).to eq([ 403, { "error" => "missing_role" } ])
      json_patch "#{lines_path}/#{SecureRandom.uuid}", { quantity: 1, expected_version: 1 }
      expect([ response.status, json_body ]).to eq([ 403, { "error" => "missing_role" } ])
    end
  end

  describe "importação" do
    it "`template.csv` é o cabeçalho exato" do
      stepped_up!(admin)
      get "#{imports_path}/template.csv"
      expect(response).to have_http_status(:ok)
      expect(response.media_type).to eq("text/csv")
      expect(response.body).to eq("#{header}\r\n")
    end

    it "upload → relatório sem conteúdo do arquivo; apply com step-up cria e atualiza; apply sem step-up → 401" do
      existing = line!(code: "0305010107", financing: "faec", faec_program: "040017", quantity: 1, amount_cents: 100,
                       complement_cents_per_unit: 9)
      raw = fixture("fpo_excel.csv")
      sign_in_as(admin)
      upload(raw)
      expect(response).to have_http_status(:created)
      expect(response.body).not_to include(Base64.strict_encode64(raw))
      # Onda final (3): o relatório resumido, sem as linhas (elas vêm de GET .../rows, paginado).
      expect(json_body.keys).to match_array(%w[id status version created_at applied_at report])
      expect(json_body).to include("status" => "validated", "version" => 1, "applied_at" => nil)
      expect(json_body["report"]).to eq(
        "rows_valid" => 4, "rows_error" => 0, "errors_by_code" => {},
        "totals_by_provider" => [ { "care_provider_id" => contracted.id, "lines" => 2, "amount_cents" => 601_570 },
                                  { "care_provider_id" => own.id, "lines" => 2, "amount_cents" => 123_506 } ].sort_by { |t| t["care_provider_id"] }
      )
      import = FpoImport.find(json_body["id"])
      get "#{imports_path}/#{import.id}/rows"
      expect(json_body["rows"].first).to include("line" => 2, "status" => "valid", "code" => "0305010107", "amount_cents" => 251_570)
      get "#{imports_path}/#{import.id}"
      expect(json_body.keys).to match_array(%w[id status version created_at applied_at report])
      expect([ import.uploaded_by_user_id, import.file_sha256 ]).to eq([ admin.id, Digest::SHA256.hexdigest(raw) ])
      expect(FpoLine.count).to eq(1)

      post "#{imports_path}/#{import.id}/apply", params: { expected_version: 1 }.to_json, headers: { "CONTENT_TYPE" => "application/json" }
      expect([ response.status, json_body ]).to eq([ 401, { "error" => "mfa_required" } ])
      expect([ import.reload.status, FpoLine.count ]).to eq([ "validated", 1 ])

      stepped_up!(admin)
      json_post "#{imports_path}/#{import.id}/apply", { expected_version: 1 }
      expect(response).to have_http_status(:ok)
      expect(json_body).to include("status" => "applied", "version" => 2)
      expect(json_body.keys).to match_array(%w[id status version created_at applied_at report])
      expect(json_body["report"]).to include("rows_valid" => 4, "lines_created" => 3, "lines_updated" => 1, "lines_unchanged" => 0,
                                             "lines_refused" => 0, "refused_lines" => [])
      expect(import.reload.attributes.slice("status", "version", "applied_by_user_id")).to eq(
        "status" => "applied", "version" => 2, "applied_by_user_id" => admin.id
      )
      expect(existing.reload.attributes.slice("quantity", "amount_cents", "complement_cents_per_unit", "version", "updated_by_user_id"))
        .to eq("quantity" => 10, "amount_cents" => 251_570, "complement_cents_per_unit" => 0, "version" => 2, "updated_by_user_id" => admin.id)
      expect(FpoLine.order(:code).pluck(:care_provider_id, :level, :code, :financing, :quantity, :amount_cents, :complement_cents_per_unit)).to eq([
        [ contracted.id, "procedure", "0305010107", "faec", 10, 251_570, 0 ],
        [ own.id, "group", "04", "credits", 0, 123_456, 0 ],
        [ contracted.id, "subgroup", "0407", "mac", 5, 350_000, 15_025 ],
        [ own.id, "organization_form", "040703", "mac", 3, 50, 0 ]
      ])

      json_post "#{imports_path}/#{import.id}/apply", { expected_version: 2 }
      expect([ response.status, json_body ]).to eq([ 409, { "error" => "fpo_import_changed" } ])
      json_post "#{imports_path}/#{import.id}/discard", { expected_version: 2 }
      expect([ response.status, json_body ]).to eq([ 409, { "error" => "fpo_import_changed" } ])
    end

    it "linhas com erro: o relatório conta por código e o apply só leva as válidas" do
      stepped_up!(admin)
      upload("#{header}\n202612;2384299;procedure;0407030026;mac;;10;1000,00;\n202612;9999999;group;04;mac;;1;1,00;\n" \
             "202612;2384299;subgroup;0305;faec;040017;1;1,00;\n")
      expect(json_body["report"]).to include("rows_valid" => 1, "rows_error" => 2,
                                             "errors_by_code" => { "provider_not_found" => 1, "faec_not_procedure" => 1 })
      id = json_body["id"]
      get "#{imports_path}/#{id}/rows"
      expect(json_body["rows"].map { |r| [ r["line"], r["status"], r["error_codes"] ] }).to eq(
        [ [ 2, "valid", [] ], [ 3, "error", %w[provider_not_found] ], [ 4, "error", %w[faec_not_procedure] ] ]
      )
      json_post "#{imports_path}/#{id}/apply", { expected_version: 1 }
      expect(response).to have_http_status(:ok)
      expect(FpoLine.pluck(:code)).to eq(%w[0407030026])
    end

    it "apply ou discard sem `expected_version` → 422; versão velha → 409; discard descarta sem criar linha" do
      stepped_up!(admin)
      upload(fixture("fpo_ok.csv"))
      id = json_body["id"]
      json_post "#{imports_path}/#{id}/apply", {}
      expect([ response.status, json_body ]).to eq([ 422, { "error" => "expected_version_required" } ])
      json_post "#{imports_path}/#{id}/discard", { expected_version: "1" }
      expect([ response.status, json_body ]).to eq([ 422, { "error" => "expected_version_required" } ])
      json_post "#{imports_path}/#{id}/discard", { expected_version: 2 }
      expect([ response.status, json_body ]).to eq([ 409, { "error" => "fpo_import_changed" } ])
      json_post "#{imports_path}/#{id}/discard", { expected_version: 1 }
      expect(response).to have_http_status(:ok)
      expect(json_body).to include("status" => "discarded", "version" => 2, "applied_at" => nil)
      expect(json_body).not_to have_key("rows")
      get "#{imports_path}/#{id}"
      expect(json_body).to include("id" => id, "status" => "discarded")
      json_post "#{imports_path}/#{id}/apply", { expected_version: 2 }
      expect([ response.status, json_body ]).to eq([ 409, { "error" => "fpo_import_changed" } ])
      expect(FpoLine.count).to eq(0)
      get "#{imports_path}/#{SecureRandom.uuid}"
      expect(response).to have_http_status(:not_found)
    end

    # Onda final (2): o apply reconfere o prestador de cada linha; o que
    # deixou de estar ativo (ou de ser de teto) desde a conferência fica fora,
    # com o código da linha `provider_not_found`, no relatório e na listagem.
    it "apply: prestador inativado depois da conferência → a linha fica fora com provider_not_found; as outras entram" do
      stepped_up!(admin)
      upload("#{header}\n202612;2384299;procedure;0407030026;mac;;10;1000,00;\n202612;0765432;group;04;credits;;1;1,00;\n")
      id = json_body["id"]
      expect(json_body["report"]).to include("rows_valid" => 2, "rows_error" => 0)
      contracted.update_columns(active: false)
      json_post "#{imports_path}/#{id}/apply", { expected_version: 1 }
      expect(response).to have_http_status(:ok)
      expect(json_body["report"]).to include("lines_created" => 1, "lines_updated" => 0, "lines_unchanged" => 0, "lines_refused" => 1,
                                             "refused_lines" => [ 2 ])
      expect(FpoLine.pluck(:care_provider_id, :code)).to eq([ [ own.id, "04" ] ])
      get "#{imports_path}/#{id}/rows"
      expect(json_body["rows"].map { |r| [ r["line"], r["status"], r["error_codes"] ] }).to eq(
        [ [ 2, "error", %w[provider_not_found] ], [ 3, "valid", [] ] ]
      )
    end

    # Onda final (3): GET /regulation/admin/fpo_imports/:id/rows?before=&limit=
    # — as linhas conferidas pela ordem da planilha, por cursor opaco (limit
    # 1..100, padrão 50; invalid_limit, invalid_cursor), com next_before.
    it "rows: páginas pela ordem da linha, next_before nulo no fim; limit e cursor inválidos → 422; desconhecida → 404" do
      stepped_up!(admin)
      upload(fixture("fpo_excel.csv"))
      id = json_body["id"]
      get "#{imports_path}/#{id}/rows", params: { limit: 3 }
      expect(response).to have_http_status(:ok)
      expect(json_body["rows"].map { |r| r["line"] }).to eq([ 2, 3, 4 ])
      expect(json_body["next_before"]).to be_a(String)
      get "#{imports_path}/#{id}/rows", params: { limit: 3, before: json_body["next_before"] }
      expect(json_body["rows"].map { |r| r["line"] }).to eq([ 5 ])
      expect(json_body["next_before"]).to be_nil
      get "#{imports_path}/#{id}/rows", params: { limit: 4 }
      expect(json_body["next_before"]).to be_nil
      get "#{imports_path}/#{id}/rows", params: { limit: 0 }
      expect([ response.status, json_body ]).to eq([ 422, { "error" => "invalid_limit" } ])
      get "#{imports_path}/#{id}/rows", params: { before: "lixo" }
      expect([ response.status, json_body ]).to eq([ 422, { "error" => "invalid_cursor" } ])
      get "#{imports_path}/#{id}/rows", params: { line: 2 }
      expect([ response.status, json_body ]).to eq([ 422, { "error" => "invalid_request", "path" => "line" } ])
      get "#{imports_path}/#{SecureRandom.uuid}/rows"
      expect(response).to have_http_status(:not_found)
      stepped_up!(regulator)
      get "#{imports_path}/#{id}/rows"
      expect([ response.status, json_body ]).to eq([ 403, { "error" => "missing_role" } ])
    end

    it "6 MB → 413 `file_too_large`; base64 inválido, vazio ou cabeçalho errado → 422 `invalid_file`" do
      stepped_up!(admin)
      upload("#{header}\n" + ("1" * (6 * 1024 * 1024)))
      expect([ response.status, json_body ]).to eq([ 413, { "error" => "file_too_large", "path" => "file_base64" } ])
      json_post imports_path, { file_base64: "@@não é base64@@" }
      expect([ response.status, json_body ]).to eq([ 422, { "error" => "invalid_file", "path" => "file_base64" } ])
      json_post imports_path, {}
      expect([ response.status, json_body ]).to eq([ 422, { "error" => "invalid_file", "path" => "file_base64" } ])
      upload("competencia;cnes;nivel;codigo;financiamento;programa_faec;quantidade;valor\n202612;2384299;group;04;mac;;1;1,00\n")
      expect([ response.status, json_body ]).to eq([ 422, { "error" => "invalid_file", "path" => "file_base64" } ])
      expect(FpoImport.count).to eq(0)
    end

    it "regulador → 403 missing_role (template, upload, leitura, apply e discard)" do
      stepped_up!(regulator)
      get "#{imports_path}/template.csv"
      expect([ response.status, json_body ]).to eq([ 403, { "error" => "missing_role" } ])
      upload(fixture("fpo_ok.csv"))
      expect([ response.status, json_body ]).to eq([ 403, { "error" => "missing_role" } ])
      %w[apply discard].each do |action|
        json_post "#{imports_path}/#{SecureRandom.uuid}/#{action}", { expected_version: 1 }
        expect([ response.status, json_body ]).to eq([ 403, { "error" => "missing_role" } ])
      end
      get "#{imports_path}/#{SecureRandom.uuid}"
      expect(response).to have_http_status(:forbidden)
    end
  end

  it "interruptor desligado → 403 feature_disabled care_regulation_apac (linhas e importação)" do
    Platform::Features.set!(city: city, key: Regulation::ApacGate::KEY, enabled: false, maintainer: ledi_maintainer!)
    stepped_up!(admin)
    disabled = [ 403, { "error" => "feature_disabled", "feature" => "care_regulation_apac" } ]
    get lines_path
    expect([ response.status, json_body ]).to eq(disabled)
    json_post lines_path, body
    expect([ response.status, json_body ]).to eq(disabled)
    get "#{imports_path}/template.csv"
    expect([ response.status, json_body ]).to eq(disabled)
    upload(fixture("fpo_ok.csv"))
    expect([ response.status, json_body ]).to eq(disabled)
    expect([ FpoLine.count, FpoImport.count ]).to eq([ 0, 0 ])
  end
end
