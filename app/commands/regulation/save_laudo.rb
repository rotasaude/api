# Grava o laudo e os procedimentos do pedido por laudo (módulo 26b; contrato
# §3; Q6, Q13, Q32): substitui os dois por inteiro com o que o LaudoRules
# devolveu. O cid_principal é sempre o cid10 do pedido (Q6). Laudo novo nasce na
# versão 1; o que já existe sobe `version + 1`. Os procedimentos seguem a lista
# enviada (a lista inteira vem de novo, Q32), gravados pelo código (onda
# final, item 1): o código que fica é atualizado (papel, quantidade e a ordem)
# e MANTÉM as marcas de realizado (performed_at, performed_source,
# performed_procedure_id, performed_by_user_id); o que saiu da lista é
# apagado; o novo é criado. Tirar um realizado é recusado ANTES, por quem chama
# (Complement: procedure_already_performed), e o trigger do banco recusa o
# DELETE de solicitado realizado. Roda DENTRO da transação de quem chama
# (SaveDraft, Complement), com o pedido já travado. Nada vai a log nem a evento.
module Regulation
  module SaveLaudo
    module_function

    # values: Result#payload do LaudoRules ({ laudo:, procedures: }). -> RegulationLaudo
    # now: o instante do ato (Q57: o updated_at do laudo fixa a SIGTAP do canônico, RegulationLaudo#act_at).
    def call(request:, values:, now: Time.current)
      laudo = RegulationLaudo.find_by(regulation_request_id: request.id)
      fields = values.fetch(:laudo).slice(:clinical_summary, :cid_secondary, :findings, :character, :clinic)
                     .merge(cid_principal: request.cid10)
      if laudo
        laudo.update!(fields.merge(version: laudo.version + 1, updated_at: now))
      else
        laudo = RegulationLaudo.create!(fields.merge(regulation_request_id: request.id, created_at: now, updated_at: now))
      end

      procedures = values.fetch(:procedures)
      stored = RegulationRequestedProcedure.where(regulation_request_id: request.id).index_by(&:sigtap_code)
      gone = stored.keys - procedures.map { |item| item[:sigtap_code] }
      RegulationRequestedProcedure.where(id: gone.map { |code| stored.fetch(code).id }).delete_all if gone.any?
      # A ordem da lista (created_at, id) é a enviada, mesmo com o relógio parado: 1 µs entre as linhas.
      procedures.each_with_index do |item, index|
        columns = item.slice(:role, :quantity).merge(created_at: now + Rational(index, 1_000_000))
        row = stored[item[:sigtap_code]]
        if row
          row.update!(columns)
        else
          RegulationRequestedProcedure.create!(columns.merge(sigtap_code: item[:sigtap_code], regulation_request_id: request.id))
        end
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
