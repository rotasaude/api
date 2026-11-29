# Troca o conjunto de regras de cota de um programa (módulo 27; contrato §4; D8).
# `rules`: lista de até `MAX_RULES` `{ group, kind, quantity | factor_field [+ cap], period_days?, profile_match? }`
# (a ordem é a prioridade: a primeira que casa vale). `expected_version` = versão
# do conjunto (supply_quota_rule_sets.version; 0 sem linha). Só acréscimo: as antigas
# ganham `replaced_at`, as novas entram na versão seguinte. Todas as recusas
# voltam de uma vez: `error`/`path` da primeira e `problems: [{ path, error }]`.
# Evento `pharmacy.settings_changed` (subject `supply_quota_rules`), só ids.
module SupplyPrograms
  module SaveRules
    module_function

    RULE_KEYS = %w[group kind quantity factor_field period_days cap profile_match].freeze

    # -> Result.ok(version:) | fail(:supply_quota_rules_changed) |
    # fail(<primeiro erro>, details: { path:, problems: [ … ] })
    def call(program:, rules:, expected_version:, by:)
      return refuse([ problem("program", :invalid_request) ]) unless Supplies::Catalog::PROGRAMS.include?(program)
      return refuse([ problem("expected_version", :expected_version_required) ]) unless expected_version.is_a?(Integer) && expected_version >= 0
      return refuse([ problem("rules", :invalid_request) ]) unless rules.is_a?(Array) && rules.size <= Supplies::Catalog::MAX_RULES

      attrs, problems = validate(program, rules)
      return refuse(problems) if problems.any?

      SupplyQuotaRule.transaction(requires_new: true) do
        # A linha do programa guarda a versão do conjunto (só sobe) e serializa as
        # trocas: a segunda espera a primeira e relê a versão (Q21; vale para a lista vazia).
        SupplyQuotaRuleSet.insert_all([ { program: program, version: 0 } ], unique_by: :program)
        set = SupplyQuotaRuleSet.lock.find_by!(program: program)
        next Result.fail(:supply_quota_rules_changed) unless set.version == expected_version

        version = set.version + 1
        SupplyQuotaRule.where(program: program, replaced_at: nil).update_all(replaced_at: Time.current, replaced_by_user_id: by.id)
        attrs.each_with_index do |row, index|
          SupplyQuotaRule.create!(row.merge(program: program, position: index + 1, version: version, created_by_user: by))
        end
        set.update!(version: version, updated_by_user: by)
        DomainEvents.publish("pharmacy.settings_changed", subject: "supply_quota_rules", user_id: by.id)
        Result.ok(version: version)
      end
    end

    def validate(program, rules)
      problems = []
      attrs = rules.each_with_index.map do |rule, index|
        path = "rules[#{index}]"
        next (problems << problem(path, :invalid_request); nil) unless rule.is_a?(Hash)

        rule = rule.transform_keys(&:to_s)
        (rule.keys - RULE_KEYS - %w[id position]).each { |key| problems << problem("#{path}.#{key.to_s[0, 64]}", :invalid_request) }
        validate_rule(program, rule, path, problems)
      end
      [ attrs.compact, problems ]
    end

    def validate_rule(program, rule, path, problems)
      before = problems.size
      add = ->(field, error) { problems << problem("#{path}.#{field}", error) }
      add.(:group, :invalid_group) unless SupplyPrograms::Programs.groups(program).include?(rule["group"])
      period = rule.fetch("period_days", Supplies::Catalog::PERIOD_DAYS)
      add.(:period_days, :invalid_period) unless period.is_a?(Integer) && Supplies::Catalog::PERIOD_RANGE.cover?(period)
      quota = ->(value) { value.is_a?(Integer) && Supplies::Catalog::QUOTA_QUANTITY.cover?(value) }

      case rule["kind"]
      when "fixed"
        add.(:quantity, :invalid_quantity) unless quota.(rule["quantity"])
        add.(:factor_field, :invalid_request) unless rule["factor_field"].nil?
        add.(:cap, :invalid_request) unless rule["cap"].nil?
      when "per_prescription"
        add.(:factor_field, :invalid_factor_field) unless program == "diabetes" && SupplyQuotaRule::FACTOR_FIELDS.include?(rule["factor_field"])
        add.(:quantity, :invalid_request) unless rule["quantity"].nil?
        add.(:cap, :invalid_quantity) unless rule["cap"].nil? || quota.(rule["cap"])
      else
        add.(:kind, :invalid_kind)
      end
      match = rule.fetch("profile_match", {})
      add.(:profile_match, :invalid_profile_match) unless valid_match?(program, match)
      return nil if problems.size > before

      { group: rule["group"], kind: rule["kind"], quantity: rule["quantity"], factor_field: rule["factor_field"], period_days: period,
        cap: rule["cap"], profile_match: match }
    end

    # Só chaves do perfil do programa, cada uma com lista não vazia de valores válidos.
    def valid_match?(program, match)
      return false unless match.is_a?(Hash)

      keys = SupplyPrograms::Profile::KEYS.fetch(program)
      match.all? do |key, values|
        keys.include?(key.to_s) && values.is_a?(Array) && values.any? && values.all? { |value| SupplyPrograms::Profile.valid?(key.to_s, value) }
      end
    end

    def problem(path, error) = { path: path, error: error.to_s }

    def refuse(problems)
      first = problems.first
      Result.fail(first[:error].to_sym, details: { path: first[:path], problems: problems })
    end

    private_class_method :validate, :validate_rule, :valid_match?, :problem, :refuse
  end
end
