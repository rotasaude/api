# Arquivo da remessa APAC da rede própria (módulo 26b; Task 12; contrato §7;
# Q10, Q23, Q31, Q41; pré-voo B8, N-n9): o layout de exportação do SIA/APAC-Mag
# (vendor/regulation/2026-11-30/layout_Exportacao_APAC.pdf, transcrito em
# apac_layout_2026-07-08.csv — LAYOUT_VERSION). Função pura, no molde do
# Billing::BpaFile: recebe o cabeçalho e as APAC já montadas
# (Regulation::ApacRemittance) e devolve os bytes ASCII com CR+LF.
#
# Registros (indicador nas colunas 1–2):
#   01 cabeçalho (139 com CR+LF) — cbc-smt-vrf = (Σ código + quantidade de
#      cada registro 13 + Σ número de cada APAC) mod 1111 + 1111 (OBS do PDF,
#      Portaria SAS 197/1998); cbc-lin = quantas APAC;
#   por APAC, na ordem do número: 14 corpo (539), os 13 procedimentos (99) e o
#   06 parte variável do laudo geral (CID principal e secundário).
# ESCOLHAS (gate de go-live: VERSIA/SIA real, Q19/Q23/Q31):
#   - a ordem 14 → 13 → 06 segue a do documento (corpo, procedimentos, partes
#     variáveis); o PDF não fixa a ordem;
#   - o 06 tem 39 posições: o PDF põe apa_fim em 030–031 sobre apa_dtiden
#     (030–037, só na OCI de oncologia 0901 com secundário de atributo 055, sem
#     fonte no Rota Saúde: sai em branco) — o fim vai depois do último campo;
#   - campos de nome e CID que o PDF marca NUM (apa_nomediretor, apa_cidpri,
#     apa_cidsec) saem como texto (alinhado à esquerda, espaços);
#   - apa_dtobitoalta ("AAMMDD" com tamanho 8) sai AAAAMMDD;
#   - pap_CIDP/pap_CIDS ("apenas os procedimentos de laudo de medicamentos")
#     saem em branco;
#   - campo de controle: a OBS do PDF diz "Somar o codigo de todos os
#     procedimentos + quantidade + numero da APAC" — ambíguo entre o número
#     uma vez por APAC (a leitura aqui) e uma vez por procedimento (somado a
#     cada registro 13).
# apa_cnspct, apa_cnsres e apa_cnsdir são obrigatórios: sem eles a APAC não é
# escrita (ArgumentError); quem monta (Regulation::ApacRemittance) confere
# antes e a deixa em `skipped` (Q46), e `writable?` é a rede de segurança.
# Valores (VL_SA + VL_SH + VL_SP) não vão ao arquivo: só no Built
# (`amount_cents`); o secundário de OCI tem valor zerado (Manual PMAE, atributo
# 0016). Mensagem de erro nunca cita o valor do campo; inspect sem dado pessoal.
module Regulation
  module ApacFile
    LAYOUT_VERSION = "2026-07-08".freeze
    VERSION = "ROTASAUDE".freeze
    CRLF = "\r\n".freeze
    LENGTHS = { "01" => 139, "14" => 539, "13" => 99, "06" => 39 }.freeze
    # apa_semcpf (537): "N" com CPF, "S" sem CPF/registro civil (o paciente vai pelo CNS).
    WITH_CPF = "N".freeze
    WITHOUT_CPF = "S".freeze

    Header = Data.define(:competence, :origin_name, :origin_acronym, :origin_cnpj, :destination_body, :management, :generated_on)

    # Um registro 13: código, CBO de quem fez, quantidade e o valor TOTAL do
    # registro em centavos (fora do arquivo).
    Procedure = Data.define(:code, :cbo, :quantity, :value_cents)

    Apac = Data.define(:competence, :number, :uf, :cnes, :processed_on, :valid_from, :valid_until, :care_type, :apac_type,
                       :name, :mother_name, :street, :address_number, :complement, :zip, :municipality, :birth_date, :sex,
                       :requester_name, :principal, :exit_reason, :exit_on, :authorizer_name, :cns, :requester_cns,
                       :authorizer_cns, :requester_cnes, :requested_on, :authorized_on, :issuer, :character, :race_color,
                       :responsible_name, :nationality, :ethnicity, :district, :phone, :executor_cns, :cpf, :budget_source,
                       :cid_principal, :cid_secondary, :procedures) do
      # LGPD: nunca nome, CPF, CNS, endereço nem CID em inspect/log.
      def inspect = "#<Regulation::ApacFile::Apac competence=#{competence} procedures=#{procedures.size}>"
      alias_method :to_s, :inspect
      def pretty_print(q) = q.text(inspect) # Data#pretty_print ignora o inspect
    end

    Built = Data.define(:bytes, :apacs, :control, :amount_cents) do
      # LGPD: o conteúdo do arquivo nunca aparece em inspect/log.
      def inspect = "#<Regulation::ApacFile::Built apacs=#{apacs} control=#{control} size=#{bytes.bytesize}>"
      alias_method :to_s, :inspect
      def pretty_print(q) = q.text(inspect)
    end

    module_function

    def build(header:, apacs:)
      ordered = apacs.sort_by(&:number)
      control = (ordered.sum { |a| a.number.to_i + a.procedures.sum { |p| p.code.to_i + p.quantity } }) % 1111 + 1111
      rows = [ header_row(header, ordered.size, control) ]
      ordered.each do |apac|
        rows << body_row(apac)
        apac.procedures.each { |procedure| rows << procedure_row(apac, procedure) }
        rows << laudo_row(apac)
      end
      amount = ordered.sum { |a| a.procedures.sum(&:value_cents) }
      Built.new(bytes: rows.join.encode(Encoding::US_ASCII).b, apacs: ordered.size, control: control, amount_cents: amount)
    end

    # A APAC se escreve inteira (14, 13 e 06)? Nunca levanta. -> Boolean
    def writable?(apac)
      body_row(apac)
      apac.procedures.each { |procedure| procedure_row(apac, procedure) }
      laudo_row(apac)
      true
    rescue ArgumentError, KeyError, NoMethodError
      false
    end

    def header_row(h, count, control)
      fixed("01", "01" + "#APAC" + num(h.competence, 6) + num(count, 6) + num(control, 4) + text(h.origin_name, 30) +
                  text(h.origin_acronym, 6) + num(h.origin_cnpj, 14) + text(h.destination_body, 40) + alfa(h.management, 1) +
                  date(h.generated_on) + alfa(VERSION, 15))
    end

    def body_row(a)
      fixed("14", "14" + num(a.competence, 6) + num(a.number, 13) + num(a.uf, 2) + num(a.cnes, 7) + date(a.processed_on) +
                  date(a.valid_from) + date(a.valid_until) + num(a.care_type, 2) + num(a.apac_type, 1) +
                  text(a.name, 30) + text(a.mother_name, 30) + address(a.street, 30) + address(a.address_number, 5) +
                  address(a.complement, 10) + num(a.zip, 8) + num(a.municipality, 7) + date(a.birth_date) + alfa(a.sex, 1) +
                  text(a.requester_name, 30) + num(a.principal, 10) + num(a.exit_reason, 2) + opt_date(a.exit_on) +
                  text(a.authorizer_name, 30) + num(a.cns, 15) + num(a.requester_cns, 15) + num(a.authorizer_cns, 15) +
                  blank(4) + blank(10) + opt_num(a.requester_cnes, 7) +                   # CID causas assoc., prontuário, solicitante
                  date(a.requested_on) + date(a.authorized_on) + alfa(a.issuer, 10) + num(a.character, 2) +
                  blank(13) + num(a.race_color, 2) + text(a.responsible_name, 30) + num(a.nationality, 3) + # APAC anterior
                  opt_num(a.ethnicity, 4) + blank(3) + address(a.district, 30) +          # etnia (só raça 05), tipo de logradouro
                  phone(a.phone) + blank(40) + opt_num(a.executor_cns, 15) + opt_num(a.cpf, 11) + # telefone, e-mail
                  blank(10) + blank(1) + opt_num(a.budget_source, 2) + blank(1) +         # INE, situação de rua, fonte, emenda
                  (a.cpf ? WITH_CPF : WITHOUT_CPF))
    end

    def procedure_row(a, p)
      fixed("13", "13" + num(a.competence, 6) + num(a.number, 13) + num(p.code, 10) + num(p.cbo, 6) + num(p.quantity, 7) +
                  blank(14) + blank(6) + blank(4) + blank(4) +   # CNPJ, nota fiscal, CID principal e secundário (medicamentos)
                  blank(3) + blank(3) + blank(8) + blank(4) + blank(7)) # serviço, classificação, equipe, CNES terceiro
    end

    def laudo_row(a)
      fixed("06", "06" + num(a.competence, 6) + num(a.number, 13) + cid(a.cid_principal) + cid(a.cid_secondary) + blank(8))
    end

    def num(value, size)
      digits = value.to_s
      raise ArgumentError, "campo numérico fora do layout (#{size} posições)" unless digits.match?(/\A\d{1,#{size}}\z/)

      digits.rjust(size, "0")
    end

    def opt_num(value, size) = value.blank? ? blank(size) : num(value, size)

    def alfa(value, size)
      chars = value.to_s
      raise ArgumentError, "campo alfanumérico fora do layout (#{size} posições)" if chars.length > size || !chars.match?(/\A[ -~]*\z/)

      chars.ljust(size)
    end

    # Maiúsculas ASCII, só letras e espaço (o molde do BpaFile), cortado no tamanho.
    def text(value, size) = Billing::BpaFile.plain_text(value)[0, size].ljust(size)

    # Endereço: como `text`, mas com dígitos.
    def address(value, size)
      plain = ActiveSupport::Inflector.transliterate(value.to_s, " ").upcase.gsub(/[^A-Z0-9 ]/, " ").squish
      plain[0, size].ljust(size)
    end

    # CID-10 sem ponto, 4 posições (A00 → "A00 ").
    def cid(value)
      code = value.to_s.delete(".").upcase
      return blank(4) if code.empty?
      raise ArgumentError, "CID fora do layout (4 posições)" unless code.match?(/\A[A-Z]\d{2}[0-9X]?\z/)

      code.ljust(4)
    end

    # DDD (2) + telefone (9, zeros à esquerda); sem telefone, brancos.
    def phone(digits)
      return blank(11) unless digits.to_s.match?(/\A\d{10,11}\z/)

      digits[0, 2] + num(digits[2..], 9)
    end

    def date(value) = value.strftime("%Y%m%d")
    def opt_date(value) = value ? date(value) : blank(8)
    def blank(size) = " " * size

    def fixed(kind, row)
      line = row + CRLF
      raise ArgumentError, "registro #{kind} com #{line.length} posições" unless line.length == LENGTHS.fetch(kind)

      line
    end
    private_class_method :header_row, :body_row, :procedure_row, :laudo_row, :num, :opt_num, :alfa, :text, :address, :cid, :phone,
                         :date, :opt_date, :blank, :fixed
  end
end
