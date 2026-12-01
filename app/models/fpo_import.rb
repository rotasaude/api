# Importação da FPO por CSV (módulo 26b; Q10): nasce `validated` na versão 1,
# com as linhas lidas (sem dado pessoal) e o relatório da conferência; anda
# para `applied` (com quem aplicou e quando) ou `discarded`, uma vez, com
# `version` + 1; nunca some (trigger).
class FpoImport < ApplicationRecord
  STATUSES = %w[validated applied discarded].freeze

  belongs_to :uploaded_by_user, class_name: "User"
  belongs_to :applied_by_user, class_name: "User", optional: true

  def inspect = "#<FpoImport id=#{id} status=#{status} version=#{version}>"
end
