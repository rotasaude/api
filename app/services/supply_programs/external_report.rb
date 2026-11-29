# Laudo externo da inscrição pela farmácia (módulo 27; contrato §3; Task 10):
# `professional_name` (3 a 120), `council` (REPORT_COUNCILS: CRM, COREN),
# `council_state` (UF maiúscula), `council_number` (só dígitos, até 10) e
# `issued_on` (AAAA-MM-DD, não futura). Chave a mais ou campo inválido →
# `invalid_request` com o path `external_report.<campo>` (nunca o valor: o
# laudo é sigiloso, cifrado na inscrição).
module SupplyPrograms
  module ExternalReport
    ROOT = "external_report".freeze
    KEYS = %w[professional_name council council_state council_number issued_on].freeze
    NAME = (3..Pharmacy::Catalog::NAME_MAX)
    DATE = /\A\d{4}-\d{2}-\d{2}\z/

    module_function

    # -> [laudo (Hash de chaves string, só se válido), [{ path:, error: }]]
    def parse(raw, today: Time.zone.today)
      return [ {}, [ problem(ROOT) ] ] unless raw.is_a?(Hash)

      raw = raw.to_h.transform_keys(&:to_s)
      problems = (raw.keys - KEYS).map { |key| problem("#{ROOT}.#{key.to_s[0, 64]}") }
      name = raw["professional_name"].is_a?(String) ? raw["professional_name"].squish : nil
      problems << problem("#{ROOT}.professional_name") unless name && NAME.cover?(name.length)
      problems << problem("#{ROOT}.council") unless Supplies::Catalog::REPORT_COUNCILS.include?(raw["council"])
      problems << problem("#{ROOT}.council_state") unless string_matching?(raw["council_state"], Pharmacy::Catalog::UF)
      problems << problem("#{ROOT}.council_number") unless string_matching?(raw["council_number"], Pharmacy::Catalog::COUNCIL_NUMBER)
      issued_on = date(raw["issued_on"])
      problems << problem("#{ROOT}.issued_on") unless issued_on && issued_on <= today
      return [ {}, problems ] if problems.any?

      [ { "professional_name" => name, "council" => raw["council"], "council_state" => raw["council_state"],
          "council_number" => raw["council_number"], "issued_on" => issued_on.iso8601 }, [] ]
    end

    def string_matching?(value, pattern) = value.is_a?(String) && value.match?(pattern)

    def date(value)
      value.is_a?(String) && value.match?(DATE) ? Date.iso8601(value) : nil
    rescue Date::Error
      nil
    end

    def problem(path) = { path: path, error: "invalid_request" }

    private_class_method :string_matching?, :date, :problem
  end
end
