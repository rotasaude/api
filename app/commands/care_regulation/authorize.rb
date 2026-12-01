# Autorizar um pedido de regulação numa oferta (ADR 0044; contrato §4, §13 G1,
# G3, G5, G7; plano do api, Desvios 3–6). Só de `pending` não regulado pelo
# estado. Ordem (e de travas — oferta → pedido de regulação → unidade → pares
# → criação; a cota é contada SOB a trava da oferta, então duas autorizações
# na última vaga dão uma autorização e um quota_exhausted):
#
#   1. a entrada (cor da lista, motivos em REASON, versão inteira, oferta uuid);
#   2. CareOffer FOR UPDATE → request.lock!;
#   3. versão (stale_version) e situação (invalid_transition);
#   4. oferta autorizável (Desvio 3): mês corrente no fuso da cidade, prestador
#      ativo (`own`: unidade ativa, FOR SHARE), mesmo alvo — senão invalid_offer;
#   5. cor resultante: mudou a cor efetiva sem motivo → color_reason_required;
#   6. motivo de pular (Desvio 4): outro `pending` do mesmo alvo, mais antigo,
#      de cor efetiva igual ou mais grave que a resultante, sem skip_reason →
#      skip_reason_required, SEM detalhe nenhum dos outros pedidos (G5);
#      motivo (de pular ou da cor) enviado sem necessidade é ignorado;
#   7. cota (Quota.used < quantity) → quota_exhausted;
#   8. RegulationAuthorization (month = mês da oferta) → OwnNetwork.open! se
#      `own` (sem par validado: citizen_not_verified, tudo desfeito) →
#      Transition para `authorized` (color, color_reason, due_on recalculado só
#      se a cor efetiva mudou, appointment_request_id).
#
# Motivos, cor e alvo nunca em log, evento nem Result de recusa.
#
# Módulo 26b (contrato §4; Q1, Q5, Q6, Q8, Q9, Q13, Q36; Valores 6–9; pré-voo
# A-c6, A-c14, B2, B3, N-n10). `apac:` (Regulation::ApacGate.usable?) e
# `step_up:` vêm do controller, lidos fora da transação; o momento da
# autorização e o IBGE da cidade são lidos aqui, antes da transação. A oferta
# do tipo por laudo vale no mês corrente e nos OFFER_MONTHS_AHEAD seguintes
# (Q13; o BPA segue só o mês corrente), do mesmo alvo (B3). Depois dos passos
# 1–7:
#   a. tipo por laudo sem `apac` → invalid_target (path authorization_kind);
#   b. tipo por laudo: Regulation::Authorizer.check → authorizer_not_allowed;
#   c-d. com `apac` (laudo e BPA, Q5): Regulation::AuthorizationTerms —
#      financiamento (path financing/faec_program/budget_source), teto,
#      número; número a emitir sem IBGE → settings_missing (Q36); a reserva
#      viva do pedido (reautorização depois da 1ª falta) passa à autorização
#      nova se a linha é a mesma (transfer!, sem conferir saldo), senão é
#      devolvida; teto: linha travada FOR UPDATE, saldo sob a trava; sem linha
#      ou sem saldo → ceiling_exhausted, salvo ceiling_override_reason com
#      step-up (sem step-up → mfa_required); `other`, `ppi` ou prestador sem
#      FPO na competência do financiamento escolhido (Q37) → sem reserva;
#   e. número (momento `before`, fora de `ppi`): faixa FOR UPDATE por último
#      (Regulation::AuthorizationNumber.next!); faixa esgotada →
#      number_range_exhausted, resgatado FORA da transação (tudo desfeito);
#   f. RegulationAuthorization com todas as colunas no INSERT (a guarda não
#      deixa mudar fpo_line_id/reserved_cents depois, B2) e a reserva
#      (fpo_reservation.created); com número, regulation_authorization.issued.
# Travas: oferta → pedido → unidade → linha da FPO → faixa (Q6, A-c14).
# ceiling_override_reason nunca em log, evento, resposta nem Result de recusa.
module CareRegulation
  module Authorize
    UUID = /\A\h{8}-\h{4}-\h{4}-\h{4}-\h{12}\z/

    module_function

    # -> Result.ok(request:, authorization:, appointment_request:) |
    # fail(:invalid_request, details: { path: }) | fail(:invalid_offer |
    # :stale_version | :invalid_transition | :color_reason_required |
    # :skip_reason_required | :quota_exhausted | :citizen_not_verified |
    # :invalid_target | :authorizer_not_allowed | :settings_missing |
    # :ceiling_exhausted | :mfa_required | :number_range_exhausted)
    def call(request:, offer_id:, version:, by:, color: nil, color_reason: nil, skip_reason: nil, now: Time.current,
             financing: nil, faec_program: nil, budget_source: nil, ceiling_override_reason: nil, step_up: false, apac: false)
      return invalid("offer_id") unless offer_id.is_a?(String) && offer_id.match?(UUID)
      return invalid("version") unless version.is_a?(Integer)
      return invalid("color") unless color.nil? || Catalog::COLORS.include?(color)

      color_reason = reason(color_reason)
      return invalid("color_reason") if color_reason == :invalid

      skip_reason = reason(skip_reason)
      return invalid("skip_reason") if skip_reason == :invalid

      billing = billing_input(financing: financing, faec_program: faec_program, budget_source: budget_source,
                              ceiling_override_reason: ceiling_override_reason)
      return billing if billing.is_a?(Result)

      # Lidos antes da transação (Q36: o IBGE; o momento é configuração).
      if apac
        billing[:moment] = RegulationApacSetting.current.authorization_moment
        billing[:uf_ready] = CityProfile.current&.ibge_code.present?
      end

      today = now.in_time_zone.to_date
      ApplicationRecord.transaction(requires_new: true) do
        offer = CareOffer.lock.find_by(id: offer_id)
        request.lock!(Decide::LOCK)
        next Result.fail(:stale_version) if version != request.version
        next Result.fail(:invalid_transition) unless request.status == "pending" && !request.state_regulated
        next Result.fail(:invalid_offer) unless offer && authorizable?(offer, request, today)

        current = request.effective_color
        resulting = color || current
        changed = resulting != current
        next Result.fail(:color_reason_required) if changed && color_reason.nil?

        # Motivo enviado sem necessidade é ignorado (nem gravado nem devolvido):
        # o mais antigo pode ter sido autorizado por outro regulador entre o
        # 422 e o reenvio, e o registro não pode dizer "fora da ordem" sem ter
        # sido; cor confirmada igual à efetiva não tem motivo de mudança.
        color_reason = nil unless changed
        ahead = ahead?(request, resulting)
        next Result.fail(:skip_reason_required) if ahead && skip_reason.nil?

        skip_reason = nil unless ahead

        used = Quota.used([ offer.id ]).fetch(offer.id)
        next Result.fail(:quota_exhausted) unless used < offer.quantity

        laudo = Regulation::ApacCatalog::LAUDO_KINDS.include?(request.authorization_kind)
        next Result.fail(:invalid_target, details: { path: "authorization_kind" }) if laudo && !apac
        next Result.fail(:authorizer_not_allowed) if laudo && Regulation::Authorizer.check(user: by, request: request) != :ok

        apac_columns = {}
        if apac
          planned = apac!(request: request, offer: offer, by: by, billing: billing, step_up: step_up, today: today)
          next planned if planned.is_a?(Result)

          apac_columns, reservation, superseded = planned
        else
          # Fix round 1 (Task 10): reserva feita com o interruptor ligado e
          # reautorização com ele desligado — a viva sai junto da autorização
          # nova (sem reserva), depois do create!.
          superseded = Regulation::Reservations.live_for(request).lock.first
        end

        authorization = RegulationAuthorization.create!(regulation_request: request, care_offer: offer, month: offer.month,
                                                        authorized_by_user: by, skip_reason: skip_reason, **apac_columns)
        reserve!(authorization, reservation) if reservation
        # Fix round 1 (Q9): a reserva viva de outra linha só sai junto da
        # reautorização que deu certo — nunca antes de uma recusa (o `next`
        # com Result.fail COMMITA a transação).
        Regulation::Reservations.release_one!(superseded) if superseded
        if authorization.number
          DomainEvents.publish("regulation_authorization.issued", regulation_authorization_id: authorization.id, user_id: by.id)
        end
        changes = {}
        changes[:color] = color if color
        changes[:color_reason] = color_reason if color_reason
        changes[:due_on] = Deadlines.due_on(requested_at: request.requested_at, color: resulting) if changed
        request.assign_attributes(changes)
        appointment = OwnNetwork.open!(request: request, offer: offer, by: by) if offer.care_provider.kind == "own"
        changes[:appointment_request_id] = appointment.id if appointment

        transitioned = Transition.call(request: request, to: "authorized", by: by, version: version, changes: changes)
        # A versão já foi conferida sob a trava: só falha por erro de programação.
        raise ArgumentError, "autorização recusada: #{transitioned.reason}" unless transitioned.ok?

        Result.ok(request: request, authorization: authorization, appointment_request: appointment)
      end
    rescue OwnNetwork::NotVerified
      request.reload
      Result.fail(:citizen_not_verified)
    rescue Regulation::AuthorizationNumber::Exhausted
      # N-n10: fora da transação — a reserva e o resto foram desfeitos.
      request.reload
      Result.fail(:number_range_exhausted)
    end

    # Módulo 26b, passos c–e (sob as travas da oferta e do pedido). ->
    # [colunas da autorização, plano da reserva | nil, reserva viva a devolver | nil]
    # | Result de recusa. Nada é gravado aqui antes de uma recusa: a recusa sai
    # por `next` e a transação commita (só o Exhausted levanta e desfaz).
    def apac!(request:, offer:, by:, billing:, step_up:, today:)
      terms = Regulation::AuthorizationTerms.call(request: request, offer: offer, moment: billing[:moment],
                                                  financing: billing[:financing], faec_program: billing[:faec_program],
                                                  budget_source: billing[:budget_source])
      return terms if terms.is_a?(Result)
      return Result.fail(:settings_missing) if terms.numbered? && !billing[:uf_ready]

      # Ordem das travas: linha → reserva aqui; o Reservations.move! trava
      # reserva → linha. Não há ciclo: a reserva viva é deste pedido, e toda
      # trava de reserva (aqui, no move!, no release! e no transfer!) é tomada
      # com o pedido dela já travado (Decide::LOCK) — quem segura a linha L e
      # espera a reserva R do pedido P também segura P, então ninguém com R
      # pode estar esperando L. Alinhar a ordem não muda nada e mexe em dois
      # caminhos que já funcionam.
      line = Regulation::AuthorizationTerms.line(terms, offer.care_provider, lock: true)
      live = Regulation::Reservations.live_for(request).lock.first
      override = nil
      superseded = nil
      if live && line && live.fpo_line_id == line.id
        reservation = { transfer: live, line: line, cents: live.cents }
      else
        superseded = live # outra linha (ou sem teto agora): devolvida só depois do create!
        cents = line && Regulation::AuthorizationTerms.cents(terms, line)
        if terms.ceiling_applies && !(line && Regulation::Reservations.balance(line) >= cents)
          return Result.fail(:ceiling_exhausted) unless billing[:ceiling_override_reason]
          return Result.fail(:mfa_required) unless step_up

          override = billing[:ceiling_override_reason]
        end
        reservation = line && { line: line, cents: cents, quantity: terms.quantity, competence: terms.competence }
      end

      number = terms.numbered? ? Regulation::AuthorizationNumber.next!(kind: terms.kind, fifth_digit: terms.fifth_digit, today: today) : nil
      valid_from, valid_until = Regulation::Validity.for(kind: terms.kind, competence: terms.competence)
      laudo = Regulation::ApacCatalog::LAUDO_KINDS.include?(terms.kind)
      columns = { authorization_kind: terms.kind, number: number, stage: terms.stage, valid_from_competence: valid_from,
                  valid_until_competence: valid_until, financing: terms.financing, faec_program: terms.faec_program,
                  budget_source: terms.budget_source, fpo_line_id: reservation&.dig(:line)&.id,
                  reserved_cents: reservation&.dig(:cents), ceiling_override_reason: override,
                  authorizer_professional_id: laudo ? by.professional&.id : nil }
      [ columns, reservation, superseded ]
    end

    def reserve!(authorization, plan)
      if plan[:transfer]
        Regulation::Reservations.transfer!(from: plan[:transfer], to: authorization)
      else
        Regulation::Reservations.reserve!(authorization: authorization, line: plan[:line], cents: plan[:cents],
                                          quantity: plan[:quantity], competence: plan[:competence])
      end
    end

    # As chaves de faturamento do corpo (26b): textos opcionais; vazio = ausente.
    def billing_input(financing:, faec_program:, budget_source:, ceiling_override_reason:)
      values = { financing: financing, faec_program: faec_program, budget_source: budget_source }
      values.each do |key, value|
        next if value.nil? || value.is_a?(String)

        return invalid(key.to_s)
      end
      override = reason(ceiling_override_reason)
      return invalid("ceiling_override_reason") if override == :invalid

      values.transform_values(&:presence).merge(ceiling_override_reason: override)
    end

    # Oferta aberta para o pedido, sem trava (também para a prévia, Q13): o mês
    # corrente no fuso da cidade (tipo por laudo: até OFFER_MONTHS_AHEAD
    # meses adiante), prestador ativo, mesmo alvo (B3).
    def offer_open?(offer, request, today)
      current = today.beginning_of_month
      last = Regulation::ApacCatalog::LAUDO_KINDS.include?(request.authorization_kind) ? current.advance(months: Regulation::ApacCatalog::OFFER_MONTHS_AHEAD) : current
      return false unless offer.month.between?(current, last) && offer.care_provider.active

      offer.target_type == request.target_type && offer.target_code == request.target_code
    end

    # Desvio 3 (G1, R10): a oferta do mês corrente no fuso da cidade, de
    # prestador ativo (o próprio, com a unidade ativa: FOR SHARE, depois do
    # pedido na ordem de travas), do mesmo alvo.
    def authorizable?(offer, request, today)
      provider = offer.care_provider
      return false unless offer_open?(offer, request, today)
      return true unless provider.kind == "own"

      HealthUnit.lock_active!(provider.health_unit_id)
      true
    rescue HealthUnit::Inactive
      false
    end

    # Desvio 4: há outro `pending` (não regulado pelo estado) do mesmo alvo,
    # mais antigo (requested_at menor, ou igual com id menor), de cor efetiva
    # igual ou mais grave que a resultante? `returned` e `external` não estão
    # na fila e não contam.
    def ahead?(request, resulting)
      RegulationRequest.where(status: "pending", state_regulated: false, target_type: request.target_type,
                              target_code: request.target_code)
                       .where.not(id: request.id)
                       .where("regulation_requests.requested_at < :at OR (regulation_requests.requested_at = :at AND regulation_requests.id < :id)",
                              at: request.requested_at, id: request.id)
                       .where("#{Queue::RANK_SQL} <= ?", Catalog::COLOR_RANK.fetch(resulting))
                       .exists?
    end

    # nil (ausente) | texto sem espaços nas pontas em REASON | :invalid.
    def reason(value)
      return nil if value.nil?
      return :invalid unless value.is_a?(String)

      text = value.strip
      Catalog::REASON.cover?(text.length) ? text : :invalid
    end

    def invalid(path) = Result.fail(:invalid_request, details: { path: path })
    private_class_method :authorizable?, :ahead?, :reason, :invalid, :apac!, :reserve!, :billing_input
  end
end
