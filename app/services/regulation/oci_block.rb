# O secundário de OCI ainda em andamento fica fora do BPA-I (módulo 26b; Task
# 10; contrato §6–§7; Q23; pré-voo A-n6, A-n7): o realizado ligado a ele vai
# na APAC da OCI encerrada `concluded` (Task 12). Bloqueia enquanto
#   - o solicitado é `secondary` de pedido `oci`;
#   - a autorização vigente do pedido (a última não liberada) existe e não
#     está `review_denied` (§5: "deny: os realizados viram BPA-I");
#   - o pedido não foi encerrado `not_concluded` (Portaria 1.640/2024, art.
#     15: o que foi feito segue em BPA-I).
# `concluded` mantém o bloqueio. Billing::Critic::Facts#oci_secondary_active
# vem daqui: `blocks?` com o candidato à ligação (Billing::Record, antes do
# INSERT) e `active?` com a ligação gravada (Billing::Recalculate). Só leitura.
module Regulation
  module OciBlock
    module_function

    # procedure: PerformedProcedure. -> Boolean
    def active?(procedure)
      return false unless procedure&.regulation_authorization_id && procedure.id

      blocks?(RegulationRequestedProcedure.find_by(performed_procedure_id: procedure.id))
    end

    # requested: RegulationRequestedProcedure | nil. -> Boolean
    def blocks?(requested)
      return false unless requested&.role == "secondary"

      request = requested.regulation_request
      return false unless request.authorization_kind == "oci" && request.oci_outcome != "not_concluded"

      current = RegulationAuthorization.unreleased.where(regulation_request_id: request.id).order(:created_at, :id).last
      current.present? && current.stage != "review_denied"
    end
  end
end
