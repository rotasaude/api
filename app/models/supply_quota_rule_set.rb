# Versão do conjunto de regras de cota de um programa (módulo 27; Q21): uma
# linha por programa, que só sobe. Sem linha, a versão é 0. Nunca apagada (trigger).
class SupplyQuotaRuleSet < ApplicationRecord
  belongs_to :updated_by_user, class_name: "User", optional: true

  def self.version_of(program) = where(program: program).pick(:version).to_i
end
