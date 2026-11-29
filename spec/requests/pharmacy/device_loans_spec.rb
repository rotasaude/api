require "rails_helper"

# Módulo 27 insumos (contrato §5; plano, Task 14; D13; rulings A13, A19, N11):
# o comodato de glicosímetro e leitor. Quem dispensa no local `unit` ativo
# empresta (com o termo), recebe de volta, troca e registra a perda (boletim
# cifrado, nunca devolvido nem listado); a lista por unidade não traz o nome do
# paciente; a lista nominal grava trilha; a retirada de insumos mostra a tira
# compatível do aparelho ativo. Os modelos são do municipal_admin, com
# step-up. Tudo exige `pharmacy_supplies`. Relógio fixo em todo exemplo.
RSpec.describe "Farmácia — comodato de aparelhos", type: :request do
  include ActiveSupport::Testing::TimeHelpers

  def now = Time.zone.local(2026, 11, 27, 10)
  around { |example| travel_to(now) { example.run } }

  let!(:city) { supplies_city! }
  let(:unit) { create_unit("UBS Vila Rica") }
  let!(:farmacia) { unit_location!(unit) }
  let(:pharmacist) { pharmacy_staff!(farmacia, "pharmacist") }
  let(:assistant) { pharmacy_staff!(farmacia, "pharmacy_assistant") }
  let(:patient) { registry_patient! }
  let(:strip) { supply_item!(group: "glucose_strip") }
  let(:model) { device_model!(name: "Glicosímetro Vida", compatible: strip) }

  def events(name) = DomainEvent.where(name: name)
  def lend(**over) = json_post("/pharmacy/device_loans", { location_id: farmacia.id, patient_id: patient.id, device_model_id: model.id,
                                                           serial_number: "GV-1001", term_accepted: true }.merge(over))
  def loan_json(loan)
    loan.reload
    { "id" => loan.id, "version" => loan.version, "status" => loan.status, "model" => { "id" => loan.device_model_id, "name" => loan.device_model.name,
                                                                                       "kind" => loan.device_model.kind },
      "serial_number" => loan.serial_number, "patient_id" => loan.patient_id, "health_unit" => { "id" => loan.health_unit_id, "name" => loan.health_unit.name },
      "closed_health_unit" => loan.closed_health_unit && { "id" => loan.closed_health_unit_id, "name" => loan.closed_health_unit.name },
      "term_accepted_at" => loan.term_accepted_at.iso8601, "loaned_at" => loan.loaned_at.iso8601, "returned_at" => loan.returned_at&.iso8601,
      "replaced_by_loan_id" => loan.replaced_by_loan_id }
  end

  describe "POST /pharmacy/device_loans" do
    it "auxiliar empresta com termo; sem termo → `term_required`" do
      sign_in_as(assistant)
      lend(term_accepted: false)
      expect([ response.status, json_body ]).to eq([ 422, { "error" => "term_required", "path" => "term_accepted",
                                                            "problems" => [ { "path" => "term_accepted", "error" => "term_required" } ] } ])
      lend(term_accepted: nil, serial_number: "GV 1001", device_model_id: SecureRandom.uuid)
      expect(json_body["problems"]).to eq([ { "path" => "device_model_id", "error" => "invalid_request" }, { "path" => "serial_number", "error" => "invalid_serial" },
                                            { "path" => "term_accepted", "error" => "term_required" } ])
      expect([ DeviceLoan.count, events("device_loan.changed").count ]).to eq([ 0, 0 ])

      lend
      expect(response).to have_http_status(:created)
      loan = DeviceLoan.sole
      expect(json_body).to eq(loan_json(loan))
      expect(loan).to have_attributes(status: "active", patient_id: patient.id, health_unit_id: unit.id, serial_number: "GV-1001", version: 1,
                                      term_accepted_at: now, loaned_at: now, returned_at: nil, created_by_user_id: assistant.id)
      expect(events("device_loan.changed").sole.payload).to eq("device_loan_id" => loan.id, "status" => "active", "user_id" => assistant.id)
    end

    it "serial de um ativo → 409 `serial_in_use`; modelo inativo → `device_model_inactive`; o devolvido libera o serial" do
      first = device_loan!(patient: registry_patient!, health_unit: unit, model: model, serial: "GV-1001")
      sign_in_as(pharmacist)
      lend
      expect([ response.status, json_body ]).to eq([ 409, { "error" => "serial_in_use", "path" => "serial_number" } ])
      lend(device_model_id: device_model!(active: false).id, serial_number: "GV-2")
      expect([ response.status, json_body["error"], json_body["path"] ]).to eq([ 422, "device_model_inactive", "device_model_id" ])
      expect(DeviceLoan.count).to eq(1)

      first.update!(status: "returned", returned_at: now, closed_health_unit: unit, version: 2)
      lend
      expect(response).to have_http_status(:created)
    end

    it "quem não dispensa no local → 403; local central → 403; paciente inexistente → 422; chave na query → 422" do
      sign_in_as(pharmacy_staff!(unit_location!, "pharmacist"))
      lend
      expect([ response.status, json_body ]).to eq([ 403, { "error" => "missing_role" } ])
      sign_in_as(pharmacy_staff!(central_location!, "stock_keeper"))
      lend(location_id: central_location!.id)
      expect(response).to have_http_status(:forbidden)
      sign_in_as(pharmacist)
      lend(patient_id: SecureRandom.uuid)
      expect([ response.status, json_body["path"] ]).to eq([ 422, "patient_id" ])
      post "/pharmacy/device_loans?serial_number=GV-1001", params: { location_id: farmacia.id }.to_json, headers: { "CONTENT_TYPE" => "application/json" }
      expect([ response.status, json_body["path"] ]).to eq([ 422, "serial_number" ])
      expect(DeviceLoan.count).to eq(0)
    end

    it "A19: sem `pharmacy_supplies` → 403 com a chave (empréstimo, modelos e admin)" do
      Platform::Features.set!(city: city, key: Supplies::Gate::KEY, enabled: false, maintainer: ledi_maintainer!)
      CityCatalog.reset_cache!
      disabled = [ 403, { "error" => "feature_disabled", "feature" => "pharmacy_supplies" } ]
      sign_in_as(pharmacist)
      lend
      expect([ response.status, json_body ]).to eq(disabled)
      get "/pharmacy/device_models"
      expect([ response.status, json_body ]).to eq(disabled)
      stepped_up!(pharmacy_admin!)
      get "/pharmacy/admin/device_models"
      expect([ response.status, json_body ]).to eq(disabled)
    end
  end

  describe "fim do empréstimo" do
    let!(:loan) { device_loan!(patient: patient, health_unit: unit, model: model, serial: "GV-1001", at: now - 30.days) }

    it "devolve: `returned` com `returned_at`, versão +1, evento só com ids" do
      sign_in_as(assistant)
      json_post "/pharmacy/device_loans/#{loan.id}/return", location_id: farmacia.id, expected_version: 1
      expect(response).to have_http_status(:ok)
      expect(json_body).to eq(loan_json(loan))
      expect(loan.reload).to have_attributes(status: "returned", returned_at: now, closed_health_unit_id: unit.id, version: 2)
      expect(events("device_loan.changed").sole.payload).to eq("device_loan_id" => loan.id, "status" => "returned", "user_id" => assistant.id)
    end

    it "troca: o antigo `replaced` e o novo ativo, mesmo paciente" do
      other_unit = create_unit("UBS Centro Novo")
      other = unit_location!(other_unit)
      replacement = device_model!(name: "Leitor Contínuo", kind: "cgm_reader")
      replacer = pharmacy_staff!(other, "pharmacist")
      sign_in_as(replacer)
      body = { location_id: other.id, expected_version: 1, device_model_id: replacement.id, serial_number: "GV-1001", term_accepted: true }
      json_post "/pharmacy/device_loans/#{loan.id}/replace", body
      expect([ response.status, json_body ]).to eq([ 409, { "error" => "serial_in_use", "path" => "serial_number" } ])
      json_post "/pharmacy/device_loans/#{loan.id}/replace", body.merge(serial_number: "LC-77", term_accepted: false)
      expect([ response.status, json_body["error"] ]).to eq([ 422, "term_required" ])
      expect([ DeviceLoan.count, loan.reload.status ]).to eq([ 1, "active" ])

      json_post "/pharmacy/device_loans/#{loan.id}/replace", body.merge(serial_number: "LC-77")
      expect(response).to have_http_status(:created)
      fresh = DeviceLoan.find_by!(serial_number: "LC-77")
      expect(json_body).to eq(loan_json(fresh))
      expect(fresh).to have_attributes(status: "active", patient_id: patient.id, health_unit_id: other_unit.id, device_model_id: replacement.id,
                                       term_accepted_at: now, loaned_at: now, version: 1)
      expect(loan.reload).to have_attributes(status: "replaced", replaced_by_loan_id: fresh.id, returned_at: now, health_unit_id: unit.id,
                                             closed_health_unit_id: other_unit.id, version: 2)
      expect(json_body["closed_health_unit"]).to be_nil
      expect(events("device_loan.changed").order(:occurred_at, :id).map(&:payload))
        .to match_array([ { "device_loan_id" => fresh.id, "status" => "active", "user_id" => replacer.id },
                          { "device_loan_id" => loan.id, "status" => "replaced", "user_id" => replacer.id } ])
    end

    it "perda grava o boletim cifrado e a lista não o mostra" do
      sign_in_as(pharmacist)
      json_post "/pharmacy/device_loans/#{loan.id}/loss", location_id: farmacia.id, expected_version: 1, police_report_number: "BO 1"
      expect([ response.status, json_body["error"], json_body["path"] ]).to eq([ 422, "invalid_police_report", "police_report_number" ])
      json_post "/pharmacy/device_loans/#{loan.id}/loss", location_id: farmacia.id, expected_version: 1, police_report_number: "BO-2026/7781"
      expect(response).to have_http_status(:ok)
      expect(json_body).to eq(loan_json(loan))
      expect(response.body).not_to include("2026/7781", "police_report")
      expect(loan.reload).to have_attributes(status: "lost", police_report_number: "BO-2026/7781", returned_at: now, closed_health_unit_id: unit.id,
                                             version: 2)
      stored = ApplicationRecord.connection.select_value("SELECT police_report_number FROM device_loans WHERE id = #{ApplicationRecord.connection.quote(loan.id)}")
      expect(stored).not_to include("7781")
      expect(events("device_loan.changed").sole.payload).to eq("device_loan_id" => loan.id, "status" => "lost", "user_id" => pharmacist.id)

      get "/pharmacy/device_loans?health_unit_id=#{unit.id}"
      expect(json_body["items"]).to eq([ loan_json(loan) ])
      get "/pharmacy/device_loans?patient_id=#{patient.id}"
      expect(json_body["items"]).to eq([ loan_json(loan) ])
      expect(response.body).not_to include("7781", "police_report")
    end

    # Q27 (docs aed8a7b): o ato pode ser em outra farmácia da cidade, desde que
    # quem atende tenha o papel nela. A origem fica; o fim guarda a unidade do ato.
    describe "em outro local (Q27)" do
      let(:unit_b) { create_unit("UBS Bairro Alto") }
      let(:farmacia_b) { unit_location!(unit_b) }

      it "quem dispensa na farmácia da unidade B devolve o emprestado na A → 200; `health_unit` A, `closed_health_unit` B" do
        clerk = pharmacy_staff!(farmacia_b, "pharmacy_assistant")
        sign_in_as(clerk)
        json_post "/pharmacy/device_loans/#{loan.id}/return", location_id: farmacia_b.id, expected_version: 1
        expect(response).to have_http_status(:ok)
        expect(json_body).to eq(loan_json(loan))
        expect(json_body.slice("health_unit", "closed_health_unit"))
          .to eq("health_unit" => { "id" => unit.id, "name" => unit.name }, "closed_health_unit" => { "id" => unit_b.id, "name" => unit_b.name })
        expect(loan.reload).to have_attributes(status: "returned", health_unit_id: unit.id, closed_health_unit_id: unit_b.id)
        get "/pharmacy/device_loans?health_unit_id=#{unit_b.id}"
        expect(json_body["items"]).to eq([])
      end

      it "a perda registrada na farmácia da unidade B → 200; `health_unit` A, `closed_health_unit` B" do
        sign_in_as(pharmacy_staff!(farmacia_b, "pharmacist"))
        json_post "/pharmacy/device_loans/#{loan.id}/loss", location_id: farmacia_b.id, expected_version: 1, police_report_number: "BO-55"
        expect(response).to have_http_status(:ok)
        expect(json_body.slice("health_unit", "closed_health_unit"))
          .to eq("health_unit" => { "id" => unit.id, "name" => unit.name }, "closed_health_unit" => { "id" => unit_b.id, "name" => unit_b.name })
        expect(loan.reload).to have_attributes(status: "lost", health_unit_id: unit.id, closed_health_unit_id: unit_b.id)
      end

      it "quem dispensa na A sem papel no local do ato → 403, nada gravado" do
        sign_in_as(pharmacist)
        json_post "/pharmacy/device_loans/#{loan.id}/return", location_id: farmacia_b.id, expected_version: 1
        expect([ response.status, json_body ]).to eq([ 403, { "error" => "missing_role" } ])
        json_post "/pharmacy/device_loans/#{loan.id}/loss", location_id: farmacia_b.id, expected_version: 1, police_report_number: "BO-55"
        expect(response).to have_http_status(:forbidden)
        expect(loan.reload).to have_attributes(status: "active", version: 1, closed_health_unit_id: nil, returned_at: nil)
        expect(events("device_loan.changed").count).to eq(0)
      end
    end

    it "versão velha → 409; sem versão → 422; empréstimo já encerrado → 409; inexistente → 404" do
      sign_in_as(pharmacist)
      json_post "/pharmacy/device_loans/#{loan.id}/return", location_id: farmacia.id
      expect([ response.status, json_body["error"], json_body["path"] ]).to eq([ 422, "expected_version_required", "expected_version" ])
      json_post "/pharmacy/device_loans/#{loan.id}/loss", location_id: farmacia.id, expected_version: 0, police_report_number: "BO-1"
      expect([ response.status, json_body ]).to eq([ 409, { "error" => "device_loan_changed" } ])
      json_post "/pharmacy/device_loans/#{loan.id}/return", location_id: farmacia.id, expected_version: 1
      expect(response).to have_http_status(:ok)
      json_post "/pharmacy/device_loans/#{loan.id}/return", location_id: farmacia.id, expected_version: 2
      expect([ response.status, json_body ]).to eq([ 409, { "error" => "device_loan_changed" } ])
      json_post "/pharmacy/device_loans/#{loan.id}/replace", location_id: farmacia.id, expected_version: 1, device_model_id: model.id,
                                                             serial_number: "GV-9", term_accepted: true
      expect([ response.status, json_body ]).to eq([ 409, { "error" => "device_loan_changed" } ])
      json_post "/pharmacy/device_loans/#{SecureRandom.uuid}/return", location_id: farmacia.id, expected_version: 1
      expect([ response.status, json_body ]).to eq([ 404, { "error" => "not_found" } ])
      expect([ loan.reload.version, DeviceLoan.count, events("device_loan.changed").count ]).to eq([ 2, 1, 1 ])
    end
  end

  describe "GET /pharmacy/device_loans" do
    it "lista por unidade pagina com `next_before`; sem o nome do paciente; filtro por situação" do
      loans = (1..3).map { |n| device_loan!(patient: patient, health_unit: unit, model: model, serial: "GV-#{n}", at: now - n.days) }
      device_loan!(patient: patient, health_unit: create_unit("UBS Longe"), model: model, serial: "GV-X")
      loans.last.update!(status: "returned", returned_at: now, closed_health_unit: unit, version: 2)
      sign_in_as(assistant)
      get "/pharmacy/device_loans?health_unit_id=#{unit.id}&limit=2"
      expect(response).to have_http_status(:ok)
      expect(json_body["items"]).to eq(loans.first(2).map { |loan| loan_json(loan) })
      expect(json_body["next_before"]).to be_present
      get "/pharmacy/device_loans?health_unit_id=#{unit.id}&limit=2&before=#{json_body['next_before']}"
      expect(json_body).to eq("items" => [ loan_json(loans.last) ], "next_before" => nil)
      get "/pharmacy/device_loans?health_unit_id=#{unit.id}&status=active"
      expect(json_body["items"].map { |item| item["id"] }).to eq(loans.first(2).map(&:id))
      expect(response.body).not_to include("Joana", patient.full_name)
      expect(events("clinical_record.viewed").count).to eq(0)

      get "/pharmacy/device_loans?health_unit_id=#{unit.id}&status=gone"
      expect([ response.status, json_body["path"] ]).to eq([ 422, "status" ])
      get "/pharmacy/device_loans?health_unit_id=#{unit.id}&before=xyz"
      expect([ response.status, json_body["error"] ]).to eq([ 422, "invalid_cursor" ])
      get "/pharmacy/device_loans?health_unit_id=#{SecureRandom.uuid}"
      expect([ response.status, json_body["path"] ]).to eq([ 422, "health_unit_id" ])
      get "/pharmacy/device_loans?health_unit_id=#{unit.id}&cpf=1"
      expect([ response.status, json_body["path"] ]).to eq([ 422, "cpf" ])
      get "/pharmacy/device_loans?health_unit_id=#{create_unit('UBS Sem Farmácia').id}"
      expect([ response.status, json_body ]).to eq([ 403, { "error" => "missing_role" } ])
    end

    it "lista nominal grava trilha; só `patient_id` na query; 30 por minuto" do
      loan = device_loan!(patient: patient, health_unit: unit, model: model)
      sign_in_as(pharmacist)
      get "/pharmacy/device_loans?patient_id=#{patient.id}"
      expect(json_body).to eq("items" => [ loan_json(loan) ], "next_before" => nil)
      expect(events("clinical_record.viewed").sole.payload).to include("patient_id" => patient.id, "user_id" => pharmacist.id, "access" => "pharmacy")
      get "/pharmacy/device_loans?patient_id=#{registry_patient!.id}"
      expect(json_body).to eq("items" => [], "next_before" => nil)
      expect(events("clinical_record.viewed").count).to eq(1)
      get "/pharmacy/device_loans?patient_id=#{patient.id}&health_unit_id=#{unit.id}"
      expect([ response.status, json_body["path"] ]).to eq([ 422, "health_unit_id" ])

      allow(Rails).to receive(:cache).and_return(ActiveSupport::Cache::MemoryStore.new)
      30.times { get "/pharmacy/device_loans?patient_id=#{patient.id}" }
      expect(response).to have_http_status(:ok)
      get "/pharmacy/device_loans?patient_id=#{patient.id}"
      expect([ response.status, json_body ]).to eq([ 429, { "error" => "too_many_requests" } ])
      get "/pharmacy/device_loans?health_unit_id=#{unit.id}"
      expect(response).to have_http_status(:ok)
    end
  end

  it "a retirada mostra a tira compatível do aparelho ativo" do
    Platform::Features.set!(city: city, key: SupplyPrograms::Gate::KEY, enabled: true, maintainer: ledi_maintainer!)
    CityCatalog.reset_cache!
    diabetes = supply_enrollment!(patient: patient, program: "diabetes", quotas: [])
    ostomy = supply_enrollment!(patient: patient, program: "ostomy", quotas: [])
    loan = device_loan!(patient: patient, health_unit: unit, model: model, serial: "GV-1001")
    bare = device_loan!(patient: patient, health_unit: unit, model: device_model!(name: "Leitor Sem Tira", kind: "cgm_reader"), serial: "LS-1",
                        at: now - 1.hour)
    old = device_loan!(patient: patient, health_unit: unit, model: model, serial: "GV-OLD", at: now - 9.days)
    old.update!(status: "returned", returned_at: now, closed_health_unit: unit, version: 2)
    sign_in_as(assistant)
    get "/pharmacy/supply_enrollments?patient_id=#{patient.id}"
    expect(response).to have_http_status(:ok)
    by_program = json_body["items"].index_by { |item| item["program"] }
    expect(by_program["diabetes"]["devices"]).to eq(
      [ { "loan_id" => bare.id, "model" => { "id" => bare.device_model_id, "name" => "Leitor Sem Tira", "kind" => "cgm_reader" }, "serial_number" => "LS-1",
          "compatible_item" => nil },
        { "loan_id" => loan.id, "model" => { "id" => model.id, "name" => "Glicosímetro Vida", "kind" => "glucometer" }, "serial_number" => "GV-1001",
          "compatible_item" => JSON.parse(Pharmacy::Json.supply_item(strip, dispensing_unit: strip.supply_unit).to_json) } ]
    )
    expect(by_program["ostomy"]["devices"]).to eq([])
    expect([ diabetes, ostomy ].map(&:id)).to match_array(json_body["items"].map { |item| item["id"] })
  end

  describe "modelos de aparelho" do
    let(:admin) { pharmacy_admin! }
    let(:input) { { name: "Accu-Chek Guide", kind: "glucometer", supplier: "Roche", compatible_supply_catalog_item_id: strip.id, active: true } }
    def model_json(row) = { "id" => row.id, "version" => row.version, "name" => row.name, "kind" => row.kind, "supplier" => row.supplier,
                            "compatible_supply_catalog_item_id" => row.compatible_supply_catalog_item_id,
                            "compatible_item" => row.compatible_supply_catalog_item_id &&
                              JSON.parse(Pharmacy::Json.supply_item(strip, dispensing_unit: strip.supply_unit).to_json),
                            "active" => row.active }

    it "admin cria modelo com step-up; farmacêutico → 403" do
      sign_in_as(pharmacist)
      json_post "/pharmacy/admin/device_models", input
      expect([ response.status, json_body ]).to eq([ 403, { "error" => "missing_role" } ])
      sign_in_as(step_up_enrolled!(admin))
      json_post "/pharmacy/admin/device_models", input
      expect([ response.status, json_body ]).to eq([ 401, { "error" => "mfa_required" } ])
      expect(DeviceModel.count).to eq(0)

      stepped_up!(admin)
      json_post "/pharmacy/admin/device_models", input
      expect(response).to have_http_status(:created)
      created = DeviceModel.sole
      expect(json_body).to eq(model_json(created))
      expect(created).to have_attributes(name: "Accu-Chek Guide", kind: "glucometer", supplier: "Roche", active: true, version: 1)
      expect(events("pharmacy.settings_changed").sole.payload).to eq("subject" => "device_models", "device_model_id" => created.id, "user_id" => admin.id)

      json_post "/pharmacy/admin/device_models", input.merge(name: "ACCU-CHEK GUIDE")
      expect([ response.status, json_body["error"], json_body["path"] ]).to eq([ 422, "device_model_name_taken", "name" ])
      json_post "/pharmacy/admin/device_models", input.merge(name: "AB", kind: "pump", compatible_supply_catalog_item_id: supply_item!(group: "lancet").id)
      expect(json_body["problems"].map { |problem| problem["path"] }).to eq(%w[name kind compatible_supply_catalog_item_id])
      expect(DeviceModel.count).to eq(1)

      get "/pharmacy/admin/device_models"
      expect(json_body).to eq("items" => [ model_json(created) ], "next_before" => nil)
    end

    it "PATCH com a versão: desativa; versão velha → 409 `device_model_changed`; a lista de quem entrega só traz os ativos" do
      row = device_model!(name: "Leitor Livre", kind: "cgm_reader", compatible: strip)
      kept = device_model!(name: "Glicosímetro Ativo", compatible: strip)
      stepped_up!(admin)
      json_patch = ->(body) { patch "/pharmacy/admin/device_models/#{row.id}", params: body.to_json, headers: { "CONTENT_TYPE" => "application/json" } }
      json_patch.call(active: false)
      expect([ response.status, json_body["error"] ]).to eq([ 422, "expected_version_required" ])
      json_patch.call(expected_version: 1, active: false)
      expect(response).to have_http_status(:ok)
      expect(row.reload).to have_attributes(active: false, version: 2, name: "Leitor Livre")
      expect(json_body).to eq(model_json(row))
      json_patch.call(expected_version: 1, active: true)
      expect([ response.status, json_body ]).to eq([ 409, { "error" => "device_model_changed" } ])
      patch "/pharmacy/admin/device_models/#{SecureRandom.uuid}", params: { expected_version: 1 }.to_json, headers: { "CONTENT_TYPE" => "application/json" }
      expect(response).to have_http_status(:not_found)

      sign_in_as(assistant)
      get "/pharmacy/device_models"
      expect(json_body).to eq("items" => [ model_json(kept) ], "next_before" => nil)
      sign_in_as(pharmacy_staff!(central_location!, "stock_keeper"))
      get "/pharmacy/device_models"
      expect([ response.status, json_body ]).to eq([ 403, { "error" => "missing_role" } ])
    end
  end
end
