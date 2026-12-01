# Recálculo da crítica depois que um pedido por laudo deixa de bloquear (ou
# muda o bloqueio) no BPA-I (módulo 26b; Task 11; ruling do controlador sobre
# Q41/Q42): a negativa da revisão (Regulation::ReviewAuthorization) e o
# encerramento da OCI (Regulation::CloseOci, concluded e not_concluded).
#
# Recalcula, em competência ABERTA (a fechada fica para a reabertura; o
# fechamento recalcula tudo):
#   - os realizados ligados aos solicitados do pedido;
#   - na OCI, TODO realizado `recorded` do paciente com o código de um
#     secundário dela, em qualquer data — a simulação de vagas do
#     Regulation::OciBlock move vagas entre validades sobrepostas de outras
#     OCIs ativas, então a validade do próprio pedido não basta.
# Pela ordem de realização, com closing: false (a crítica da gravação, sem os
# motivos só do fechamento, D-U1). Sem trava de competência (o chamador já
# travou o pedido; a ordem período → pedido do Billing::Record não se inverte).
module Regulation
  module OciRecalculation
    module_function

    # -> quantos realizados recalculou.
    def call(request)
      open = PerformedProcedure.recorded.joins(:billing_period).where(billing_periods: { status: "open" })
      linked = RegulationRequestedProcedure.where(regulation_request_id: request.id).where.not(performed_procedure_id: nil)
      scope = open.where(id: linked.select(:performed_procedure_id))
      if request.authorization_kind == "oci"
        codes = RegulationRequestedProcedure.secondary.where(regulation_request_id: request.id).select(:sigtap_code)
        scope = scope.or(open.where(patient_id: request.patient_id, sigtap_code: codes))
      end
      cache = Billing::SigtapCache.new
      procedures = scope.order(:performed_on, :created_at, :id).to_a
      procedures.each do |procedure|
        Billing::Recalculate.call(procedure, establishment: Billing::Establishment.of(procedure), cache: cache, closing: false)
      end
      procedures.size
    end
  end
end
