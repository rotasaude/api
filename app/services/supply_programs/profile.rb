# Perfil clínico da inscrição, por programa (módulo 27; contrato §4): diabetes
# { insulin_type, applications_per_day, measurements_per_day }, estomia
# { stoma_type }. Chave a mais ou faltando → `invalid_profile` com o path da chave.
module SupplyPrograms
  module Profile
    ERROR = "invalid_profile".freeze
    KEYS = { "diabetes" => %w[insulin_type applications_per_day measurements_per_day], "ostomy" => %w[stoma_type] }.freeze

    module_function

    # -> [perfil (Hash, só se válido), [{ path:, error: }]]
    def parse(program, raw, prefix: "profile")
      keys = KEYS[program]
      return [ {}, [ problem(prefix) ] ] unless keys && raw.respond_to?(:to_h) && !raw.is_a?(Array) && !raw.is_a?(String)

      raw = raw.to_h.transform_keys(&:to_s)
      problems = (raw.keys - keys).map { |key| problem("#{prefix}.#{key.to_s[0, 64]}") }
      keys.each { |key| problems << problem("#{prefix}.#{key}") unless valid?(key, raw[key]) }
      problems.any? ? [ {}, problems ] : [ raw.slice(*keys), [] ]
    end

    # Valor válido de uma chave do perfil (também o dos `profile_match`).
    def valid?(key, value)
      case key
      when "insulin_type" then Supplies::Catalog::INSULIN_TYPES.include?(value)
      when "stoma_type" then Supplies::Catalog::STOMA_TYPES.include?(value)
      else value.is_a?(Integer) && Supplies::Catalog::PER_DAY.cover?(value)
      end
    end

    def problem(path) = { path: path, error: ERROR }

    private_class_method :problem
  end
end
