# Ajustes da regulação por laudo da cidade (módulo 26b; contrato §4; pré-voo
# A-c11): uma linha só (id 1, CHECK; molde do RegulationRndsSetting). O
# momento da autorização (`before`: o número sai na autorização; `after`: a
# autorização fica em revisão), a versão (concorrência otimista:
# `expected_version`) e quem trocou por último. A migração a insere; o banco
# carregado do dump nasce sem ela (ensure_defaults!).
class RegulationApacSetting < ApplicationRecord
  self.primary_key = "id"

  belongs_to :updated_by_user, class_name: "User", optional: true

  def self.current = find_by(id: 1) || (ensure_defaults! && find(1))

  # A linha com os padrões do banco se falta; nunca mexe na gravada.
  def self.ensure_defaults!(now: Time.current)
    insert_all([ { "id" => 1, "updated_at" => now } ], unique_by: :id)
    true
  end

  def inspect = "#<RegulationApacSetting id=#{id} version=#{version} authorization_moment=#{authorization_moment}>"
end
