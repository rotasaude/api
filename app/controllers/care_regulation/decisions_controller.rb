# Decisões do regulador sobre o pedido de regulação (contrato §4, §13 G5;
# papel `care_regulator`):
#   POST /regulation/requests/:id/authorize  { offer_id, color?, color_reason?, skip_reason?, version,
#                                              financing?, faec_program?, budget_source?, ceiling_override_reason? }
#   POST /regulation/requests/:id/return     { reason, version }
#   POST /regulation/requests/:id/deny       { reason, version }
#   POST /regulation/requests/:id/cancel     { reason, version }
# e, da unidade solicitante (`health_professional`, contrato §5):
#   POST /regulation/requests/:id/complement { justification, cid10?, ciap2?, suggested_color?, laudo?, procedures?, version }
# Tudo só do corpo JSON (motivos nunca na URL nem no log). 200 com o
# <regulation_request> completo, com `events` (o dashboard aplica a resposta
# sem reler), e a trilha por pessoa, como o detalhe. Recusas `{ error, path? }`
# sem dado de outros pedidos (G5).
# Módulo 26b (Q13; A-n12; Q25): o complemento aceita `laudo` e `procedures`
# (pedido por laudo); a resposta traz os procedimentos e o laudo, como o
# detalhe — no complemento, o laudo, o CID-10 e a justificativa só a quem lê o
# laudo (RegulationRequest#laudo_reader?: quem pediu OU o regulador; Q25, Q64).
module CareRegulation
  class DecisionsController < BaseController
    # Módulo 26b (Q9, Q13; Valor 11): financiamento, programa FAEC, fonte
    # orçamentária e o motivo de passar do teto (cifrado; nunca na resposta).
    AUTHORIZE_KEYS = %w[offer_id color color_reason skip_reason version financing faec_program budget_source
                        ceiling_override_reason].freeze
    DECISION_KEYS = %w[reason version].freeze
    COMPLEMENT_KEYS = (Complement::KEYS + %w[version]).freeze
    EXTERNAL_KEYS = %w[system number version].freeze
    SCHEDULE_KEYS = %w[at place notes care_provider_id version].freeze
    OUTCOME_KEYS = %w[result version].freeze

    # O complemento é da unidade solicitante: o Complement confere o vínculo
    # na unidade (outra unidade: 404 not_found, registro de outro escopo) e o
    # CBO (403 cbo_not_allowed).
    before_action(except: :complement) { forbid unless regulator? }
    before_action(only: :complement) { forbid unless Current.user.has_role?("health_professional") }
    before_action :load_request

    def authorize
      return if unknown_key!(AUTHORIZE_KEYS)

      # O interruptor do 26b e o step-up lidos aqui, fora da transação.
      respond Authorize.call(request: @regulation_request, offer_id: body_param("offer_id"), version: body_param("version"),
                             by: Current.user, color: body_param("color"), color_reason: body_param("color_reason"),
                             skip_reason: body_param("skip_reason"), financing: body_param("financing"),
                             faec_program: body_param("faec_program"), budget_source: body_param("budget_source"),
                             ceiling_override_reason: body_param("ceiling_override_reason"),
                             step_up: reauthenticated_recently?, apac: Regulation::ApacGate.usable?(Current.city))
    end

    def return_request = decide("return")
    def deny = decide("deny")
    def cancel = decide("cancel")

    # Prestador externo e sistema do estado (contrato §7, §8; só o regulador).
    def external
      return if unknown_key!(EXTERNAL_KEYS)

      respond MarkExternal.call(request: @regulation_request, system: body_param("system"), number: body_param("number"),
                                version: body_param("version"), by: Current.user)
    end

    def schedule
      return if unknown_key!(SCHEDULE_KEYS)

      respond ScheduleExternal.call(request: @regulation_request, at: body_param("at"), place: body_param("place"),
                                    notes: body_param("notes"), version: body_param("version"), by: Current.user,
                                    care_provider_id: body_param("care_provider_id"))
    end

    def outcome
      return if unknown_key!(OUTCOME_KEYS)

      respond RecordOutcome.call(request: @regulation_request, result: body_param("result"), version: body_param("version"),
                                 by: Current.user)
    end

    def complement
      return if unknown_key!(COMPLEMENT_KEYS)

      respond Complement.call(request: @regulation_request, attrs: body.slice(*Complement::KEYS), version: body_param("version"),
                              by: Current.user)
    end

    private

    def decide(decision)
      return if unknown_key!(DECISION_KEYS)

      respond Decide.call(request: @regulation_request, decision: decision, reason: body_param("reason"),
                          version: body_param("version"), by: Current.user)
    end

    # Chave fora de `allowed` → 422 invalid_request com o path (truncado);
    # true depois de responder.
    def unknown_key!(allowed)
      unknown = (body.keys - allowed).first
      return false unless unknown

      render(json: { error: "invalid_request", path: unknown.to_s[0, KEY_PATH_MAX] }, status: :unprocessable_entity)
      true
    end

    # Só pedido fora do rascunho (a fila); id malformado, desconhecido ou de
    # rascunho → 404.
    def load_request
      return unless query_only!

      @regulation_request = uuid?(params[:id]) ? RegulationRequest.where(status: Catalog::QUEUE_STATUSES).find_by(id: params[:id]) : nil
      not_found unless @regulation_request
    end

    def respond(result)
      return render_failure(result) if result.failure?

      saved = RegulationRequest.preload(Queue::PRELOAD, :laudo, :requested_procedures, events: { by_user: :professional })
                               .find(result.payload.fetch(:request).id)
      Trail.person_viewed!(user: Current.user, patient_id: saved.patient_id)
      # Q25/Q64 (onda final, item 3 a): no complemento, o laudo, o CID, a
      # justificativa e o reason do andamento do complemento só a quem lê o laudo.
      reader = action_name != "complement" || saved.laudo_reader?(Current.user)
      # Q38: o regulador vê o motivo do review_denied; o complemento é do lado de quem pede.
      render json: Json.request(saved, events: true, today: Time.zone.today, laudo: reader, clinical: reader,
                                       review_reason: action_name != "complement")
    end
  end
end
