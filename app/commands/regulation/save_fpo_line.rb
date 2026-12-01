# Cria ou edita uma linha do espelho da FPO (módulo 26b; contrato §4; Q9, Q10,
# Q13; Valor 8). POST `{ competence, care_provider_id, level, code, financing,
# faec_program?, quantity, amount_cents, complement_cents_per_unit? }` (as
# regras de Regulation::FpoRules; complemento ausente = 0); PATCH só
# `quantity`, `amount_cents` e `complement_cents_per_unit` (cada um opcional),
# com `expected_version` (ausente → expected_version_required; diferente →
# fpo_line_changed) e version + 1.
#
# Recusa de campo → invalid_request com o `path` do primeiro campo na ordem de
# PATHS (chave fora da lista → o nome dela). Onda final (1): quando o primeiro
# campo recusado é o nível só porque a linha FAEC não é de procedimento →
# faec_not_procedure (código próprio), path "level". A mesma (competência, prestador,
# nível, código, financiamento, programa) → duplicate_fpo_line (o índice
# único do banco decide na corrida). Sem evento nem auditoria (números da
# programação, sem pessoa).
module Regulation
  module SaveFpoLine
    CREATE_KEYS = %w[competence care_provider_id level code financing faec_program quantity amount_cents complement_cents_per_unit].freeze
    UPDATE_KEYS = %w[quantity amount_cents complement_cents_per_unit].freeze
    # Código da regra → path; faec_not_procedure aponta o nível (FAEC só por procedimento).
    RULE_PATHS = { "invalid_competence" => "competence", "invalid_level" => "level", "invalid_code" => "code",
                   "invalid_financing" => "financing", "invalid_faec_program" => "faec_program",
                   "faec_not_procedure" => "level" }.freeze
    UUID = /\A\h{8}-\h{4}-\h{4}-\h{4}-\h{12}\z/
    KEY_PATH_MAX = 64

    module_function

    # attrs: corpo JSON sem `expected_version` (chaves texto).
    # -> Result.ok(line:) | fail(:invalid_request | :faec_not_procedure | :duplicate_fpo_line | :expected_version_required |
    #                            :fpo_line_changed, details: { path: })
    def call(attrs:, by:, line: nil, expected_version: nil)
      attrs = attrs.to_h.stringify_keys
      line ? update(line, attrs, expected_version, by) : create(attrs, by)
    end

    def create(attrs, by)
      unknown = (attrs.keys - CREATE_KEYS).first
      return refuse(unknown[0, KEY_PATH_MAX]) if unknown

      attrs = { "complement_cents_per_unit" => 0, "faec_program" => nil }.merge(attrs)
      id = attrs["care_provider_id"]
      provider = id.is_a?(String) && id.match?(UUID) ? CareProvider.find_by(id: id) : nil
      errors = FpoRules.errors(competence: attrs["competence"], level: attrs["level"], code: attrs["code"],
                               financing: attrs["financing"], faec_program: attrs["faec_program"])
      failed = errors.map { |code| RULE_PATHS.fetch(code) }
      failed << "care_provider_id" unless FpoRules.ceiling_provider?(provider)
      failed.concat(amount_failures(attrs, %w[quantity amount_cents complement_cents_per_unit]))
      path = CREATE_KEYS.find { |key| failed.include?(key) }
      # Onda final (1): o nível recusado só por FAEC fora do procedimento tem código próprio.
      return Result.fail(:faec_not_procedure, details: { path: "level" }) if path == "level" && errors.include?("faec_not_procedure")
      return refuse(path) if path

      values = attrs.slice(*CREATE_KEYS).merge("care_provider_id" => provider.id)
      return Result.fail(:duplicate_fpo_line) if duplicate?(values)

      line = FpoLine.transaction(requires_new: true) do
        FpoLine.create!(values.merge("created_by_user_id" => by.id, "updated_by_user_id" => by.id))
      end
      Result.ok(line: line)
    rescue ActiveRecord::RecordNotUnique
      Result.fail(:duplicate_fpo_line)
    end

    def update(line, attrs, expected_version, by)
      unknown = (attrs.keys - UPDATE_KEYS).first
      return refuse(unknown[0, KEY_PATH_MAX]) if unknown
      return Result.fail(:expected_version_required) unless expected_version.is_a?(Integer)

      path = amount_failures(attrs, attrs.keys).min_by { |key| UPDATE_KEYS.index(key) }
      return refuse(path) if path

      FpoLine.transaction(requires_new: true) do
        line.lock!
        next Result.fail(:fpo_line_changed) unless line.version == expected_version

        line.update!(attrs.merge("version" => line.version + 1, "updated_by_user_id" => by.id))
        Result.ok(line: line)
      end
    end

    def amount_failures(attrs, keys)
      keys.reject { |key| key == "quantity" ? FpoRules.quantity?(attrs[key]) : FpoRules.cents?(attrs[key]) }
    end

    def duplicate?(values)
      FpoLine.where(values.slice("competence", "care_provider_id", "level", "code", "financing", "faec_program")).exists?
    end

    def refuse(path) = Result.fail(:invalid_request, details: { path: path })

    private_class_method :create, :update, :amount_failures, :duplicate?, :refuse
  end
end
