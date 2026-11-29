# Regra de cota de um programa de insumos (módulo 27; contrato §4; D8): só
# acréscimo. A troca do conjunto marca `replaced_at` (e quem trocou) nas
# antigas, uma vez, e grava as novas na versão seguinte; a versão do conjunto
# fica à parte, em supply_quota_rule_sets.version (Q21), e cada regra guarda a
# versão em que entrou. `fixed` dá `quantity` por período;
# `per_prescription` dá `perfil[factor_field] × period_days`, limitado pelo
# `cap`. Nunca some (trigger).
class SupplyQuotaRule < ApplicationRecord
  KINDS = %w[fixed per_prescription].freeze
  FACTOR_FIELDS = %w[measurements_per_day applications_per_day].freeze

  belongs_to :created_by_user, class_name: "User"
  belongs_to :replaced_by_user, class_name: "User", optional: true

  scope :active, -> { where(replaced_at: nil) }
end
