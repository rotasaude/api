# Andamento da inscrição num programa de insumos (módulo 27; D6, Q8): aberta,
# renovada, encerrada ou inativada, com a consulta (quando foi nela), quem fez
# e a origem. Só acréscimo (trigger). Só ids: nada clínico.
class SupplyEnrollmentEvent < ApplicationRecord
  KINDS = Supplies::Catalog::EVENT_KINDS

  belongs_to :supply_enrollment, inverse_of: :events
  belongs_to :consultation, optional: true
  belongs_to :user, optional: true
end
