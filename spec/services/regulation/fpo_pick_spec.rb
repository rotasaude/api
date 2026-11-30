require "rails_helper"

# Módulo 26b, Task 7 (Valor 8; Q9; pré-voo A-n10): a linha da FPO que vale para
# um procedimento é a de nível mais específico (procedimento → forma de
# organização → subgrupo → grupo) com a mesma competência, prestador,
# financiamento e programa FAEC; o valor da reserva é (SA + SH + SP + o
# complemento por unidade da linha) × quantidade.
RSpec.describe Regulation::FpoPick, type: :model do
  let(:admin) { regulation_admin! }
  let(:provider) { external_provider! }
  let(:competence) { "202612" }

  def line!(level:, code:, financing: "mac", faec_program: nil, on: competence, of: provider, complement: 0)
    FpoLine.create!(competence: on, care_provider: of, level: level, code: code, financing: financing, faec_program: faec_program,
                    quantity: 10, amount_cents: 100_000, complement_cents_per_unit: complement,
                    created_by_user: admin, updated_by_user: admin)
  end

  def pick(code: "0407030026", financing: "mac", faec_program: nil, on: competence, of: provider)
    described_class.call(competence: on, provider: of, code: code, financing: financing, faec_program: faec_program)
  end

  it "com linhas de grupo `04`, subgrupo `0407` e procedimento, o procedimento ganha" do
    line!(level: "group", code: "04")
    line!(level: "subgroup", code: "0407")
    procedure = line!(level: "procedure", code: "0407030026")
    line!(level: "procedure", code: "0407030034")
    expect(pick).to eq(procedure)
  end

  it "sem a do procedimento, o subgrupo (e sem o subgrupo, a forma; sem a forma, o grupo)" do
    group = line!(level: "group", code: "04")
    subgroup = line!(level: "subgroup", code: "0407")
    line!(level: "subgroup", code: "0408")
    expect(pick).to eq(subgroup)
    form = line!(level: "organization_form", code: "040703")
    expect(pick).to eq(form)
    expect(pick(code: "0409050083")).to eq(group)
    expect(pick(code: "0301010072")).to be_nil
  end

  it "financiamento diferente não serve" do
    line!(level: "procedure", code: "0407030026", financing: "credits")
    expect(pick).to be_nil
    expect(pick(financing: "credits")).to be_present
  end

  it "FAEC com programa diferente não serve" do
    faec = line!(level: "procedure", code: "0305010107", financing: "faec", faec_program: "040017")
    expect(pick(code: "0305010107", financing: "faec", faec_program: "040086")).to be_nil
    expect(pick(code: "0305010107", financing: "faec", faec_program: nil)).to be_nil
    expect(pick(code: "0305010107", financing: "faec", faec_program: "040017")).to eq(faec)
  end

  it "outra competência não serve; outro prestador também não" do
    line!(level: "procedure", code: "0407030026", on: "202701")
    line!(level: "procedure", code: "0407030026", of: external_provider!)
    expect(pick).to be_nil
  end

  it "o valor da reserva soma o `complement_cents_per_unit` da linha" do
    line = line!(level: "procedure", code: "0409050083", complement: 1_000)
    procedure = SigtapProcedure.new(code: "0409050083", amount_sa_cents: 21_912, amount_sh_cents: 9_772, amount_sp_cents: 12_140)
    expect(described_class.cents(line: line, procedure: procedure, quantity: 3)).to eq((21_912 + 9_772 + 12_140 + 1_000) * 3)
  end

  it "valor SIGTAP nulo conta 0 (sobra o complemento); sem complemento, só o SIGTAP" do
    with_complement = line!(level: "procedure", code: "0409050083", complement: 250)
    blank = SigtapProcedure.new(code: "0409050083")
    expect(described_class.cents(line: with_complement, procedure: blank, quantity: 2)).to eq(500)
    plain = line!(level: "group", code: "04")
    sa_only = SigtapProcedure.new(code: "0409050083", amount_sa_cents: 1_000)
    expect(described_class.cents(line: plain, procedure: sa_only, quantity: 4)).to eq(4_000)
  end

  # Task 7 (minor adiado), consumido pela Task 8: o procedimento fora da release
  # da competência (nil) conta 0 — a reserva é só o complemento da linha.
  it "procedimento ausente (nil) conta 0: sobra o complemento × quantidade" do
    line = line!(level: "group", code: "04", complement: 300)
    expect(described_class.cents(line: line, procedure: nil, quantity: 3)).to eq(900)
    expect(described_class.cents(line: line!(level: "subgroup", code: "0407"), procedure: nil, quantity: 5)).to eq(0)
  end
end
