require "rails_helper"

# Módulo 27 insumos, Task 16 (D14; Q12): a leitura da planilha dos pacientes
# atuais dos programas. A mesma leitura do saldo inicial do 27b
# (OpeningImports::Reader), com o cabeçalho D14 e os tetos desta planilha:
# 2 MB decodificados e 5.000 linhas (`file_too_large`). Os fixtures são
# fictícios: CPF e CNS válidos pelo dígito, sem pessoa real.
RSpec.describe SupplyEnrollmentImports::Reader, type: :service do
  let(:dir) { Rails.root.join("spec/fixtures/supply_enrollment_imports") }
  let(:header) { "programa;cpf;cns;cid10;tipo_insulina;aplicacoes_dia;medicoes_dia;tipo_estoma;validade;cnes_unidade" }
  let(:line) { "diabetes;41300090103;;E11;nph;2;3;;2027-03-31;2384299\n" }

  def read(name) = described_class.call(File.binread(dir.join(name)))

  it "o cabeçalho é o do D14" do
    expect(described_class::HEADER.join(";")).to eq(header)
  end

  it "excel.csv (BOM, CRLF, aspas, linha vazia no fim) = as linhas do ok.csv" do
    ok = read("ok.csv")
    excel = read("excel.csv")

    expect(ok).to be_ok
    expect(excel).to be_ok
    expect(excel.payload[:rows]).to eq(ok.payload[:rows])
    expect(ok.payload[:rows].map { |row| row.slice(:line, :programa, :cns, :cid10, :tipo_estoma) })
      .to eq([ { line: 2, programa: "diabetes", cns: nil, cid10: "E11", tipo_estoma: nil },
               { line: 3, programa: "estomia", cns: "741300090100009", cid10: "Z933", tipo_estoma: "colostomia" },
               { line: 4, programa: "diabetes", cns: "741300090200003", cid10: "E10.9", tipo_estoma: nil } ])
    expect(ok.payload[:rows].first.keys).to eq(%i[line] + described_class::HEADER.map(&:to_sym))
  end

  it "latin1.csv → invalid_file" do
    result = read("latin1.csv")
    expect([ result.reason, result.details ]).to eq([ :invalid_file, { path: "file_base64" } ])
  end

  it "o cabeçalho do saldo inicial (ou coluna a menos) → invalid_file" do
    expect(described_class.call("#{OpeningImports::Reader::HEADER.join(';')}\n#{line}").reason).to eq(:invalid_file)
    expect(described_class.call("#{header}\ndiabetes;41300090103;;E11\n").reason).to eq(:invalid_file)
  end

  it "2 MB + 1 → file_too_large; exatamente 2 MB passa do teto de bytes" do
    result = described_class.call("#{header}\n".ljust(described_class::MAX_BYTES + 1, "x"))
    expect([ result.reason, result.details ]).to eq([ :file_too_large, { path: "file_base64" } ])
    expect(described_class.call("#{header}\n".ljust(described_class::MAX_BYTES, "x")).reason).to eq(:invalid_file)
  end

  it "5.000 linhas passam; 5.001 → file_too_large" do
    expect(described_class.call("#{header}\n" + (line * described_class::MAX_ROWS))).to be_ok
    expect(described_class.call("#{header}\n" + (line * (described_class::MAX_ROWS + 1))).reason).to eq(:file_too_large)
  end
end
