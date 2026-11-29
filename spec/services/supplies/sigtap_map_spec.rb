require "rails_helper"

RSpec.describe Supplies::SigtapMap do
  def code(pdm, description) = described_class.for(pdm_code: pdm, pdm_name: "SISTEMA P/ ESTOMIA", description: description)

  it "as quatro regras, a mais específica primeiro" do
    expect(code(19_897, "APLICAÇÃO: INTESTINAL, TIPO: BOLSA E BASE ADESIVA COMPATÍVEL 2 PEÇAS, MODELO: DRENÁVEL")).to eq("0701050047")
    expect(code(19_897, "APLICAÇÃO: INTESTINAL, TIPO: BOLSA, MODELO: FECHADA")).to eq("0701050012")
    expect(code(19_897, "APLICAÇÃO: INTESTINAL, TIPO: BOLSA C/ BASE ADESIVA 1 PEÇA, MODELO: DRENÁVEL")).to eq("0701050020")
    expect(code(19_897, "APLICAÇÃO: URINÁRIA, TIPO: BOLSA, MODELO: DRENÁVEL")).to eq("0701060026")
  end

  it "só base adesiva, outra PDM ou aplicação sem regra: nil" do
    expect(code(19_897, "APLICAÇÃO: INTESTINAL, TIPO: BASE ADESIVA, MODELO: FECHADA")).to be_nil
    expect(code(19_898, "APLICAÇÃO: INTESTINAL, TIPO: BOLSA, MODELO: DRENÁVEL")).to be_nil
    expect(code(19_897, "APLICAÇÃO: URINÁRIA, TIPO: BOLSA, MODELO: FECHADA")).to be_nil
  end

  it "em ambiente publicado (production), a regra review é ignorada e o item fica sem sigtap_code" do
    allow(Rails).to receive(:env).and_return(ActiveSupport::StringInquirer.new("production"))
    expect(code(19_897, "APLICAÇÃO: INTESTINAL, TIPO: BOLSA, MODELO: FECHADA")).to be_nil
  end

  it "todo código do YAML tem 10 dígitos e review true" do
    rules = YAML.load_file(Rails.root.join("config/supplies/ostomy_sigtap.yml")).fetch("rules")
    expect(rules.size).to eq(4)
    expect(rules).to all(include("review" => true))
    expect(rules.map { |r| r["sigtap_code"] }).to all(match(/\A[0-9]{10}\z/))
  end
end
