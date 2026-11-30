# Revisão da autorização no modo "autorizar depois" (módulo 26b; contrato §5;
# Q10, Q36; pré-voo B2, B7, A-c6, A-c14, A-n8): a autorização por laudo criada
# `awaiting_review`, sem número, recebe do regulador
#   - `issue`: o número da faixa (Regulation::AuthorizationNumber.next!, com o
#     5º dígito do financiamento gravado e dos atributos do principal na
#     release SIGTAP de `valid_from_competence`, com fallback para a anterior)
#     e `stage` `issued`; publica regulation_authorization.issued;
#   - `deny`: motivo obrigatório (REASON, 10–500), cifrado no andamento do
#     pedido (linha `review_denied`, sem evento de pedido: B7), `stage`
#     `review_denied` sem número e a reserva de teto da FPO devolvida
#     (Regulation::Reservations.release!: só a fpo_reservation — a autorização
#     não ganha released_at, cujo motivo só aceita os quatro do 26a, e a vaga
#     da oferta segue usada); publica regulation_authorization.review_denied.
#     Task 10 (A-n7, A-n8, Q41; §5 "deny: os realizados viram BPA-I"): a
#     crítica dos realizados em competência aberta é recalculada — os ligados
#     ao pedido e, na OCI, os do paciente com o código de um secundário dela na
#     validade (a regra do Regulation::OciBlock, ligados ou não)
#     (Billing::Recalculate, closing: false — a crítica da gravação, sem os
#     motivos só do fechamento) — o secundário da OCI deixa de ser
#     oci_secondary_active; competência fechada fica para a reabertura (o
#     fechamento recalcula tudo).
#
# Revisável: a autorização vigente do pedido (a última não liberada), em
# `awaiting_review`, com o pedido `authorized`, `scheduled` ou `completed`
# (REVIEWABLE_STATUSES) e não regulado pelo estado. A autorização consumida
# por uma falta (pedido de volta a `pending`, ou já reautorizado) não é.
# O autorizador é o do Authorize (Regulation::Authorizer: nível superior, não
# o solicitante). Sem step-up (como o Authorize). A versão é a do pedido
# (decisões sobre o pedido seguem o version dele, como no 26a); a revisão
# sobe a versão.
#
# O IBGE da cidade é lido antes da transação (Q36: sem ele, `issue` →
# settings_missing, sem consumir número). Travas: pedido → reserva → faixa
# (A-c14). Nenhuma recusa depois de uma escrita (Q9): as recusas saem por
# `next` antes de qualquer gravação, e a faixa esgotada levanta e desfaz tudo
# (resgatada FORA da transação).
#
# Motivo nunca em log, evento, resposta nem Result de recusa.
module Regulation
  module ReviewAuthorization
    DECISIONS = %w[issue deny].freeze
    REVIEWABLE_STATUSES = %w[authorized scheduled completed].freeze
    STAGE = "awaiting_review".freeze

    module_function

    # -> Result.ok(request:, authorization:) | fail(:invalid_request, details: { path: }) |
    # fail(:stale_version | :invalid_transition | :authorizer_not_allowed | :settings_missing |
    # :number_range_exhausted)
    def call(authorization:, decision:, reason:, version:, by:, now: Time.current)
      return invalid("decision") unless DECISIONS.include?(decision)
      return invalid("version") unless version.is_a?(Integer)

      deny = decision == "deny"
      text = deny ? reason_text(reason) : nil
      return invalid("reason") if deny && text.nil?

      # Lido antes da transação (Q36).
      uf_ready = CityProfile.current&.ibge_code.present?
      today = now.in_time_zone.to_date
      request = authorization.regulation_request

      ApplicationRecord.transaction(requires_new: true) do
        request.lock!(CareRegulation::Decide::LOCK)
        # Quem escreve na autorização trava o pedido antes: relida sob a trava.
        authorization.reload
        next Result.fail(:stale_version) if version != request.version
        next Result.fail(:invalid_transition) unless reviewable?(request, authorization)
        next Result.fail(:authorizer_not_allowed) unless Authorizer.check(user: by, request: request) == :ok
        next Result.fail(:settings_missing) if !deny && !uf_ready

        if deny
          Reservations.release!(request: request, now: now)
          authorization.update!(stage: "review_denied")
          CareRegulation::Transition.record_event!(request: request, status: "review_denied", by: by, reason: text, publish: false)
          recalculate_linked!(request, authorization)
          request.update!(version: request.version + 1)
          DomainEvents.publish("regulation_authorization.review_denied", regulation_authorization_id: authorization.id, user_id: by.id)
        else
          number = AuthorizationNumber.next!(kind: authorization.authorization_kind, fifth_digit: fifth_digit(request, authorization),
                                             today: today)
          authorization.update!(number: number, stage: "issued")
          request.update!(version: request.version + 1)
          DomainEvents.publish("regulation_authorization.issued", regulation_authorization_id: authorization.id, user_id: by.id)
        end
        Result.ok(request: request, authorization: authorization)
      end
    rescue AuthorizationNumber::Exhausted
      # Fora da transação: nada foi gravado.
      request.reload
      authorization.reload
      Result.fail(:number_range_exhausted)
    end

    # As autorizações à espera da revisão (a lista e a regra de `reviewable?`
    # em SQL): `awaiting_review`, não liberadas, a vigente do pedido (nenhuma
    # outra não liberada mais nova) e o pedido numa situação revisável.
    def awaiting
      RegulationAuthorization.where(stage: STAGE, released_at: nil)
                             .joins(:regulation_request)
                             .where(regulation_requests: { status: REVIEWABLE_STATUSES, state_regulated: false })
                             .where(<<~SQL.squish)
                               NOT EXISTS (SELECT 1 FROM regulation_authorizations newer
                                           WHERE newer.regulation_request_id = regulation_authorizations.regulation_request_id
                                             AND newer.released_at IS NULL
                                             AND (newer.created_at, newer.id) > (regulation_authorizations.created_at, regulation_authorizations.id))
                             SQL
    end

    def reviewable?(request, authorization)
      return false unless authorization.stage == STAGE && authorization.released_at.nil?
      return false unless REVIEWABLE_STATUSES.include?(request.status) && !request.state_regulated

      request.authorizations.reload
      request.current_authorization&.id == authorization.id
    end

    # Em competência aberta: os ligados aos solicitados do pedido e, na OCI,
    # os do paciente com o código de um secundário dela na validade (Q41).
    def recalculate_linked!(request, authorization)
      cache = Billing::SigtapCache.new
      open = PerformedProcedure.recorded.joins(:billing_period).where(billing_periods: { status: "open" })
      scope = open.where(id: RegulationRequestedProcedure.where(regulation_request_id: request.id).select(:performed_procedure_id))
      window = OciBlock.window(authorization)
      if request.authorization_kind == "oci" && window
        codes = RegulationRequestedProcedure.secondary.where(regulation_request_id: request.id).select(:sigtap_code)
        scope = scope.or(open.where(patient_id: request.patient_id, sigtap_code: codes, performed_on: window))
      end
      scope.order(:id).each do |procedure|
        Billing::Recalculate.call(procedure, establishment: Billing::Establishment.of(procedure), cache: cache, closing: false)
      end
    end

    # Valor 7 pelo financiamento GRAVADO na autorização e os atributos do
    # principal na release de valid_from_competence (A-c6).
    def fifth_digit(request, authorization)
      code = RegulationRequestedProcedure.principal.find_by(regulation_request_id: request.id)&.sigtap_code || request.target_code
      _procedure, attributes = AuthorizationTerms.facts(code, authorization.valid_from_competence)
      FifthDigit.for(kind: authorization.authorization_kind, financing: authorization.financing, attributes: attributes)
    end

    # Texto em REASON sem espaços nas pontas | nil.
    def reason_text(value)
      return nil unless value.is_a?(String)

      text = value.strip
      CareRegulation::Catalog::REASON.cover?(text.length) ? text : nil
    end

    def invalid(path) = Result.fail(:invalid_request, details: { path: path })
    private_class_method :reviewable?, :recalculate_linked!, :fifth_digit, :reason_text, :invalid
  end
end
