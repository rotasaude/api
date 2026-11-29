require "rails_helper"

RSpec.describe SupplyPrograms::Quota do
  let(:profile) { { "insulin_type" => "nph", "applications_per_day" => 2, "measurements_per_day" => 4 } }

  def rule(over) = { "id" => SecureRandom.uuid, "position" => 1, "period_days" => 30, "profile_match" => {}, "quantity" => nil, "factor_field" => nil, "cap" => nil }.merge(over.transform_keys(&:to_s))

  def compute(rules, **over) = described_class.compute(program: "diabetes", profile: profile, rules: rules, **over)

  it "Campinas: tira `fixed` 50/30 → 50" do
    strip = rule(group: "glucose_strip", kind: "fixed", quantity: 50)
    expect(compute([ strip ])).to eq([ { "rule_id" => strip["id"], "group" => "glucose_strip", "quantity" => 50, "period_days" => 30 } ])
  end

  it "São Paulo: tira `per_prescription` com 4 medições → 120; com `cap` 100 → 100" do
    strip = rule(group: "glucose_strip", kind: "per_prescription", factor_field: "measurements_per_day")
    expect(compute([ strip ]).first["quantity"]).to eq(120)
    capped = strip.merge("cap" => 100)
    expect(compute([ capped ]).first["quantity"]).to eq(100)
  end

  it "seringa por aplicações com `insulin_type: none` e `profile_match` das insulinas → sem seringa" do
    syringe = rule(group: "insulin_syringe", kind: "per_prescription", factor_field: "applications_per_day",
                   profile_match: { "insulin_type" => %w[nph regular analog] })
    expect(compute([ syringe ]).map { |q| q["group"] }).to eq([ "insulin_syringe" ])
    expect(described_class.compute(program: "diabetes", profile: profile.merge("insulin_type" => "none"), rules: [ syringe ])).to eq([])
  end

  it "zero aplicações tira o grupo (0 sai)" do
    syringe = rule(group: "insulin_syringe", kind: "per_prescription", factor_field: "applications_per_day")
    expect(described_class.compute(program: "diabetes", profile: profile.merge("applications_per_day" => 0), rules: [ syringe ])).to eq([])
  end

  it "duas regras para tira, a primeira (por position) que casa vale" do
    second = rule(group: "glucose_strip", kind: "fixed", quantity: 10, position: 2)
    first = rule(group: "glucose_strip", kind: "fixed", quantity: 60, position: 1)
    expect(compute([ second, first ]).first).to include("quantity" => 60, "rule_id" => first["id"])
    narrow = rule(group: "glucose_strip", kind: "fixed", quantity: 5, position: 1, profile_match: { "insulin_type" => [ "analog" ] })
    expect(compute([ narrow, second ]).first).to include("quantity" => 10, "rule_id" => second["id"])
  end

  it "override de tira 200 → 200 com o `rule_id` da regra; grupo sem regra entra com rule_id nil e 30 dias" do
    strip = rule(group: "glucose_strip", kind: "fixed", quantity: 50)
    result = compute([ strip ], overrides: [ { "group" => "glucose_strip", "quantity" => 200 }, { "group" => "lancet", "quantity" => 100 } ])
    expect(result).to eq([ { "rule_id" => strip["id"], "group" => "glucose_strip", "quantity" => 200, "period_days" => 30 },
                           { "rule_id" => nil, "group" => "lancet", "quantity" => 100, "period_days" => 30 } ])
  end

  it "sem regras → []; aceita o SupplyQuotaRule" do
    expect(compute([])).to eq([])
  end
end
