# Reservas de teto da FPO (módulo 26b; contrato §4; Q9; Valor 8; pré-voo B2,
# A-n5). A reserva viva (FpoReservation.live) é a que conta no saldo da linha:
# `amount_cents − Σ cents` das vivas. Quem reserva trava a linha (FOR UPDATE,
# depois da oferta e do pedido: oferta → pedido → linha → faixa, Q6) e conta o
# saldo sob a trava. Devolver não trava a linha: só marca a reserva (pedido →
# reserva). A autorização guarda o retrato da reserva inicial (fpo_line_id e
# reserved_cents, fixos desde o INSERT); a reserva viva mora aqui.
#
# Vida (Q9): fica enquanto o pedido está aberto, inclusive depois da 1ª falta;
# sai no cancelamento, na negativa e no encerramento — um ponto só, o
# CareRegulation::Transition (to cancelled/denied/closed); `completed` não
# devolve (o valor foi usado). Na reautorização a viva passa à autorização nova
# (transfer!), sem conferir saldo de novo, quando a linha escolhida é a mesma.
# `move!` (migração de competência) nasce na Task 10.
#
# Eventos só com ids: fpo_reservation.created e fpo_reservation.released
# (fpo_reservation_id, regulation_authorization_id).
module Regulation
  module Reservations
    module_function

    # -> FpoReservation
    def reserve!(authorization:, line:, cents:, quantity:, competence:)
      reservation = FpoReservation.create!(regulation_authorization: authorization, fpo_line: line, cents: cents,
                                           quantity: quantity, competence: competence)
      publish("fpo_reservation.created", reservation)
      reservation
    end

    # Devolve as reservas vivas do pedido (idempotente; sem interruptor). O
    # chamador já travou o pedido. -> quantas devolveu.
    def release!(request:, now: Time.current)
      live = live_for(request).order(:created_at, :id).lock.to_a
      live.each { |reservation| release_one!(reservation, now: now) }
      live.size
    end

    def release_one!(reservation, now: Time.current)
      reservation.update!(released_at: now)
      publish("fpo_reservation.released", reservation)
      reservation
    end

    # Reautorização: a reserva viva `from` passa à autorização nova `to` —
    # reserva nova com a mesma linha, valor, quantidade e competência, sem
    # conferir saldo (o valor já estava contado); a antiga fica com
    # moved_to_reservation_id. -> a reserva nova.
    def transfer!(from:, to:)
      fresh = FpoReservation.create!(regulation_authorization: to, fpo_line_id: from.fpo_line_id, cents: from.cents,
                                     quantity: from.quantity, competence: from.competence)
      from.update!(moved_to_reservation_id: fresh.id)
      publish("fpo_reservation.created", fresh)
      fresh
    end

    # As reservas vivas das autorizações do pedido (no máximo uma).
    def live_for(request)
      FpoReservation.live.where(regulation_authorization_id: RegulationAuthorization.where(regulation_request_id: request.id).select(:id))
    end

    # Saldo da linha (Valor 8): amount_cents − Σ cents das vivas. Quem decide
    # com ele trava a linha antes.
    def balance(line)
      line.amount_cents - FpoReservation.live.where(fpo_line_id: line.id).sum(:cents)
    end

    def publish(name, reservation)
      DomainEvents.publish(name, fpo_reservation_id: reservation.id,
                                 regulation_authorization_id: reservation.regulation_authorization_id)
    end

    private_class_method :publish
  end
end
