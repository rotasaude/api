# Consumidor de dispensation.recorded (módulo 27 insumos, Task 13): a entrega
# pela inscrição (supply_enrollment_id) vira linhas BPA-I da bolsa de estomia
# (Billing::FromSupply, idempotente por item); a dispensação pela receita
# (27a) não tem o que faturar. Roda na transação da cidade
# (IdempotentConsumer); o portão lê só a plataforma (Billing::Gate).
# Desligado no momento do evento: nada (sem retroativo). Ligado depois de uma
# entrega que passou sem as conferências do faturamento: o FromSupply as refaz
# (Q26) e pula o item que falha, sem retry nem erro. Sem o responsável do
# ponto (FromSupply::ResponsibleMissing): o handle levanta, a transação da
# cidade desfaz o ProcessedEvent e o retry_on reenfileira o MESMO evento, com
# espera crescente, até RETRY_ATTEMPTS execuções — o molde do
# Billing::TfdProductionJob. Esgotadas, a falha fica nas do Solid Queue e o
# evento segue pendente.
module Billing
  class SupplyProductionJob < ApplicationJob
    include IdempotentConsumer
    queue_as :default

    RETRY_ATTEMPTS = 12

    retry_on FromSupply::ResponsibleMissing, wait: :polynomially_longer, attempts: RETRY_ATTEMPTS

    def handle(dispensation_id:, **)
      return unless Gate.enabled?(Current.city)

      dispensation = Dispensation.find_by(id: dispensation_id)
      return unless dispensation&.supply_enrollment_id

      FromSupply.call(dispensation)
    end
  end
end
