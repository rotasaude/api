require "rails_helper"
require "csv"

# Módulo 26b, Task 12 (contrato §7; Q23, Q31; pré-voo B8, N-n9): o arquivo da
# remessa APAC no layout do SIA (apac_layout_<LAYOUT_VERSION>.csv, cópia do
# vendor). O arquivo gerado é lido de volta pelas posições da tabela oficial:
# cada campo na posição, no tamanho e no tipo (numérico com zeros à esquerda,
# alfanumérico com espaços), e cada campo de um corpo (14), de um procedimento
# (13), do cabeçalho (01) e da parte variável (06) com o valor esperado.
RSpec.describe Regulation::ApacFile, type: :model do
  # Os desvios do PDF, escolhas documentadas no Regulation::ApacFile.
  # 06 apa_fim: o PDF o põe em 030–031 sobre apa_dtiden (030–037).
  def position_fixes = { [ "06", "apa_fim" ] => [ 38, 2 ] }
  # Nome e CID que o PDF marca NUM saem como texto.
  def as_text = [ [ "14", "apa_nomediretor" ], [ "06", "apa_cidpri" ], [ "06", "apa_cidsec" ] ]
  # Obrigatórios que podem sair em branco: preenchimento opcional no PDF
  # ("Opcional", "OPCIONAL até a publicação de portaria", "somente se raça 05",
  # "apenas laudo de medicamentos", "quando o principal for 0901 com 055").
  def blank_allowed = [ [ "14", "APA_etnia" ], [ "14", "apa_cdlogr" ], [ "14", "apa_cnsexec" ], [ "13", "pap_CIDP" ], [ "06", "apa_dtiden" ] ]

  def layout
    @layout ||= CSV.read(Rails.root.join("spec/fixtures/regulation/apac_layout_#{described_class::LAYOUT_VERSION}.csv"), headers: true)
  end

  # [[campo, início, tamanho, tipo, obrigatório]] do registro, com os desvios.
  def fields(record)
    layout.select { |row| row["registro"] == record }.map do |row|
      start, size = position_fixes.fetch([ record, row["campo"] ], [ row["inicio"].to_i, row["tamanho"].to_i ])
      type = as_text.include?([ record, row["campo"] ]) ? "CHAR" : row["tipo"]
      [ row["campo"], start, size, type, row["obrigatoriedade"] == "SIM" ]
    end
  end

  # { campo => texto } lido pelas posições; confere tipo e tamanho de cada um.
  def parse(record, line)
    expect(line.length).to eq(described_class::LENGTHS.fetch(record)), "registro #{record}"
    specs = fields(record)
    expect(specs.last.then { |_, start, size| start + size - 1 }).to eq(line.length)
    specs.to_h do |name, start, size, type, required|
      value = line[start - 1, size]
      expect(value.length).to eq(size), name
      blank = value.strip.empty?
      if name.end_with?("fim", "FIM")
        expect(value).to eq("\r\n")
      elsif blank
        expect(!required || blank_allowed.include?([ record, name ])).to be(true), "#{record} #{name} em branco"
      elsif type == "NUM"
        expect(value).to match(/\A\d{#{size}}\z/), "#{record} #{name}: numérico com zeros à esquerda"
      else
        expect(value).to match(/\A[ -~]{#{size}}\z/), "#{record} #{name}: ASCII"
        expect(value).not_to start_with(" "), "#{record} #{name}: alfanumérico alinhado à esquerda"
      end
      [ name, value ]
    end
  end

  let(:header) do
    described_class::Header.new(competence: "202611", origin_name: "Secretaria Municipal de Saúde", origin_acronym: "SMS",
                                origin_cnpj: "11222333000181", destination_body: "Secretaria Municipal de Saude", management: "M",
                                generated_on: Date.new(2026, 12, 2))
  end

  def apac(**over)
    described_class::Apac.new(**{
      competence: "202611", number: "4126700000016", uf: "41", cnes: "1234567", processed_on: Date.new(2026, 12, 2),
      valid_from: Date.new(2026, 11, 1), valid_until: Date.new(2026, 12, 31), care_type: "00", apac_type: "3",
      name: "João D'Ávila Conceição", mother_name: "Maria Conceição", street: "Rua XV de Novembro", address_number: "1200",
      complement: "Apto 3", zip: "80010000", municipality: "4106902", birth_date: Date.new(1960, 3, 4), sex: "M",
      requester_name: "Dra. Ana Lúcia", principal: "0901010014", exit_reason: "12", exit_on: Date.new(2026, 11, 20),
      authorizer_name: "Dr. Regulador", cns: "898001160660761", requester_cns: "700000000000005", authorizer_cns: "700000000000013",
      requester_cnes: "7654321", requested_on: Date.new(2026, 11, 3), authorized_on: Date.new(2026, 11, 5), issuer: "M410690001",
      character: "01", race_color: "03", responsible_name: "João D'Ávila Conceição", nationality: "010", ethnicity: nil,
      district: "Centro", phone: "41999998888", executor_cns: "700000000000021", cpf: "52998224725", budget_source: nil,
      cid_principal: "C50.9", cid_secondary: "N63",
      procedures: [ described_class::Procedure.new(code: "0901010014", cbo: "225125", quantity: 1, value_cents: 23_000),
                    described_class::Procedure.new(code: "0301010072", cbo: "225125", quantity: 1, value_cents: 0),
                    described_class::Procedure.new(code: "0204030030", cbo: "223505", quantity: 2, value_cents: 0) ]
    }.merge(over))
  end

  def lines(built) = built.bytes.scan(/[^\r\n]*\r\n/)

  it "cada campo do apac_layout sai na posição, no tamanho e no tipo; o corpo, um procedimento, o cabeçalho e o 06 campo a campo" do
    built = described_class.build(header: header, apacs: [ apac ])
    rows = lines(built)
    expect(rows.map { |row| row[0, 2] }).to eq(%w[01 14 13 13 13 06])
    expect(built.bytes.encoding).to eq(Encoding::BINARY)
    expect(built.bytes).to match(/\A[ -~\r\n]*\z/)

    control = (4_126_700_000_016 + 901_010_014 + 1 + 301_010_072 + 1 + 204_030_030 + 2) % 1111 + 1111
    expect(built).to have_attributes(apacs: 1, control: control, amount_cents: 23_000)
    expect(parse("01", rows[0])).to eq(
      "cbc-hdr" => "#APAC", "cbc-cmp" => "202611", "cbc-lin" => "000001", "cbc-smt-vrf" => control.to_s,
      "cbc-rsp" => "SECRETARIA MUNICIPAL DE SAUDE".ljust(30), "cbc-sgl" => "SMS   ", "cbc-cgccpf" => "11222333000181",
      "cbc-dst" => "SECRETARIA MUNICIPAL DE SAUDE".ljust(40), "cbc-dst-in" => "M", "cbc-dtger" => "20261202",
      "cbc_versao" => "ROTASAUDE".ljust(15), "cbc-fim" => "\r\n"
    )
    # O primeiro cbc-hdr (01) e o segundo (#APAC) têm o mesmo nome no PDF: o hash guarda o último.
    expect(rows[0][0, 7]).to eq("01#APAC")

    expect(parse("14", rows[1])).to eq(
      "apa_corpo" => "14", "apa_cmp" => "202611", "apa_num" => "4126700000016", "apa_coduf" => "41", "apa_codcnes" => "1234567",
      "apa_pr" => "20261202", "apa_dtiinval" => "20261101", "apa_dtfimval" => "20261231", "apa_tipate" => "00", "apa_tipapac" => "3",
      "apa_nomepcnte" => "JOAO D AVILA CONCEICAO".ljust(30), "apa_nomemae" => "MARIA CONCEICAO".ljust(30),
      "apa_logpcnte" => "RUA XV DE NOVEMBRO".ljust(30), "apa_numpcnte" => "1200 ", "apa_cplpcnte" => "APTO 3".ljust(10),
      "apa_ceppcnte" => "80010000", "apa_munpcnte" => "4106902", "apa_datanascim" => "19600304", "apa_sexopcnte" => "M",
      # seq 20 e 37 têm o mesmo nome (apa_nomeresp) no PDF: o hash guarda o 37 (responsável pelo paciente).
      "apa_nomeresp" => "JOAO D AVILA CONCEICAO".ljust(30), "apa_codprinc" => "0901010014", "apa_motsaida" => "12",
      "apa_dtobitoalta" => "20261120", "apa_nomediretor" => "DR REGULADOR".ljust(30), "apa_cnspct" => "898001160660761",
      "apa_cnsres" => "700000000000005", "apa_cnsdir" => "700000000000013", "apa_cidca" => "    ", "apa_npront" => " " * 10,
      "apa_codsol" => "7654321", "apa_datsol" => "20261103", "apa_dataut" => "20261105", "apa_codemis" => "M410690001",
      "apa_carate" => "01", "apa_apacant" => " " * 13, "apa_raca" => "03", "apa_nascpcnte" => "010", "APA_etnia" => "    ",
      "apa_cdlogr" => "   ", "apa_bairro" => "CENTRO".ljust(30), "apa_dddtelcontato" => "41", "apa_telcontato" => "999998888",
      "apa_email" => " " * 40, "apa_cnsexec" => "700000000000021", "apa_cpfpcnte" => "52998224725", "apa_ine" => " " * 10,
      "apa_strua" => " ", "apa_fntorca" => "  ", "apa_emenpar" => " ", "apa_semcpf" => "N", "apa_fim" => "\r\n"
    )
    expect(rows[1][186, 30]).to eq("DRA ANA LUCIA".ljust(30)) # seq 20, nome do médico responsável (o solicitante)

    expect(parse("13", rows[4])).to eq(
      "pap_corpo" => "13", "pap_cmp" => "202611", "pap_num" => "4126700000016", "pap_codproc" => "0204030030", "pap_cbo" => "223505",
      "pap_qtdprod" => "0000002", "pap_CGC" => " " * 14, "pap_NF" => " " * 6, "pap_CIDP" => "    ", "pap_CIDS" => "    ",
      "pap_SRV" => "   ", "pap_CLF" => "   ", "pap_equipe_Seq" => " " * 8, "pap_equipe_Area" => "    ", "pap_cnes_terc" => " " * 7,
      "pap_FIM" => "\r\n"
    )
    rows[2..3].each { |row| parse("13", row) }
    expect(parse("06", rows[5])).to eq(
      "apa_varia" => "06", "apa_cmp" => "202611", "apa_num" => "4126700000016", "apa_cidpri" => "C509", "apa_cidsec" => "N63 ",
      "apa_dtiden" => " " * 8, "apa_fim" => "\r\n"
    )
  end

  it "linha com o tamanho total do layout: 139, 539, 99 e 39 com CR+LF; duas APAC na ordem do número" do
    second = apac(number: "4126700000024", cpf: nil, budget_source: "02", race_color: "05", ethnicity: "0012", phone: nil,
                  exit_on: nil, cid_secondary: nil)
    built = described_class.build(header: header, apacs: [ second, apac ])
    rows = lines(built)
    expect(rows.join).to eq(built.bytes)
    expect(rows.map { |row| [ row[0, 2], row.length ] }.uniq).to contain_exactly([ "01", 139 ], [ "14", 539 ], [ "13", 99 ], [ "06", 39 ])
    expect(rows.select { |row| row.start_with?("14") }.map { |row| row[8, 13] }).to eq(%w[4126700000016 4126700000024])
    expect(rows[0][13, 6]).to eq("000002")
    body = parse("14", rows.select { |row| row.start_with?("14") }.last)
    expect(body).to include("apa_cpfpcnte" => " " * 11, "apa_semcpf" => "S", "apa_fntorca" => "02", "apa_raca" => "05",
                            "APA_etnia" => "0012", "apa_dddtelcontato" => "  ", "apa_telcontato" => " " * 9, "apa_dtobitoalta" => " " * 8)
    expect(parse("06", rows.last)).to include("apa_cidsec" => "    ")
  end

  it "texto com acento vira o que o layout aceita (maiúsculas ASCII; endereço com dígitos)" do
    built = described_class.build(header: header, apacs: [ apac(name: "Ãngela Müller-Śilva", street: "Av. 7 de Setembro, 12",
                                                                district: "São Brás") ])
    body = parse("14", lines(built)[1])
    expect(body).to include("apa_nomepcnte" => "ANGELA MULLER SILVA".ljust(30), "apa_logpcnte" => "AV 7 DE SETEMBRO 12".ljust(30),
                            "apa_bairro" => "SAO BRAS".ljust(30))
  end

  it "valor só fora do arquivo: amount_cents soma os registros (o secundário da OCI chega zerado)" do
    built = described_class.build(header: header, apacs: [ apac ])
    expect(built.amount_cents).to eq(23_000)
    expect(built.bytes).not_to include("23000")
  end

  # Fix round 1 (Q46): apa_cnspct, apa_cnsres e apa_cnsdir são obrigatórios; a
  # APAC sem eles (ou a OCI só com o principal, sem o CBO do executante) não se
  # escreve — writable? é a rede de segurança que a deixa em `skipped`.
  it "paciente sem CNS ou OCI só com o principal (sem CBO) → writable? false; build levanta sem o valor" do
    expect(described_class.writable?(apac)).to be(true)
    [ apac(cns: nil), apac(requester_cns: nil), apac(authorizer_cns: nil), apac(birth_date: nil),
      apac(procedures: [ described_class::Procedure.new(code: "0901010014", cbo: nil, quantity: 1, value_cents: 23_000) ]) ].each do |broken|
      expect(described_class.writable?(broken)).to be(false)
    end
    expect { described_class.build(header: header, apacs: [ apac(cns: nil) ]) }
      .to raise_error(ArgumentError, "campo numérico fora do layout (15 posições)")
    principal_only = apac(procedures: [ described_class::Procedure.new(code: "0901010014", cbo: "225125", quantity: 1, value_cents: 23_000) ])
    rows = lines(described_class.build(header: header, apacs: [ principal_only ]))
    expect(rows.map { |row| row[0, 2] }).to eq(%w[01 14 13 06])
    parse("13", rows[2])
  end

  it "campo fora do layout levanta sem citar o valor; inspect sem dado pessoal" do
    expect { described_class.build(header: header, apacs: [ apac(cns: "12345678901234567") ]) }
      .to raise_error(ArgumentError, "campo numérico fora do layout (15 posições)")
    expect { described_class.build(header: header, apacs: [ apac(cid_principal: "XX") ]) }.to raise_error(ArgumentError) { |e|
      expect(e.message).not_to include("XX")
    }
    built = described_class.build(header: header, apacs: [ apac ])
    [ apac.inspect, apac.to_s, built.inspect, apac.pretty_inspect ].each do |text|
      expect(text).not_to match(/JOAO|João|52998224725|898001160660761|C50/)
    end
  end
end
