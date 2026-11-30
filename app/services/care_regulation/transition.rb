# Toda mudança de situação do pedido de regulação (ADR 0044; plano do api,
# Architecture): versão otimista, linha de andamento e publicação só com ids
# (regulation_request_id e user_id, nulo sem autor). O CHAMADOR já travou o
# pedido (request.lock! ou RegulationRequest.lock) e conferiu de onde a
# transição vale; aqui não há leitura de interruptor nem de dado clínico.
#
# G1 (contrato §13): `missed` nunca é situação atual (o CHECK de status o
# recusa) — Transition.call(to: "missed") levanta ArgumentError; a falta passa
# por record_event!, que só grava o andamento e publica.
#
# Módulo 26b (Q9; pré-voo A-n5): o ponto único de devolução da reserva de
# teto da FPO. Toda transição para RELEASING (cancelamento — pela regulação ou
# pelo 17, com ou sem vaga consumida —, negativa — inclusive de `pending`
# depois da 1ª falta —, encerramento pela 2ª falta e regulado pelo estado —
# `external`, de `pending` depois da 1ª falta: o município não executa mais)
# devolve a reserva viva
# do pedido (Regulation::Reservations.release!), na mesma transação, depois do
# pedido travado pelo chamador. Idempotente e sem interruptor (consistência do
# que existe). `completed` não devolve: o valor foi usado.
module CareRegulation
  module Transition
    # "pending" serve à promoção (event: "created", Promote) e ao complemento.
    EVENT_FOR = {
      "pending" => "complemented", "external" => "external", "authorized" => "authorized", "returned" => "returned",
      "denied" => "denied", "cancelled" => "cancelled", "scheduled" => "scheduled", "completed" => "completed",
      "missed" => "missed", "closed" => "closed"
    }.freeze
    # Módulo 26b (pré-voo B7): `review_denied` é só andamento (a negativa da
    # revisão da autorização, com o motivo cifrado), nunca situação: fica fora
    # de EVENT_FOR, então Transition.call o recusa; record_event! o grava com
    # publish: false (o evento de domínio é regulation_authorization.review_denied).
    EVENTS = (EVENT_FOR.values | %w[created review_denied]).freeze
    # Os que viram regulation_request.<evento> (os ligados ao Regulation::RndsSyncJob).
    PUBLISHED_EVENTS = (EVENTS - %w[review_denied]).freeze
    RELEASING = %w[cancelled denied closed external].freeze

    module_function

    # -> Result.ok(request:) | fail(:stale_version)
    # `event:` quando o mesmo `to` serve a dois eventos; `publish: false` grava
    # o andamento sem evento de domínio (volta à fila depois da falta).
    def call(request:, to:, by:, reason: nil, version: nil, changes: {}, event: nil, publish: true)
      to = to.to_s
      raise ArgumentError, "missed nunca é situação atual (G1): use record_event!" if to == "missed"
      raise ArgumentError, "situação desconhecida: #{to}" unless EVENT_FOR.key?(to)
      return Result.fail(:stale_version) if !version.nil? && version != request.version

      request.update!(changes.to_h.merge(status: to, version: request.version + 1))
      Regulation::Reservations.release!(request: request) if RELEASING.include?(to)
      record_event!(request: request, status: to, by: by, reason: reason, publish: publish, event: event)
      Result.ok(request: request)
    end

    # Só o andamento (e a publicação): não mexe em status nem em version.
    def record_event!(request:, status:, by:, reason: nil, publish: true, event: nil, schedule: {})
      status = status.to_s
      name = (event || EVENT_FOR.fetch(status) { status }).to_s
      raise ArgumentError, "evento desconhecido: #{name}" unless EVENTS.include?(name)
      raise ArgumentError, "#{name} é só andamento (publish: false)" if publish && !PUBLISHED_EVENTS.include?(name)

      RegulationRequestEvent.create!(regulation_request: request, status: status, by_user: by, reason: reason, **schedule)
      return unless publish

      DomainEvents.publish("regulation_request.#{name}", regulation_request_id: request.id, user_id: by&.id)
    end
  end
end
