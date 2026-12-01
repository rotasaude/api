# A planilha da FPO (módulo 26b; Q2, Q10; pré-voo A-c6, A-n3, B3).
#
# `read`: a leitura do 27b (OpeningImports::Reader: UTF-8 com BOM aceito, `;`,
# CRLF ou LF, aspas RFC 4180, linha em branco ignorada, até 5 MB e 20.000
# linhas) com o cabeçalho exato HEADER (9 colunas, com `complemento_unitario`).
#
# `check`: a conferência linha a linha, sem gravar nada. Cada linha vira um
# Hash de chaves texto (vai para `fpo_imports.rows`), com os valores
# normalizados quando válidos (o texto cru, até 40 caracteres, quando não):
#   - `cnes` → `care_provider_id` (o `own` pelo CNES da unidade; ativo e de
#     CEILING_PROVIDER_KINDS), senão `provider_not_found`;
#   - `nivel`: `procedure|organization_form|subgroup|group` ou os rótulos
#     `procedimento`, `forma`/`forma_organizacao`/`forma_de_organizacao`,
#     `subgrupo`, `grupo` (sem caixa nem acento);
#   - `financiamento`: `mac`, `faec`, `credits` ou `creditos`/`créditos`;
#   - `codigo` (pontos, traços, barras e espaços tirados), `cnes` e
#     `programa_faec` só de dígitos ganham os zeros à esquerda que o Excel
#     tira (até o tamanho do nível, 7 e 6);
#   - `quantidade` inteira ≥ 0; `valor` `1234,56` ou `1.234,56` (obrigatório);
#     `complemento_unitario` no mesmo formato, vazio = 0;
#   - competência fora de `AAAAMM` → `invalid_competence`;
#   - a mesma (competência, prestador, nível, código, financiamento, programa)
#     de uma linha anterior → `duplicate_line`.
module Regulation
  module FpoCsv
    HEADER = %w[competencia cnes nivel codigo financiamento programa_faec quantidade valor complemento_unitario].freeze
    LEVELS = { "procedure" => "procedure", "procedimento" => "procedure",
               "organization_form" => "organization_form", "forma" => "organization_form",
               "forma_organizacao" => "organization_form", "forma_de_organizacao" => "organization_form",
               "subgroup" => "subgroup", "subgrupo" => "subgroup", "group" => "group", "grupo" => "group" }.freeze
    FINANCINGS = { "mac" => "mac", "faec" => "faec", "credits" => "credits", "creditos" => "credits" }.freeze
    MONEY = /\A(\d{1,3}(?:\.\d{3})+|\d+)(?:,(\d{1,2}))?\z/
    CODE_NOISE = /[.\-\/\s]/
    RAW_MAX = 40
    ROW_KEYS = %w[competence cnes care_provider_id level code financing faec_program quantity amount_cents
                  complement_cents_per_unit].freeze
    KEY_ERRORS = %w[invalid_competence provider_not_found invalid_level invalid_code invalid_financing invalid_faec_program
                    faec_not_procedure].freeze

    module_function

    # -> Result.ok(rows:) | fail(:invalid_file | :file_too_large, details: { path: "file_base64" })
    def read(bytes) = OpeningImports::Reader.call(bytes, header: HEADER)

    # rows: as de `read`. -> [Hash] (chaves texto), na ordem da planilha.
    def check(rows)
      providers = providers_by_cnes
      codes = FpoRules::Codes.new
      seen = Set.new
      rows.map do |row|
        checked = check_row(row, providers, codes)
        key = checked.values_at("competence", "care_provider_id", "level", "code", "financing", "faec_program")
        checked["error_codes"] << "duplicate_line" if (checked["error_codes"] & KEY_ERRORS).empty? && !seen.add?(key)
        checked.merge("status" => checked["error_codes"].empty? ? "valid" : "error")
               .slice("line", "status", "error_codes", *ROW_KEYS)
      end
    end

    # checked: as linhas de `check`. Os totais são só das linhas válidas.
    def report(checked)
      valid = checked.select { |row| row["status"] == "valid" }
      totals = valid.group_by { |row| row["care_provider_id"] }.sort_by(&:first).map do |provider_id, lines|
        { "care_provider_id" => provider_id, "lines" => lines.size, "amount_cents" => lines.sum { |row| row["amount_cents"] } }
      end
      { "rows_valid" => valid.size, "rows_error" => checked.size - valid.size,
        "errors_by_code" => checked.flat_map { |row| row["error_codes"] }.tally, "totals_by_provider" => totals }
    end

    def check_row(row, providers, codes)
      errors = []
      competence = row[:competencia]
      cnes = pad(row[:cnes], 7)
      provider_id = providers[cnes]
      level = LEVELS[label(row[:nivel])]
      code = level ? pad(row[:codigo]&.gsub(CODE_NOISE, ""), ApacCatalog::FPO_LEVELS.fetch(level)) : row[:codigo]
      financing = FINANCINGS[label(row[:financiamento])]
      program = pad(row[:programa_faec], 6)
      quantity = row[:quantidade]&.match?(FpoRules::DIGITS) ? Integer(row[:quantidade], 10) : nil
      amount = money(row[:valor])
      complement = row[:complemento_unitario].nil? ? 0 : money(row[:complemento_unitario])

      rules = FpoRules.errors(competence: competence, level: level, code: code, financing: financing, faec_program: program, codes: codes)
      errors << "invalid_competence" if rules.delete("invalid_competence")
      errors << "provider_not_found" unless provider_id
      errors.concat(rules)
      errors << "invalid_quantity" unless FpoRules.quantity?(quantity)
      errors << "invalid_amount" unless FpoRules.cents?(amount) && FpoRules.cents?(complement)

      { "line" => row[:line], "error_codes" => errors, "competence" => raw(competence), "cnes" => raw(cnes),
        "care_provider_id" => provider_id, "level" => level || raw(row[:nivel]), "code" => raw(code),
        "financing" => financing || raw(row[:financiamento]), "faec_program" => raw(program),
        "quantity" => FpoRules.quantity?(quantity) ? quantity : nil, "amount_cents" => FpoRules.cents?(amount) ? amount : nil,
        "complement_cents_per_unit" => FpoRules.cents?(complement) ? complement : nil }
    end

    # CNES → id do prestador do teto (o `own` pelo CNES da unidade, lido agora).
    def providers_by_cnes
      scope = CareProvider.where(active: true, kind: ApacCatalog::CEILING_PROVIDER_KINDS)
      external = scope.where.not(kind: "own").where.not(cnes: nil).pluck(:cnes, :id)
      own = scope.where(kind: "own").joins(:health_unit).where.not(health_units: { cnes: nil }).pluck("health_units.cnes", :id)
      external.to_h.merge(own.to_h)
    end

    # "1.234,56" → 123456; nil fora do formato.
    def money(text)
      match = text.is_a?(String) ? MONEY.match(text) : nil
      return nil unless match

      (match[1].delete(".").to_i * 100) + match[2].to_s.ljust(2, "0").to_i
    end

    def label(text) = text && I18n.transliterate(text.downcase).tr(" -", "__")
    def pad(text, size) = text&.match?(FpoRules::DIGITS) && text.length < size ? text.rjust(size, "0") : text
    def raw(text) = text&.slice(0, RAW_MAX)

    private_class_method :check_row, :providers_by_cnes, :money, :label, :pad, :raw
  end
end
