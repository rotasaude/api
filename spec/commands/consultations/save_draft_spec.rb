# spec/commands/consultations/save_draft_spec.rb
require "rails_helper"

# ADR 0031 (spec §4): autosave só do autor e só do rascunho; só o que veio
# muda. Review Focus 3: entrada ruim não grava nada.
RSpec.describe Consultations::SaveDraft do
  before { Current.city = clinical_city!; ciap2_release!; cid10_release!; sigtap_release! }
  after { Current.reset }

  let(:unit) { create_unit }
  let(:doctor) { doctor!(unit) }
  let(:consultation) { started_consultation!(unit: unit, doctor: doctor, citizen: verified_citizen!(1)) }

  def save(params, by: doctor) = described_class.call(consultation: consultation, params: params, by: by)

  it "grava texto, sinais, tipo e itens; um autosave parcial não apaga o resto" do
    expect(save(draft_body)).to be_ok
    expect(save({ "plan" => "Metformina 850 mg" })).to be_ok
    consultation.reload
    expect(consultation.slice(:subjective, :plan, :systolic, :care_type))
      .to eq("subjective" => "Refere sede e poliúria há dois meses", "plan" => "Metformina 850 mg", "systolic" => 130, "care_type" => 5)
    expect(consultation.draft_items.keys).to match_array(%w[evaluated_problems conducts exam_requests])
    expect(save({ "conducts" => [ 9 ] })).to be_ok
    expect(consultation.reload.draft_items["conducts"]).to eq([ 9 ])
    expect(consultation.draft_items["evaluated_problems"].sole["code"]).to eq("T90")
  end

  it "entrada inválida não grava nada (nem o texto válido do mesmo corpo)" do
    save(draft_body)
    result = save({ "subjective" => "novo texto", "vitals" => { "systolic" => 120 } })
    expect([ result.reason, result.details ]).to eq([ :implausible_vital, { field: "diastolic" } ])
    expect(consultation.reload.subjective).to eq("Refere sede e poliúria há dois meses")
  end

  it "só o autor; só rascunho" do
    colleague = doctor!(unit, cbo: "223505")
    expect(save({ "plan" => "x" }, by: colleague).reason).to eq(:not_author)
    consultation.update!(status: "finalized", finalized_at: Time.current, care_type: 5, draft_items: {})
    expect(save({ "plan" => "depois" }).reason).to eq(:not_draft)
  end

  # Módulo 27 (Valor 5, D4; Q7, Q15): o bloco `supply_programs`, com o
  # interruptor lido fora da transação; a resposta traz a cota calculada.
  describe "supply_programs" do
    before do
      supplies_city!
      quota_rules!(program: "diabetes", rules: [ { group: "lancet", kind: "fixed", quantity: 100 } ])
    end

    let(:programs) do
      [ { "action" => "open", "program" => "diabetes", "cid10" => "E119", "valid_until" => (Time.zone.today >> 6).iso8601,
          "profile" => { "insulin_type" => "none", "applications_per_day" => 0, "measurements_per_day" => 2 },
          "preferred_unit_id" => unit.id, "quotas" => [ { "group" => "lancet", "quantity" => 9_999 } ] } ]
    end

    def programs_on!(enabled = true)
      Platform::Features.set!(city: Current.city, key: SupplyPrograms::Gate::KEY, enabled: enabled, maintainer: ledi_maintainer!)
      CityCatalog.reset_cache!
    end

    it "com `supply_programs` desligado → 403 com a chave; o resto do rascunho não muda" do
      save(draft_body)
      result = save({ "plan" => "outro plano", "supply_programs" => programs })
      expect([ result.reason, result.details ]).to eq([ :feature_disabled, { feature: "supply_programs" } ])
      expect(consultation.reload.plan).to eq("Metformina 500 mg; retorno em 30 dias")
      expect(consultation.draft_items).not_to have_key("supply_programs")
    end

    # Q22: desligado, `[]` (ou nenhum bloco) limpa o bloco; qualquer linha segue 403.
    it "desligado: `[]` limpa o bloco gravado; uma linha → 403 `feature_disabled`" do
      programs_on!
      expect(save(draft_body("supply_programs" => programs))).to be_ok
      programs_on!(false)
      result = save({ "supply_programs" => programs })
      expect([ result.reason, result.details ]).to eq([ :feature_disabled, { feature: "supply_programs" } ])
      expect(consultation.reload.draft_items["supply_programs"].size).to eq(1)
      expect(save({ "plan" => "sem o bloco" })).to be_ok
      expect(save({ "supply_programs" => [] })).to be_ok
      expect(consultation.reload.draft_items["supply_programs"]).to eq([])
      expect(consultation.plan).to eq("sem o bloco")
    end

    it "o `PATCH` responde `supply_programs[0].quotas` com a cota calculada, e a `quotas` do cliente é ignorada (Q7)" do
      programs_on!
      result = save(draft_body("supply_programs" => programs))
      expect(result).to be_ok
      rule = SupplyQuotaRule.active.sole
      expected = [ { "rule_id" => rule.id, "group" => "lancet", "quantity" => 100, "period_days" => 30 } ]
      expect(consultation.reload.draft_items["supply_programs"].sole["quotas"]).to eq(expected)
      json = Consultations::Json.consultation(result.payload[:consultation].reload).deep_stringify_keys
      expect(json["supply_programs"].sole).to include("action" => "open", "program" => "diabetes", "quotas" => expected)
      # A lista substitui a anterior; um autosave sem a chave não a toca.
      expect(save({ "plan" => "x" })).to be_ok
      expect(consultation.reload.draft_items["supply_programs"].size).to eq(1)
      expect(save({ "supply_programs" => [] })).to be_ok
      expect(consultation.reload.draft_items["supply_programs"]).to eq([])
    end

    it "recusa do bloco não grava nada do corpo" do
      programs_on!
      save(draft_body)
      result = save({ "plan" => "novo", "supply_programs" => [ programs.first.merge("cid10" => "I10") ] })
      expect([ result.reason, result.details ]).to eq([ :cid_not_in_program, { path: "supply_programs[0].cid10" } ])
      expect(consultation.reload.plan).to eq("Metformina 500 mg; retorno em 30 dias")
    end
  end
end
