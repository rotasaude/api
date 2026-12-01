require "rails_helper"

# Módulo 26b, Task 7 (Q2, Q9, Q10; pré-voo A-c6, A-n3): a planilha da FPO.
# Leitura no molde do 27b (UTF-8 com BOM aceito, `;`, CRLF ou LF, aspas RFC
# 4180; cabeçalho exato de 9 colunas com `complemento_unitario`) e a conferência
# linha a linha: prestador da cidade pelo CNES (o `own` pelo CNES da unidade;
# só own, contracted e consortium), nível, código (tamanho do nível e, quando há
# SIGTAP na competência da linha ou antes dela, presente na release), financiamento,
# programa FAEC de config/regulation/faec_programs.yml, quantidade, valor
# `1234,56` e linha repetida.
RSpec.describe Regulation::FpoCsv, type: :model do
  let(:dir) { Rails.root.join("spec/fixtures/regulation") }
  let(:header) { "competencia;cnes;nivel;codigo;financiamento;programa_faec;quantidade;valor;complemento_unitario" }
  let(:base) { "202612;2384299;procedure;0407030026;mac;;10;1000,00;" }

  let!(:sigtap) { apac_sigtap! }
  let!(:contracted) { external_provider!(cnes: "2384299") }
  let!(:own) { own_provider!(create_unit("Hospital Municipal FPO", cnes: "0765432")) }

  def read_fixture(name) = described_class.read(File.binread(dir.join(name)))
  def check_text(text) = described_class.check(described_class.read(text).payload.fetch(:rows))
  def check_line(line) = check_text("#{header}\n#{line}\n").first
  def codes(line) = check_line(line).fetch("error_codes")

  # Troca a coluna `index` (0..8) da linha válida.
  def with(index, value)
    fields = base.split(";", -1)
    fields[index] = value
    fields.join(";")
  end

  it "o `fpo_excel.csv` (BOM, CRLF, aspas, rótulos em português, zeros à esquerda perdidos, 1.234,56) dá as linhas do `fpo_ok.csv`" do
    ok = read_fixture("fpo_ok.csv")
    excel = read_fixture("fpo_excel.csv")
    expect([ ok, excel ]).to all(be_ok)
    checked = described_class.check(ok.payload.fetch(:rows))
    expect(described_class.check(excel.payload.fetch(:rows))).to eq(checked)
    expect(checked).to eq([
      { "line" => 2, "status" => "valid", "error_codes" => [], "competence" => "202612", "cnes" => "2384299",
        "care_provider_id" => contracted.id, "level" => "procedure", "code" => "0305010107", "financing" => "faec",
        "faec_program" => "040017", "quantity" => 10, "amount_cents" => 251_570, "complement_cents_per_unit" => 0 },
      { "line" => 3, "status" => "valid", "error_codes" => [], "competence" => "202612", "cnes" => "2384299",
        "care_provider_id" => contracted.id, "level" => "subgroup", "code" => "0407", "financing" => "mac",
        "faec_program" => nil, "quantity" => 5, "amount_cents" => 350_000, "complement_cents_per_unit" => 15_025 },
      { "line" => 4, "status" => "valid", "error_codes" => [], "competence" => "202612", "cnes" => "0765432",
        "care_provider_id" => own.id, "level" => "group", "code" => "04", "financing" => "credits",
        "faec_program" => nil, "quantity" => 0, "amount_cents" => 123_456, "complement_cents_per_unit" => 0 },
      { "line" => 5, "status" => "valid", "error_codes" => [], "competence" => "202612", "cnes" => "0765432",
        "care_provider_id" => own.id, "level" => "organization_form", "code" => "040703", "financing" => "mac",
        "faec_program" => nil, "quantity" => 3, "amount_cents" => 50, "complement_cents_per_unit" => 0 }
    ])
  end

  it "o relatório: válidas, com erro, erros por código e totais por prestador (só das válidas)" do
    rows = check_text("#{header}\n#{base}\n#{with(1, '9999999')}\n202612;2384299;procedure;0407030026;sus;;-1;10,00;\n" \
                      "202612;0765432;group;04;credits;;1;10,00;\n")
    expect(described_class.report(rows)).to eq(
      "rows_valid" => 2, "rows_error" => 2,
      "errors_by_code" => { "provider_not_found" => 1, "invalid_financing" => 1, "invalid_quantity" => 1 },
      "totals_by_provider" => [ { "care_provider_id" => contracted.id, "lines" => 1, "amount_cents" => 100_000 },
                                { "care_provider_id" => own.id, "lines" => 1, "amount_cents" => 1_000 } ].sort_by { |t| t["care_provider_id"] }
    )
  end

  it "a linha válida de base não tem erro" do
    expect(check_line(base)).to include("status" => "valid", "error_codes" => [], "care_provider_id" => contracted.id)
  end

  it "provider_not_found: CNES sem prestador, prestador ppi, prestador inativo ou CNES vazio" do
    external_provider!(kind: "ppi", cnes: "1111111")
    external_provider!(cnes: "2222222").update!(active: false)
    %w[9999999 1111111 2222222].push("").each do |cnes|
      row = check_line(with(1, cnes))
      expect([ cnes, row["error_codes"], row["care_provider_id"], row["status"] ]).to eq([ cnes, %w[provider_not_found], nil, "error" ])
    end
  end

  it "o prestador `own` vale pelo CNES da unidade, não pela coluna do prestador" do
    expect(check_line(with(1, "0765432"))["care_provider_id"]).to eq(own.id)
  end

  it "invalid_level" do
    [ "forma_x", "", "nivel" ].each { |level| expect(codes(with(2, level))).to eq(%w[invalid_level]) }
  end

  it "invalid_code: tamanho do nível, letra ou fora da SIGTAP da competência" do
    expect(codes(with(3, "0399999999"))).to eq(%w[invalid_code])
    expect(codes(with(3, "04070300261"))).to eq(%w[invalid_code])
    expect(codes(with(3, "04O7030026"))).to eq(%w[invalid_code])
    expect(codes(with(3, ""))).to eq(%w[invalid_code])
    expect(codes(with(2, "subgroup").then { |l| l.sub("0407030026", "04070") })).to eq(%w[invalid_code])
    expect(codes(with(2, "group").then { |l| l.sub("0407030026", "99") })).to eq(%w[invalid_code])
  end

  it "invalid_financing" do
    %w[other sus].push("").each { |financing| expect(codes(with(4, financing))).to eq(%w[invalid_financing]) }
  end

  it "invalid_faec_program: FAEC sem programa ou com programa fora da lista; MAC com programa" do
    faec = "202612;2384299;procedure;0305010107;faec;%s;1;10,00;"
    expect(codes(format(faec, ""))).to eq(%w[invalid_faec_program])
    expect(codes(format(faec, "999999"))).to eq(%w[invalid_faec_program])
    expect(codes(format(faec, "040017"))).to eq([])
    expect(codes(with(5, "040017"))).to eq(%w[invalid_faec_program])
  end

  it "faec_not_procedure: linha FAEC por subgrupo, forma ou grupo" do
    expect(codes("202612;2384299;subgroup;0305;faec;040017;1;10,00;")).to eq(%w[faec_not_procedure])
    expect(codes("202612;2384299;group;03;faec;040017;1;10,00;")).to eq(%w[faec_not_procedure])
  end

  it "invalid_quantity: negativa, fracionária, vazia ou texto" do
    [ "-1", "1,5", "", "dez" ].each { |quantity| expect(codes(with(6, quantity))).to eq(%w[invalid_quantity]) }
  end

  it "invalid_amount: valor vazio, com ponto decimal, negativo ou texto; complemento inválido" do
    [ "", "12.34", "-5,00", "mil" ].each { |amount| expect(codes(with(7, amount))).to eq(%w[invalid_amount]) }
    expect(codes(with(8, "x"))).to eq(%w[invalid_amount])
    expect(check_line(with(8, "0,1"))["complement_cents_per_unit"]).to eq(10)
  end

  it "duplicate_line: a mesma competência, prestador, nível, código, financiamento e programa repetidos (a segunda)" do
    rows = check_text("#{header}\n#{base}\n#{with(6, '99')}\n#{with(4, 'credits')}\n")
    expect(rows.map { |row| row["error_codes"] }).to eq([ [], %w[duplicate_line], [] ])
  end

  it "competência fora de AAAAMM → invalid_competence" do
    [ "202613", "2026-12", "" ].each { |competence| expect(codes(with(0, competence))).to eq(%w[invalid_competence]) }
  end

  it "só a release do mês anterior → usa a anterior (A-c6); sem release nenhuma, só formato e tamanho" do
    next_month = Time.zone.today.next_month.strftime("%Y%m")
    expect(TerminologyRelease.where(kind: "sigtap", version: next_month)).not_to exist
    expect(codes(with(0, next_month))).to eq([])
    expect(codes(with(0, next_month).sub("0407030026", "0399999999"))).to eq(%w[invalid_code])
    expect(codes(with(0, "199901").sub("0407030026", "0399999999"))).to eq([])
    expect(codes(with(0, "199901").sub("0407030026", "03999999X9"))).to eq(%w[invalid_code])
  end

  it "vários erros na mesma linha saem na ordem das colunas" do
    expect(codes("202613;9999999;procedure;0407030026;sus;;-1;x;")).to eq(%w[invalid_competence provider_not_found invalid_financing
                                                                             invalid_quantity invalid_amount])
  end

  describe ".read" do
    it "cabeçalho de 8 colunas (sem complemento_unitario) → invalid_file" do
      old = "competencia;cnes;nivel;codigo;financiamento;programa_faec;quantidade;valor\n202612;2384299;procedure;0407030026;mac;;1;1,00\n"
      result = described_class.read(old)
      expect([ result.reason, result.details ]).to eq([ :invalid_file, { path: "file_base64" } ])
    end

    it "Latin-1, só o cabeçalho ou acima de 5 MB → recusa o arquivo inteiro" do
      expect(described_class.read("#{header}\n202612;2384299;Cr\xE9ditos;0407030026;mac;;1;1,00;\n".b).reason).to eq(:invalid_file)
      expect(described_class.read("#{header}\n").reason).to eq(:invalid_file)
      expect(described_class.read("#{header}\n#{base}\n" + ("x" * (5 * 1024 * 1024)))).to have_attributes(reason: :file_too_large)
    end
  end
end
