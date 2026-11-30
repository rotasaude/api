# Revisão de APAC no modo "autorizar depois" (módulo 26b; contrato §5; Q10;
# plano do api, Task 9; papel `care_regulator`; rota só do laudo:
# care_regulation_apac utilizável, senão 403 feature_disabled):
#   GET  /regulation/authorizations?stage=awaiting_review&before=&limit=
#     → { items: [<review_item>], next_before } — as autorizações à espera da
#       revisão (Regulation::ReviewAuthorization.awaiting), da mais antiga para
#       a mais nova (created_at, id), cursor opaco (limit 1..100, padrão 50:
#       invalid_limit; before inválido: invalid_cursor). `stage` é obrigatório
#       e só `awaiting_review` (senão 422 invalid_request path stage).
#       <review_item> = { id (da autorização), regulation_request_id,
#       request_ref, authorization_kind, target_name, care_provider: { id, name },
#       performed: { done, total } } — sem laudo, CID, justificativa nem
#       paciente, e por isso sem trilha;
#   POST /regulation/authorizations/:id/review  { decision, reason?, version }
#     → 200 com o <regulation_request> completo (como as decisões, com a
#       trilha por pessoa); o motivo da negativa nunca volta.
# Na URL só a paginação e o estágio; o motivo só do corpo JSON.
module CareRegulation
  class AuthorizationsController < BaseController
    REVIEW_KEYS = %w[decision reason version].freeze
    QUERY = %w[stage before limit].freeze

    before_action :require_care_regulation_apac!
    before_action { forbid unless regulator? }

    def index
      return unless query_only!(*QUERY)
      return render(json: { error: "invalid_request", path: "stage" }, status: :unprocessable_entity) unless
        request.query_parameters["stage"] == Regulation::ReviewAuthorization::STAGE

      limit = page_limit
      return unless limit

      scope = Regulation::ReviewAuthorization.awaiting
      before = request.query_parameters["before"]
      if before.present?
        created_at, id = Cursor.decode_page(before)
        scope = scope.where("(regulation_authorizations.created_at, regulation_authorizations.id) > (?::timestamptz, ?::uuid)",
                            created_at.utc.iso8601(6), id)
      end
      fetched = scope.order("regulation_authorizations.created_at", "regulation_authorizations.id").limit(limit + 1)
                     .preload({ regulation_request: :requested_procedures }, { care_offer: :care_provider }).to_a
      rows = fetched.first(limit)
      next_before = Cursor.encode_page(rows.last.created_at, rows.last.id) if fetched.size > limit
      render json: { items: rows.map { |row| item(row) }, next_before: next_before }
    rescue Cursor::Invalid
      render_error("invalid_cursor")
    end

    def review
      return unless query_only!

      unknown = (body.keys - REVIEW_KEYS).first
      return render(json: { error: "invalid_request", path: unknown.to_s[0, KEY_PATH_MAX] }, status: :unprocessable_entity) if unknown

      authorization = uuid?(params[:id]) ? RegulationAuthorization.find_by(id: params[:id]) : nil
      return not_found unless authorization

      result = Regulation::ReviewAuthorization.call(authorization: authorization, decision: body_param("decision"),
                                                    reason: body_param("reason"), version: body_param("version"), by: Current.user)
      return render_failure(result) if result.failure?

      saved = RegulationRequest.preload(Queue::PRELOAD, :laudo, :requested_procedures, events: { by_user: :professional })
                               .find(result.payload.fetch(:request).id)
      Trail.person_viewed!(user: Current.user, patient_id: saved.patient_id)
      render json: Json.request(saved, events: true, today: Time.zone.today, laudo: true)
    end

    private

    def item(authorization)
      regulation_request = authorization.regulation_request
      provider = authorization.care_offer.care_provider
      procedures = regulation_request.requested_procedures
      { id: authorization.id, regulation_request_id: regulation_request.id,
        request_ref: Regulation::RndsJson.request_ref(regulation_request.id), authorization_kind: authorization.authorization_kind,
        target_name: regulation_request.target_name, care_provider: { id: provider.id, name: provider.name },
        performed: { done: procedures.count { |row| row.performed_at.present? }, total: procedures.size } }
    end
  end
end
