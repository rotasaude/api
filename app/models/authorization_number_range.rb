# Faixa de numeração das autorizações APAC e AIH da cidade (módulo 26b; Q8):
# por tipo, quinto dígito e ano, sequencial de 7 dígitos sem o dígito
# verificador. Duas faixas do mesmo tipo, dígito e ano não se sobrepõem
# (excl_authorization_number_ranges_overlap); nunca some e só sobe
# `next_number` ou troca `active` (trigger).
class AuthorizationNumberRange < ApplicationRecord
  belongs_to :created_by_user, class_name: "User"

  scope :active, -> { where(active: true) }
end
