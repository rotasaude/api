# Ligação do procedimento realizado à autorização por laudo (módulo 26b; Task
# 10; contrato §6–§7; Q9, Q10, Q23; Valor 9; pré-voo A-c14, A-n6, N-n7). O
# Billing::Record.insert! liga sozinho o realizado ao procedimento solicitado
# ainda não realizado, com o mesmo código, de pedido `apac`/`oci`/`aih` do
# paciente quando
#   - o pedido está `authorized`, `scheduled` ou `completed` (LINKABLE_STATUSES:
#     fora a volta à fila depois da falta, o externo e os encerrados) e não é
#     OCI já encerrada (a APAC da OCI é única);
#   - a autorização vigente (a última não liberada) está `issued` ou
#     `awaiting_review` (no modo "depois" liga sem número: o BPA-I lê o da
#     revisão pela ligação, PerformedProcedure#billing_authorization_number);
#   - o prestador da oferta é `own` e a unidade dele é o estabelecimento;
#   - a competência do realizado está na validade (valid_from..valid_until;
#     valid_until nulo na AIH = aberta).
# O candidato (`for`) é lido antes da crítica (A-n6); na transação do INSERT,
# `lock` trava pedido → solicitado (A-c14), relê e confere de novo — ligado
# por outro no meio, grava sem ligar. `mark!` marca o solicitado
# (`performed_source` `performed_procedure`) e segue com `performed!`: a
# reserva viva migra para a competência de `reservation_competence` (Q9, Q40:
# na AIH a do principal realizado — mesmo que um secundário caia depois; sem
# ele, e fora da AIH, a do realizado mais recente do pedido, que nunca volta
# para trás) por Reservations.move!, e o
# principal da AIH fecha a validade (Validity.close_aih!). `performed!` serve
# também à marca à mão (Task 11); o CareRegulation::Json usa
# `reservation_competence` no reservation_mismatch (os dois concordam).
#
# N-n7: cancelar o realizado no faturamento não desmarca o solicitado (o
# cuidado aconteceu). Sem interruptor: só existem pedidos por laudo com ele
# ligado, e a ligação é consistência do que existe (como o release!).
module Regulation
  module PerformedLink
    LINKABLE_STATUSES = %w[authorized scheduled completed].freeze
    LINKABLE_STAGES = %w[issued awaiting_review].freeze

    module_function

    # establishment: Billing::Establishment. -> RegulationRequestedProcedure | nil
    def for(patient:, establishment:, sigtap_code:, performed_on:)
      return nil unless patient && establishment&.type == "health_unit" && sigtap_code.is_a?(String)

      RegulationRequestedProcedure.joins(:regulation_request)
                                  .where(performed_at: nil, sigtap_code: sigtap_code,
                                         regulation_requests: { patient_id: patient.id, authorization_kind: ApacCatalog::LAUDO_KINDS,
                                                                status: LINKABLE_STATUSES, oci_outcome: nil })
                                  .order("regulation_requests.requested_at", "regulation_requests.id")
                                  .preload(:regulation_request)
                                  .find { |row| authorization_for(row.regulation_request, establishment, performed_on) }
    end

    # Na transação do INSERT, depois da competência (FOR SHARE): trava pedido →
    # solicitado e confere de novo. -> RegulationAuthorization | nil
    def lock(candidate, patient:, establishment:, sigtap_code:, performed_on:)
      request = candidate.regulation_request
      request.lock!(CareRegulation::Decide::LOCK)
      candidate.lock!
      return nil unless candidate.performed_at.nil? && candidate.sigtap_code == sigtap_code && request.patient_id == patient&.id &&
                        ApacCatalog::LAUDO_KINDS.include?(request.authorization_kind) &&
                        LINKABLE_STATUSES.include?(request.status) && request.oci_outcome.nil?

      authorization_for(request, establishment, performed_on)
    end

    # O solicitado (travado por `lock`) realizado pelo procedimento recém-gravado.
    def mark!(requested, procedure:, authorization:)
      requested.update!(performed_at: procedure.performed_on, performed_source: "performed_procedure",
                        performed_procedure_id: procedure.id)
      performed!(requested, authorization: authorization)
    end

    # Depois de marcar um solicitado (ligado aqui ou à mão, Task 11), sob a
    # trava do pedido: a reserva migra para `reservation_competence` (AIH: a
    # do principal realizado; senão a do realizado mais recente); o principal
    # da AIH fecha a validade. -> o resultado do move!.
    def performed!(requested, authorization:)
      Validity.close_aih!(authorization: authorization, performed_on: requested.performed_at) if requested.role == "principal"
      rows = RegulationRequestedProcedure.where(regulation_request_id: requested.regulation_request_id).to_a
      Reservations.move!(authorization: authorization, competence: reservation_competence(authorization.authorization_kind, rows))
    end

    # A competência que a reserva viva segue (Q9, Q40) | nil sem realizado.
    # rows: os RegulationRequestedProcedure do pedido.
    def reservation_competence(kind, rows)
      performed = rows.select(&:performed_at)
      return nil if performed.empty?

      principal = kind == "aih" ? performed.find { |row| row.role == "principal" } : nil
      (principal&.performed_at || performed.map(&:performed_at).max).strftime("%Y%m")
    end

    # Pedido por laudo em andamento: LINKABLE_STATUSES e OCI não encerrada
    # (Task 11: também a marca à mão, o encerramento e a lista da OCI).
    def open_request?(request)
      ApacCatalog::LAUDO_KINDS.include?(request.authorization_kind) && LINKABLE_STATUSES.include?(request.status) &&
        request.oci_outcome.nil?
    end

    # A autorização vigente viva (issued ou awaiting_review, com início de
    # validade) | nil. Lê o que estiver carregado em request.authorizations.
    def live_authorization(request)
      current = request.current_authorization
      current if current && LINKABLE_STAGES.include?(current.stage) && current.valid_from_competence
    end

    # A autorização vigente do pedido, se ela casa com o estabelecimento e a data.
    def authorization_for(request, establishment, performed_on)
      current = live_authorization(request)
      return nil unless current

      provider = current.care_offer.care_provider
      return nil unless provider.kind == "own" && provider.health_unit_id == establishment.id

      competence = performed_on.strftime("%Y%m")
      return nil if competence < current.valid_from_competence
      return nil if current.valid_until_competence && competence > current.valid_until_competence

      current
    end

    private_class_method :authorization_for
  end
end
