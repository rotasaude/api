require "rails_helper"

RSpec.describe Supplies::Units, type: :model do
  def unit(sigla, nome, seq) = Medications::Catmat::UnitRow.new(sigla: sigla, nome: nome, capacidade: 1, sequencia: seq)

  it "UNIDADE ativa vence, mesmo com outras de menor sequência" do
    expect(described_class.pick([ unit("RO", "ROLO", 1), unit("UN", "UNIDADE", 3), unit("EMB", "EMBALAGEM", 2) ])).to eq([ "unidade", false ])
  end

  it "sem UNIDADE: a de menor sequência; mais de uma pede revisão, uma só não" do
    expect(described_class.pick([ unit("FR", "FRASCO", 2), unit("CX", "CAIXA", 1) ])).to eq([ "caixa", true ])
    expect(described_class.pick([ unit("CX", "CAIXA", 1) ])).to eq([ "caixa", false ])
  end

  it "nenhuma unidade: unidade com revisão" do
    expect(described_class.pick([])).to eq([ "unidade", true ])
    expect(described_class.pick(nil)).to eq([ "unidade", true ])
  end

  it "nome acima de 20 caracteres (o limite de supply_unit): unidade com revisão" do
    expect(described_class.pick([ unit("PCT", "PACOTE COM CEM UNIDADES", 1) ])).to eq([ "unidade", true ])
    expect(described_class.pick([ unit("PCT", "PACOTE COM VINTE UND", 1) ])).to eq([ "pacote com vinte und", false ])
  end
end
