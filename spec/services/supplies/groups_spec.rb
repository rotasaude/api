require "rails_helper"

RSpec.describe Supplies::Groups do
  def group(pdm, description = pdm) = described_class.for(pdm_name: pdm, description: description)

  it "tira reagente de glicose ou glicemia → glucose_strip" do
    expect(group("TIRA REAGENTE", "TIRA REAGENTE, TIPO: GLICOSE")).to eq("glucose_strip")
    expect(group("TIRA REAGENTE", "TIRA REAGENTE, APLICAÇÃO: GLICEMIA CAPILAR")).to eq("glucose_strip")
    expect(group("TIRA REAGENTE", "TIRA REAGENTE, TIPO: CETONA")).to eq("other")
  end

  it "lanceta → lancet" do
    expect(group("LANCETA", "LANCETA, CALIBRE: 28G")).to eq("lancet")
  end

  it "seringa de insulina → insulin_syringe" do
    expect(group("SERINGA", "SERINGA, TIPO: INSULINA, CAPACIDADE: 1 ML")).to eq("insulin_syringe")
    expect(group("SERINGA", "SERINGA, TIPO: HIPODÉRMICA")).to eq("other")
  end

  it "agulha de caneta → pen_needle" do
    expect(group("AGULHA P/ CANETA INSULINA", "AGULHA P/ CANETA INSULINA, CALIBRE: 32G")).to eq("pen_needle")
  end

  it "bolsa de colostomia/estomia → ostomy_bag" do
    expect(group("BOLSA P/ COLOSTOMIA", "BOLSA P/ COLOSTOMIA, TIPO: FECHADA")).to eq("ostomy_bag")
    expect(group("SISTEMA P/ ESTOMIA", "SISTEMA P/ ESTOMIA, APLICAÇÃO: INTESTINAL, TIPO: BOLSA")).to eq("ostomy_bag")
  end

  it "placa, pasta, pó, anel de estomia intestinal ou urinária → ostomy_accessory" do
    expect(group("PLACA P/ OSTOMIA", "PLACA P/ OSTOMIA, APLICAÇÃO: INTESTINAL")).to eq("ostomy_accessory")
    expect(group("ADJUVANTE P/ ESTOMIA", "ADJUVANTE P/ ESTOMIA, APLICAÇÃO: URINÁRIA, TIPO: PASTA")).to eq("ostomy_accessory")
    expect(group("PÓ P/ ESTOMIA", "PÓ P/ ESTOMIA, APLICAÇÃO: INTESTINAL")).to eq("ostomy_accessory")
    expect(group("ANEL P/ ESTOMIA", "ANEL P/ ESTOMIA, APLICAÇÃO: INTESTINAL")).to eq("ostomy_accessory")
  end

  it "sistema p/ estomia tipo base adesiva → ostomy_accessory" do
    expect(group("SISTEMA P/ ESTOMIA", "SISTEMA P/ ESTOMIA, APLICAÇÃO: INTESTINAL, TIPO: BASE ADESIVA, MODELO: FECHADA")).to eq("ostomy_accessory")
  end

  it "adjuvante de aplicação respiratória (traqueostomia) → other" do
    expect(group("ADJUVANTE P/ ESTOMIA", "ADJUVANTE P/ ESTOMIA, APLICAÇÃO: RESPIRATÓRIA, TIPO: FILTRO")).to eq("other")
  end

  it "PO e ANEL só como palavra inteira" do
    expect(group("POLIETILENO P/ ESTOMIA", "POLIETILENO P/ ESTOMIA, APLICAÇÃO: INTESTINAL")).to eq("other")
    expect(group("TRANSPORTE P/ OSTOMIA", "ANELAR P/ OSTOMIA INTESTINAL")).to eq("other")
  end

  it "fralda → other" do
    expect(group("FRALDA DESCARTÁVEL", "FRALDA DESCARTÁVEL, TIPO: GERIÁTRICA")).to eq("other")
  end

  it "todo grupo devolvido está em Supplies::Catalog::GROUPS" do
    expect(YAML.load_file(Rails.root.join("config/supplies/groups.yml")).fetch("rules").map { |r| r["group"] } - Supplies::Catalog::GROUPS).to be_empty
  end
end
