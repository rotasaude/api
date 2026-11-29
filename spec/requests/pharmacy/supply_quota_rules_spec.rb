require "rails_helper"

# Módulo 27 insumos, Task 8 (contrato §4, D8, Q8): regras de cota por programa.
RSpec.describe "Farmácia — regras de cota dos insumos", type: :request do
  let!(:city) { supplies_city! }
  let(:admin) { pharmacy_admin! }
  let(:path) { "/pharmacy/admin/supply_quota_rules" }
  let(:strip) { { group: "glucose_strip", kind: "fixed", quantity: 50 } }
  let(:syringe) { { group: "insulin_syringe", kind: "per_prescription", factor_field: "applications_per_day", cap: 90, profile_match: { insulin_type: %w[nph regular analog] } } }
  let(:events) { DomainEvent.where(name: "pharmacy.settings_changed").order(:occurred_at, :id).map(&:payload) }

  def put_rules(rules, version: 0, program: "diabetes") = json_put(path, program: program, expected_version: version, rules: rules)

  it "admin grava com step-up e a versão sobe; GET mostra só as ativas" do
    stepped_up!(admin)
    get path, params: { program: "diabetes" }
    expect(json_body).to eq("program" => "diabetes", "version" => 0, "rules" => [])

    put_rules([ strip, syringe ])
    expect(response).to have_http_status(:ok)
    expect(json_body).to include("program" => "diabetes", "version" => 1)
    put_rules([ strip.merge(quantity: 60) ], version: 1)
    expect(json_body["version"]).to eq(2)

    get path, params: { program: "diabetes" }
    rule = json_body["rules"].sole
    expect(json_body["version"]).to eq(2)
    expect(rule.except("id")).to eq("position" => 1, "group" => "glucose_strip", "kind" => "fixed", "quantity" => 60, "factor_field" => nil,
                                    "period_days" => 30, "cap" => nil, "profile_match" => {})
    expect(events).to eq([ { "subject" => "supply_quota_rules", "user_id" => admin.id }, { "subject" => "supply_quota_rules", "user_id" => admin.id } ])
  end

  it "versão velha → 409 supply_quota_rules_changed e nada muda" do
    stepped_up!(admin)
    put_rules([ strip ])
    put_rules([ strip.merge(quantity: 70) ], version: 0)
    expect([ response.status, json_body ]).to eq([ 409, { "error" => "supply_quota_rules_changed" } ])
    expect(SupplyQuotaRule.active.sole.quantity).to eq(50)
  end

  it "sem expected_version → 422 expected_version_required" do
    stepped_up!(admin)
    json_put path, program: "diabetes", rules: []
    expect([ response.status, json_body["error"], json_body["path"] ]).to eq([ 422, "expected_version_required", "expected_version" ])
  end

  it "farmacêutico → 403; sem step-up → 401; sem pharmacy_supplies → 403 feature_disabled" do
    sign_in_as(pharmacy_staff!(central_location!, "pharmacist"))
    get path, params: { program: "diabetes" }
    expect(response).to have_http_status(:forbidden)
    put_rules([ strip ])
    expect(response).to have_http_status(:forbidden)

    sign_in_as(step_up_enrolled!(admin))
    put_rules([ strip ])
    expect([ response.status, json_body ]).to eq([ 401, { "error" => "mfa_required" } ])

    stepped_up!(admin)
    Platform::Features.set!(city: city, key: Supplies::Gate::KEY, enabled: false, maintainer: ledi_maintainer!)
    CityCatalog.reset_cache!
    get path, params: { program: "diabetes" }
    expect([ response.status, json_body ]).to eq([ 403, { "error" => "feature_disabled", "feature" => "pharmacy_supplies" } ])
  end

  it "program fora da lista → 422 path program" do
    stepped_up!(admin)
    get path, params: { program: "x" }
    expect([ response.status, json_body["path"] ]).to eq([ 422, "program" ])
    put_rules([], program: "x")
    expect([ response.status, json_body["path"] ]).to eq([ 422, "program" ])
  end

  it "`factor_field` na ostomia → 422 path rules[0].factor_field; recusas voltam todas em problems" do
    stepped_up!(admin)
    put_rules([ { group: "ostomy_bag", kind: "per_prescription", factor_field: "measurements_per_day" }, { group: "lancet", kind: "fixed", quantity: 0 } ], program: "ostomy")
    expect(response).to have_http_status(:unprocessable_entity)
    expect(json_body["path"]).to eq("rules[0].factor_field")
    expect(json_body["problems"].map { |p| p["path"] }).to eq(%w[rules[0].factor_field rules[1].group rules[1].quantity])
    expect(SupplyQuotaRule.count).to eq(0)
  end

  it "profile_match com chave de outro programa ou valor fora da lista → 422 path rules[i].profile_match" do
    stepped_up!(admin)
    put_rules([ strip.merge(profile_match: { stoma_type: [ "colostomy" ] }) ])
    expect(json_body["path"]).to eq("rules[0].profile_match")
    put_rules([ strip.merge(profile_match: { insulin_type: [ "x" ] }) ])
    expect(json_body["path"]).to eq("rules[0].profile_match")
  end

  it "mais de MAX_RULES regras → 422 path rules" do
    stepped_up!(admin)
    put_rules(Array.new(Supplies::Catalog::MAX_RULES + 1) { strip })
    expect([ response.status, json_body["path"] ]).to eq([ 422, "rules" ])
  end

  it "lista vazia zera o conjunto, a versão sobe e as regras antigas ficam com replaced_at (nunca apagadas)" do
    stepped_up!(admin)
    put_rules([ strip ])
    old = SupplyQuotaRule.sole
    before = json_body["version"]
    put_rules([], version: before)
    returned = json_body["version"]
    expect(returned).to be > before
    expect(json_body["rules"]).to eq([])
    get path, params: { program: "diabetes" }
    expect(json_body).to include("version" => returned, "rules" => [])
    expect(SupplyQuotaRule.find(old.id).replaced_at).to be_present
    expect(SupplyQuotaRule.find(old.id).replaced_by_user_id).to eq(admin.id)
    expect(SupplyQuotaRule.count).to eq(1)
  end

  it "ABA: A lê a versão, B grava [], C grava [X]; o PUT de A com a versão que leu → 409" do
    stepped_up!(admin)
    put_rules([ strip ])
    a_version = json_body["version"]
    put_rules([], version: a_version)
    b_version = json_body["version"]
    put_rules([ strip.merge(quantity: 70) ], version: b_version)
    expect(json_body["version"]).to be > a_version
    put_rules([ strip.merge(quantity: 99) ], version: a_version)
    expect([ response.status, json_body ]).to eq([ 409, { "error" => "supply_quota_rules_changed" } ])
    expect(SupplyQuotaRule.active.sole.quantity).to eq(70)
  end

  it "GET e a resposta do PUT leem a versão antes das regras (a corrida vira 409, nunca sobrescrita)" do
    stepped_up!(admin)
    order = []
    allow(SupplyQuotaRuleSet).to receive(:version_of).and_wrap_original { |original, *args| order << :version; original.call(*args) }
    allow(SupplyQuotaRule).to receive(:active).and_wrap_original { |original, *args| order << :rules; original.call(*args) }

    get path, params: { program: "diabetes" }
    expect(order).to eq(%i[version rules])
    order.clear
    put_rules([ strip ])
    expect(order.first(2)).to eq(%i[version rules])
  end
end
