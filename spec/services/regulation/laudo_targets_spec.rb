require "rails_helper"

# Módulo 26b, Task 4 (Valor 5; contrato Q6): o segundo caminho do G11 — o alvo
# por laudo. apac/aih: grupo em `groups`, algum instrumento do laudo e nenhum de
# BPA; oci: grupo 09 com APAC principal; bpa: a regra do 26a.
RSpec.describe Regulation::LaudoTargets, type: :model do
  before { apac_sigtap! }

  let(:release) { Terminology::Sigtap.release_for(Time.zone.today.strftime("%Y%m")) }

  def accepted(code, rel = release) = Regulation::ApacCatalog::KINDS.select { |kind| described_class.accepts?(kind: kind, code: code, release: rel) }

  it "`0305010107` (só 06) aceita `apac` e recusa `aih` e `bpa`" do
    expect(accepted("0305010107")).to eq(%w[apac])
  end

  it "`0407030026` (só 03) aceita `aih`" do
    expect(accepted("0407030026")).to eq(%w[aih])
  end

  it "`0409050083` (03 06) aceita `apac` e `aih`" do
    expect(accepted("0409050083")).to eq(%w[apac aih])
  end

  it "`0209010037` (02 04 06 07, tem BPA) recusa `apac` e segue `bpa`" do
    expect(accepted("0209010037")).to eq(%w[bpa])
  end

  it "a OCI 09 (`0901010014`, só 06) aceita só `oci`" do
    expect(accepted("0901010014")).to eq(%w[oci])
  end

  it "procedimento só com 04 (AIH especial) recusa `aih` (Q6); grupo 05 recusa todos" do
    other = apac_release!("209801", procedures: {
      "0406010129" => [ "COLOCACAO DE BALAO INTRA-AORTICO", %w[04] ],                  # só AIH especial (SIGTAP 202611)
      "0506010015" => [ "ACOMPANHAMENTO DE PACIENTE POS-TRANSPLANTE DE CORNEA", %w[06] ], # grupo 05, só APAC
      "0501010017" => [ "PROCEDIMENTO DO GRUPO 05 COM BPA", %w[02] ]
    })
    expect(accepted("0406010129", other)).to eq([])
    expect(accepted("0506010015", other)).to eq([])
    expect(accepted("0501010017", other)).to eq([])
  end

  it "código fora da release, tipo desconhecido ou release nula → false" do
    expect(accepted("0301019999")).to eq([])
    expect(described_class.accepts?(kind: "xyz", code: "0305010107", release: release)).to be(false)
    expect(described_class.accepts?(kind: "apac", code: "0305010107", release: nil)).to be(false)
  end

  describe ".compatible_types (Q24)" do
    it "tipo 1; e também o 5 quando o principal é do grupo 09" do
      expect(described_class.compatible_types("0901010014")).to eq(%w[1 5])
      expect(described_class.compatible_types("0409050083")).to eq(%w[1])
    end
  end
end
