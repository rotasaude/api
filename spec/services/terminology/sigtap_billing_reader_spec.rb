# spec/services/terminology/sigtap_billing_reader_spec.rb
require "rails_helper"
require Rails.root.join("lib/sigtap_sample").to_s

# Módulo 26b, Task 1 (contrato §2; pré-voo B5, A-c4, A-n2, A-n3): a SIGTAP da
# plataforma passa a guardar o faturamento — financiamento, SH/SP, rubrica,
# compatibilidades, habilitações e o catálogo de atributos. Os arquivos novos
# são opcionais: o recorte antigo importa como antes, com zero linhas novas.
RSpec.describe Terminology::SigtapReader, type: :model do
  let(:tmp) { Pathname(Dir.mktmpdir) }
  after { FileUtils.remove_entry(tmp) }

  let(:real_zip) { Rails.root.join("vendor/regulation/2026-11-30/TabelaUnificada_202611_v2611051737.zip") }

  def sample(name = "recorte", competence: "202611", billing: true)
    SigtapSample.write_to(tmp.join(name), competence: competence, billing: billing)
  end

  def import(version, dir = sample(version, competence: version))
    Terminology::Import.call(kind: "sigtap", version: version, path: dir)
  end

  def append(dir, file, line)
    File.open(dir.join("#{file}.txt"), "ab") { |f| f.write("#{line}\r\n") }
  end

  it "o recorte com tb_financiamento grava 06 MAC e 04 FAEC na release, com as contagens novas" do
    result = import("202611")

    expect(result).to be_ok
    release = result.payload[:release]
    expect(SigtapFinancing.where(release_id: release.id).pluck(:code, :name)).to include(
      [ "06", "MEDIA E ALTA COMPLEXIDADE (MAC)" ], [ "04", "FUNDO DE ACOES ESTRATEGICAS E COMPENSACOES (FAEC)" ]
    )
    expect(result.payload[:counts]).to include(sigtap_financings: 7, sigtap_procedure_compatibilities: 4,
                                               sigtap_procedure_habilitations: 17, sigtap_attributes: 18)
  end

  it "o procedimento ganha amount_sh_cents, amount_sp_cents, financing_code e rubric_code" do
    release = import("202611").payload[:release]

    expect(SigtapProcedure.find_by!(release_id: release.id, code: "0407030026"))
      .to have_attributes(amount_sa_cents: nil, amount_sh_cents: 64_033, amount_sp_cents: 35_601, financing_code: "06",
                          rubric_code: nil)
    expect(SigtapProcedure.find_by!(release_id: release.id, code: "0901010014"))
      .to have_attributes(amount_sa_cents: 22_245, amount_sh_cents: nil, amount_sp_cents: nil, financing_code: "04",
                          rubric_code: "040086")
    expect(SigtapProcedure.find_by!(release_id: release.id, code: "0301010064").financing_code).to eq("01")
  end

  it "rl_procedimento_compativel grava principal 0901010014 × secundário 0301010072 com os dois registros, tipo e quantidade" do
    release = import("202611").payload[:release]

    row = SigtapProcedureCompatibility.find_by!(release_id: release.id, principal_code: "0901010014", secondary_code: "0301010072")
    expect(row).to have_attributes(principal_instrument_code: "06", secondary_instrument_code: "07", compatibility_type: "1",
                                   max_quantity: 2)
  end

  it "duas linhas do mesmo par com tipos diferentes entram (B5)" do
    dir = sample
    append(dir, "rl_procedimento_compativel", "0901010014060301010072075" "0002" "202611")

    result = import("202611", dir)
    expect(result).to be_ok
    types = SigtapProcedureCompatibility.where(release_id: result.payload[:release].id, principal_code: "0901010014",
                                               secondary_code: "0301010072").pluck(:compatibility_type)
    expect(types).to contain_exactly("1", "5")
  end

  it "rl_procedimento_habilitacao grava 3801 para o principal da OCI; grupo em branco = nulo" do
    release = import("202611").payload[:release]

    rows = SigtapProcedureHabilitation.where(release_id: release.id, procedure_code: "0901010014")
    expect(rows.pluck(:habilitation_code)).to include("3801")
    expect(rows.pluck(:habilitation_group).uniq).to eq([ nil ])
  end

  it "habilitação repetida que muda só no grupo entra (B5)" do
    dir = sample
    append(dir, "rl_procedimento_habilitacao", "0901010014" "3801" "0001" "202611")
    append(dir, "rl_procedimento_habilitacao", "0901010014" "3801" "0002" "202611")

    result = import("202611", dir)
    expect(result).to be_ok
    groups = SigtapProcedureHabilitation.where(release_id: result.payload[:release].id, procedure_code: "0901010014",
                                               habilitation_code: "3801").pluck(:habilitation_group)
    expect(groups).to contain_exactly(nil, "0001", "0002")
  end

  it "tb_detalhe grava 052 no catálogo de atributos" do
    release = import("202611").payload[:release]

    expect(SigtapAttribute.find_by!(release_id: release.id, code: "052").name)
      .to eq("PROGRAMA MAIS ACESSO A ESPECIALISTAS - COMPONENTE CIRURGIAS AMBULATORIAIS")
    expect(SigtapProcedureAttribute.where(release_id: release.id, procedure_code: "0409050083").pluck(:attribute_code)).to include("052")
  end

  it "compatibilidade que aponta para procedimento ausente (principal ou secundário) recusa a release inteira" do
    [ "9999999999060301010072071" "0001" "202611", "0901010014069999999999071" "0001" "202611" ].each_with_index do |line, i|
      dir = sample("ausente-#{i}")
      append(dir, "rl_procedimento_compativel", line)

      result = import("202611", dir)
      expect(result.reason).to eq(:invalid_file)
      expect(result.message).to match(/procedimento ausente/)
    end
    expect(TerminologyRelease.where(kind: "sigtap", version: "202611", status: "active")).to be_empty
    expect(SigtapProcedureCompatibility.count).to eq(0)
  end

  it "habilitação que aponta para procedimento ausente recusa a release inteira" do
    dir = sample
    append(dir, "rl_procedimento_habilitacao", "9999999999" "3801" "    " "202611")

    expect(import("202611", dir).reason).to eq(:invalid_file)
    expect(SigtapProcedureHabilitation.count).to eq(0)
  end

  it "recorte antigo (sem os arquivos novos nem as colunas novas) importa como hoje, com zero linhas novas" do
    result = import("202611", sample(billing: false))

    expect(result).to be_ok
    expect(result.payload[:counts]).to include(sigtap_financings: 0, sigtap_procedure_compatibilities: 0,
                                               sigtap_procedure_habilitations: 0, sigtap_attributes: 0)
    expect(SigtapProcedure.find_by!(release_id: result.payload[:release].id, code: "0901010014"))
      .to have_attributes(financing_code: nil, rubric_code: nil, amount_sa_cents: 22_245)
  end

  describe "Terminology::SigtapBilling.loaded?" do
    let(:november) { Date.new(2026, 11, 15) }

    it "é falso sem release e sem financiamento, verdadeiro com; usa a release anterior quando falta a do mês" do
      expect(Terminology::SigtapBilling.loaded?(today: november)).to be(false)

      expect(import("202611", sample("antigo", billing: false))).to be_ok
      expect(Terminology::SigtapBilling.loaded?(today: november)).to be(false)

      expect(import("202611", sample("novo"))).to be_ok
      expect(Terminology::SigtapBilling.loaded?(today: november)).to be(true)
      expect(Terminology::SigtapBilling.loaded?(today: Date.new(2026, 12, 3))).to be(true)
      expect(Terminology::SigtapBilling.loaded?(today: Date.new(2026, 10, 31))).to be(false)
    end
  end

  describe "SigtapProcedure#amount_total_cents" do
    it "soma SA, SH e SP e trata nulo como 0" do
      expect(SigtapProcedure.new(amount_sa_cents: 100, amount_sh_cents: nil, amount_sp_cents: 50).amount_total_cents).to eq(150)
      expect(SigtapProcedure.new.amount_total_cents).to eq(0)

      release = import("202611").payload[:release]
      expect(SigtapProcedure.find_by!(release_id: release.id, code: "0409050083").amount_total_cents).to eq(21_912 + 9_772 + 12_140)
    end
  end

  # B5: com o índice "natural", a SIGTAP real falharia (pares repetidos por
  # TP_COMPATIBILIDADE e por NU_GRUPO_HABILITACAO). O ZIP do vendor é a prova.
  it "a SIGTAP real 202611 do vendor importa inteira, sem violar os índices únicos" do
    result = Terminology::Import.call(kind: "sigtap", version: "202611", path: real_zip)

    expect(result).to be_ok, -> { result.message.to_s }
    expect(result.payload[:counts]).to include(sigtap_procedures: 5068, sigtap_financings: 7,
                                               sigtap_procedure_compatibilities: 12_765,
                                               sigtap_procedure_habilitations: 11_635, sigtap_attributes: 69)
    release = result.payload[:release]
    expect(SigtapFinancing.find_by!(release_id: release.id, code: "06").name).to eq("Média e Alta Complexidade (MAC)")
    expect(SigtapProcedure.find_by!(release_id: release.id, code: "0901010014"))
      .to have_attributes(financing_code: "04", rubric_code: "040086", amount_sa_cents: 22_245)
    expect(SigtapProcedureCompatibility.where(release_id: release.id, principal_code: "0908010028", principal_instrument_code: "06",
                                              secondary_code: "0202080250", secondary_instrument_code: "07")
                                       .pluck(:compatibility_type)).to contain_exactly("1", "5")
  end
end
