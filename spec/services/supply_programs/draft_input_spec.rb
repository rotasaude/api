require "rails_helper"

# Módulo 27 (Valor 5, D4; Q7): o bloco `supply_programs` do rascunho. Só na
# consulta `general`, só médico (225*) ou enfermeiro (2235*); cada linha sai
# com a cota calculada pelas regras dadas (a do cliente é ignorada). A recusa
# leva o `path` (`supply_programs[i].<campo>`), nunca o valor.
RSpec.describe SupplyPrograms::DraftInput, type: :model do
  before do
    city = supplies_city!
    Platform::Features.set!(city: city, key: SupplyPrograms::Gate::KEY, enabled: true, maintainer: ledi_maintainer!)
    CityCatalog.reset_cache!
    ciap2_release!; cid10_release!; sigtap_release!
    quota_rules!(program: "diabetes", rules: [
                   { group: "glucose_strip", kind: "per_prescription", factor_field: "measurements_per_day" },
                   { group: "lancet", kind: "fixed", quantity: 100 },
                   { group: "insulin_syringe", kind: "per_prescription", factor_field: "applications_per_day",
                     profile_match: { "insulin_type" => %w[nph regular analog] } }
                 ])
  end
  after { Current.reset }

  let(:unit) { create_unit }
  let(:doctor) { doctor!(unit) }
  let(:consultation) { started_consultation!(unit: unit, doctor: doctor, citizen: verified_citizen!(1)) }
  let(:today) { Time.zone.today }
  let(:nph) { { "insulin_type" => "nph", "applications_per_day" => 2, "measurements_per_day" => 4 } }

  def line(**over)
    { "action" => "open", "program" => "diabetes", "cid10" => "E11.9", "profile" => nph,
      "valid_until" => (today >> 6).iso8601, "preferred_unit_id" => unit.id }.merge(over.transform_keys(&:to_s))
  end

  def call(lines, on: today) = described_class.call(lines, consultation: consultation, rules: described_class.active_rules, on: on)
  def refusal(result) = [ result.reason, result.details ]

  it "médico abre diabetes E11 com NPH e 4 medições → linha com `quotas` calculada" do
    result = call([ line("quotas" => [ { "group" => "lancet", "quantity" => 9_999 } ]) ])
    expect(result).to be_ok
    row = result.payload[:items].sole
    rules = SupplyQuotaRule.active.where(program: "diabetes").index_by(&:group)
    expect(row).to eq("action" => "open", "program" => "diabetes", "cid10" => "E119", "profile" => nph,
                      "valid_until" => (today >> 6).iso8601, "preferred_unit_id" => unit.id,
                      "quotas" => [
                        { "rule_id" => rules["glucose_strip"].id, "group" => "glucose_strip", "quantity" => 120, "period_days" => 30 },
                        { "rule_id" => rules["lancet"].id, "group" => "lancet", "quantity" => 100, "period_days" => 30 },
                        { "rule_id" => rules["insulin_syringe"].id, "group" => "insulin_syringe", "quantity" => 60, "period_days" => 30 }
                      ])
  end

  it "enfermeiro (223505) passa; dentista → `enroller_not_allowed`" do
    nurse = nurse!(unit)
    nursing = started_consultation!(unit: unit, doctor: nurse, citizen: verified_citizen!(2))
    expect(described_class.call([ line ], consultation: nursing, rules: {}, on: today)).to be_ok
    allow(consultation).to receive(:cbo_code).and_return("223208")
    expect(refusal(call([ line ]))).to eq([ :enroller_not_allowed, { path: "supply_programs" } ])
  end

  it "I10 no diabetes → `cid_not_in_program` path `supply_programs[0].cid10`; código fora da CID-10 → `invalid_cid10`" do
    expect(refusal(call([ line(cid10: "I10") ]))).to eq([ :cid_not_in_program, { path: "supply_programs[0].cid10" } ])
    expect(refusal(call([ line(cid10: "E99") ]))).to eq([ :invalid_cid10, { path: "supply_programs[0].cid10" } ])
  end

  it "validade de 2 meses → `invalid_validity`; 3 e 12 meses passam; 13 não" do
    expect(refusal(call([ line(valid_until: (today >> 2).iso8601) ]))).to eq([ :invalid_validity, { path: "supply_programs[0].valid_until" } ])
    expect(call([ line(valid_until: (today >> 3).iso8601) ])).to be_ok
    expect(call([ line(valid_until: (today >> 12).iso8601) ])).to be_ok
    expect(refusal(call([ line(valid_until: (today >> 13).iso8601) ]))).to eq([ :invalid_validity, { path: "supply_programs[0].valid_until" } ])
  end

  it "override sem motivo → `invalid_request` path `supply_programs[0].override_reason`; com motivo, a quantidade troca" do
    overrides = [ { "group" => "glucose_strip", "quantity" => 200 } ]
    expect(refusal(call([ line(quota_overrides: overrides) ])))
      .to eq([ :invalid_request, { path: "supply_programs[0].override_reason" } ])
    expect(refusal(call([ line(quota_overrides: overrides, override_reason: "curto") ])))
      .to eq([ :invalid_request, { path: "supply_programs[0].override_reason" } ])
    row = call([ line(quota_overrides: overrides, override_reason: "Glicemia instável, ajuste de dose") ]).payload[:items].sole
    expect(row["quotas"].find { |q| q["group"] == "glucose_strip" }["quantity"]).to eq(200)
    expect(row["override_reason"]).to eq("Glicemia instável, ajuste de dose")
    expect(refusal(call([ line(quota_overrides: [ { "group" => "ostomy_bag", "quantity" => 10 } ], override_reason: "x" * 20) ])))
      .to eq([ :invalid_request, { path: "supply_programs[0].quota_overrides[0].group" } ])
  end

  it "consulta `urgency` → `invalid_request` `supply_programs`" do
    allow(consultation).to receive(:kind).and_return("urgency")
    expect(refusal(call([ line ]))).to eq([ :invalid_request, { path: "supply_programs" } ])
  end

  it "perfil errado → `invalid_profile` com o path da chave; unidade inativa → `invalid_request`" do
    expect(refusal(call([ line(profile: nph.merge("measurements_per_day" => 11)) ])))
      .to eq([ :invalid_profile, { path: "supply_programs[0].profile.measurements_per_day" } ])
    inactive = create_unit("UBS Fechada", active: false)
    expect(refusal(call([ line(preferred_unit_id: inactive.id) ])))
      .to eq([ :invalid_request, { path: "supply_programs[0].preferred_unit_id" } ])
  end

  it "renovar/encerrar: inscrição de outro paciente → `not_found`; encerrar a `closed` → `enrollment_not_active`; abrir com ativa → `enrollment_exists`" do
    other = Patients::Resolve.call(verified_citizen!(3)).payload[:patient]
    foreign = supply_enrollment!(patient: other, program: "diabetes", quotas: [])
    expect(refusal(call([ { "action" => "close", "program" => "diabetes", "enrollment_id" => foreign.id } ])))
      .to eq([ :not_found, { path: "supply_programs[0].enrollment_id" } ])

    own = supply_enrollment!(patient: consultation.patient, program: "diabetes", quotas: [])
    expect(refusal(call([ line ]))).to eq([ :enrollment_exists, { path: "supply_programs[0].program" } ])
    renewed = call([ line(action: "renew", enrollment_id: own.id) ]).payload[:items].sole
    expect(renewed).to include("action" => "renew", "enrollment_id" => own.id)
    closing = call([ { "action" => "close", "program" => "diabetes", "enrollment_id" => own.id } ]).payload[:items].sole
    expect(closing).to eq("action" => "close", "program" => "diabetes", "enrollment_id" => own.id)

    own.update!(status: "closed", version: own.version + 1)
    expect(refusal(call([ { "action" => "close", "program" => "diabetes", "enrollment_id" => own.id } ])))
      .to eq([ :enrollment_not_active, { path: "supply_programs[0].enrollment_id" } ])
    expect(refusal(call([ line(action: "renew", enrollment_id: own.id) ])))
      .to eq([ :enrollment_not_active, { path: "supply_programs[0].enrollment_id" } ])
  end

  it "lista: mais de 4 linhas, dois do mesmo programa e chave desconhecida → `invalid_request`; [] passa" do
    expect(refusal(call([ line ] * 5))).to eq([ :invalid_request, { path: "supply_programs" } ])
    expect(refusal(call([ line, line ]))).to eq([ :invalid_request, { path: "supply_programs[1].program" } ])
    expect(refusal(call([ line(extra: 1) ]))).to eq([ :invalid_request, { path: "supply_programs[0].extra" } ])
    expect(refusal(call({ "action" => "open" }))).to eq([ :invalid_request, { path: "supply_programs" } ])
    expect(call([]).payload[:items]).to eq([])
  end
end
