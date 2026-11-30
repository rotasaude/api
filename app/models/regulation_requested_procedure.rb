# Procedimento solicitado no pedido por laudo (módulo 26b; contrato §3): o
# principal (um por pedido) e os secundários (OCI), um código por pedido. O
# realizado guarda a data e a origem juntas: o procedimento realizado ligado
# (rede própria, Task 10) ou a marca à mão da regulação (externo, Task 11).
class RegulationRequestedProcedure < ApplicationRecord
  belongs_to :regulation_request, inverse_of: :requested_procedures
  belongs_to :performed_procedure, optional: true
  belongs_to :performed_by_user, class_name: "User", optional: true

  scope :principal, -> { where(role: "principal") }
  scope :secondary, -> { where(role: "secondary") }

  def performed? = performed_at.present?
end
