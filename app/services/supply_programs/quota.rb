# Cota do perfil (módulo 27; contrato §4; D8). Pura: por grupo vale a PRIMEIRA
# regra ativa (ordem `position`) cujo `profile_match` casa; `fixed` dá
# `quantity`, `per_prescription` dá `perfil[factor_field] × period_days`,
# limitado pelo `cap`; 0 tira o grupo. `overrides` ({ group, quantity }) trocam
# a quantidade (grupo sem regra entra com `rule_id: nil` e o período padrão).
module SupplyPrograms
  module Quota
    module_function

    # rules: SupplyQuotaRule ou Hash (chaves string ou símbolo).
    # -> [{ "rule_id", "group", "quantity", "period_days" }]
    def compute(program:, profile:, rules:, overrides: [])
      profile = profile.to_h.transform_keys(&:to_s)
      rows = SupplyPrograms::Programs.groups(program).filter_map do |group|
        rule = rules.map { |r| normalize(r) }.select { |r| r["group"] == group }.sort_by { |r| r["position"].to_i }.find { |r| match?(r["profile_match"], profile) }
        next unless rule

        quantity = amount(rule, profile)
        next unless quantity.positive?

        { "rule_id" => rule["id"], "group" => group, "quantity" => quantity, "period_days" => rule["period_days"] }
      end
      apply_overrides(rows, overrides)
    end

    def normalize(rule) = (rule.respond_to?(:attributes) ? rule.attributes : rule.to_h).transform_keys(&:to_s)

    def match?(profile_match, profile)
      (profile_match || {}).all? { |key, allowed| Array(allowed).include?(profile[key.to_s]) }
    end

    def amount(rule, profile)
      return rule["quantity"].to_i if rule["kind"] == "fixed"

      total = profile[rule["factor_field"]].to_i * rule["period_days"].to_i
      rule["cap"] ? [ total, rule["cap"].to_i ].min : total
    end

    def apply_overrides(rows, overrides)
      overrides.each do |override|
        override = override.to_h.transform_keys(&:to_s)
        row = rows.find { |r| r["group"] == override["group"] }
        if row
          row["quantity"] = override["quantity"]
        else
          rows << { "rule_id" => nil, "group" => override["group"], "quantity" => override["quantity"], "period_days" => Supplies::Catalog::PERIOD_DAYS }
        end
      end
      rows
    end

    private_class_method :normalize, :match?, :amount, :apply_overrides
  end
end
