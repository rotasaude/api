# Grava o laudo e os procedimentos do pedido por laudo (módulo 26b; contrato
# §3; Q6, Q13, Q32): substitui os dois por inteiro com o que o LaudoRules
# devolveu. O cid_principal é sempre o cid10 do pedido (Q6). Laudo novo nasce na
# versão 1; o que já existe sobe `version + 1`. Os procedimentos são apagados e
# regravados na ordem enviada (a lista inteira vem de novo, Q32). Roda DENTRO
# da transação de quem chama (SaveDraft, Complement), com o pedido já travado.
# Nada vai a log nem a evento.
module Regulation
  module SaveLaudo
    module_function

    # values: Result#payload do LaudoRules ({ laudo:, procedures: }). -> RegulationLaudo
    def call(request:, values:)
      laudo = RegulationLaudo.find_by(regulation_request_id: request.id)
      fields = values.fetch(:laudo).slice(:clinical_summary, :cid_secondary, :findings, :character, :clinic)
                     .merge(cid_principal: request.cid10)
      if laudo
        laudo.update!(fields.merge(version: laudo.version + 1))
      else
        laudo = RegulationLaudo.create!(fields.merge(regulation_request_id: request.id))
      end

      RegulationRequestedProcedure.where(regulation_request_id: request.id).delete_all
      # A ordem da lista (created_at, id) é a enviada, mesmo com o relógio parado: 1 µs entre as linhas.
      now = Time.current
      values.fetch(:procedures).each_with_index do |item, index|
        RegulationRequestedProcedure.create!(item.slice(:sigtap_code, :role, :quantity)
                                                 .merge(regulation_request_id: request.id, created_at: now + Rational(index, 1_000_000)))
      end
      request.association(:laudo).reset
      request.association(:requested_procedures).reset
      laudo
    end

    # O rascunho que deixou de ser por laudo (ou o descarte, Q16): apaga os
    # procedimentos e o laudo, com delete explícito (as FKs não têm cascade).
    def clear!(request_ids)
      RegulationRequestedProcedure.where(regulation_request_id: request_ids).delete_all
      RegulationLaudo.where(regulation_request_id: request_ids).delete_all
    end
  end
end
