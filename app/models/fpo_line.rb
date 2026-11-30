# Linha do espelho da FPO (módulo 26b; contrato §4; Q9): o teto em dinheiro de
# um prestador numa competência, por nível (procedimento, forma de
# organização, subgrupo ou grupo) e financiamento (FAEC só por procedimento e
# com programa). `complement_cents_per_unit` soma ao valor SIGTAP de cada
# unidade. Editada com `version` (concorrência otimista); nunca some (trigger).
class FpoLine < ApplicationRecord
  belongs_to :care_provider
  belongs_to :created_by_user, class_name: "User"
  belongs_to :updated_by_user, class_name: "User"
  has_many :reservations, class_name: "FpoReservation", inverse_of: :fpo_line, dependent: :restrict_with_error
end
