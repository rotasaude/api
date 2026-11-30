# Cria e ativa/desativa faixas de numeração da SES (módulo 26b; contrato §4,
# Q8, Q10). POST `{ kind, fifth_digit, year, first_number, last_number }`, com
# `next_number = first_number`; PATCH só `{ active }` (a guarda do banco só
# deixa mudar `next_number` e `active`). Chave fora da lista → invalid_request
# com o nome dela. Duas faixas do mesmo tipo, dígito e ano não se sobrepõem: a
# exclusão do banco (excl_authorization_number_ranges_overlap) vira
# number_range_overlap. Sem evento nem auditoria (só números da SES).
module Regulation
  module SaveNumberRange
    CREATE_KEYS = %w[kind fifth_digit year first_number last_number].freeze
    YEARS = (2000..2099)
    SEQUENCE = (1..9_999_999)
    OVERLAP = "excl_authorization_number_ranges_overlap".freeze
    KEY_PATH_MAX = 64

    module_function

    # attrs: corpo JSON (chaves texto). -> Result.ok(range:) |
    # fail(:invalid_request, details: { path: }) | fail(:number_range_overlap).
    def call(attrs:, by:, range: nil)
      attrs = attrs.to_h.stringify_keys
      range ? update(range, attrs) : create(attrs, by)
    end

    def create(attrs, by)
      unknown = (attrs.keys - CREATE_KEYS).first
      return refuse(unknown[0, KEY_PATH_MAX]) if unknown

      kind = attrs["kind"]
      return refuse("kind") unless ApacCatalog::FIFTH_DIGITS.key?(kind)
      return refuse("fifth_digit") unless ApacCatalog::FIFTH_DIGITS.fetch(kind).include?(attrs["fifth_digit"])
      return refuse("year") unless integer_in?(attrs["year"], YEARS)
      return refuse("first_number") unless integer_in?(attrs["first_number"], SEQUENCE)
      return refuse("last_number") unless integer_in?(attrs["last_number"], attrs["first_number"]..SEQUENCE.last)

      range = AuthorizationNumberRange.transaction(requires_new: true) do
        AuthorizationNumberRange.create!(kind: kind, fifth_digit: attrs["fifth_digit"], year: attrs["year"],
                                         first_number: attrs["first_number"], last_number: attrs["last_number"],
                                         next_number: attrs["first_number"], active: true, created_by_user: by)
      end
      Result.ok(range: range)
    rescue ActiveRecord::StatementInvalid => e
      raise unless e.cause.is_a?(PG::ExclusionViolation) && e.message.include?(OVERLAP)

      Result.fail(:number_range_overlap)
    end

    def update(range, attrs)
      unknown = (attrs.keys - %w[active]).first
      return refuse(unknown[0, KEY_PATH_MAX]) if unknown
      return refuse("active") unless [ true, false ].include?(attrs["active"])

      AuthorizationNumberRange.transaction(requires_new: true) do
        range.lock!
        range.update!(active: attrs["active"]) unless range.active == attrs["active"]
      end
      Result.ok(range: range)
    end

    def integer_in?(value, bounds) = value.is_a?(Integer) && bounds.cover?(value)
    def refuse(path) = Result.fail(:invalid_request, details: { path: path })

    private_class_method :create, :update, :integer_in?, :refuse
  end
end
