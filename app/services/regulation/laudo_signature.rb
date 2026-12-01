# Abertura da assinatura do laudo de regulação (módulo 26b, Task 15; Q10, Q12,
# Q56): um só lugar para a promoção (CareRegulation::Promote, na transação da
# finalização/do adendo) e para a rede de segurança (Signatures::RequestJob).
# Paciente sem CPF → nada (o esquema exige o CPF: o laudo sai impresso e é
# assinado à mão); o resto é o Signatures::OpenRequest (sem certificado ativo →
# :manual; um pedido por documento → :exists).
module Regulation
  module LaudoSignature
    module_function

    # -> :no_cpf | o resultado do Signatures::OpenRequest
    def open(laudo, usable:, now: Time.current)
      return :no_cpf if laudo.regulation_request.patient.cpf.blank?

      Signatures::OpenRequest.call(laudo, now: now, usable: usable)
    end

    # Os laudos já promovidos na finalização (addendum_id nil) ou no adendo.
    def promoted(consultation_id:, addendum_id: nil)
      RegulationLaudo.joins(:regulation_request)
                     .where(regulation_requests: { consultation_id: consultation_id, addendum_id: addendum_id })
                     .where.not(regulation_requests: { status: "draft" }).order(:created_at, :id)
    end
  end
end
