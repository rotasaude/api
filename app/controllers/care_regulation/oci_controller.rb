# OCI em andamento pela regulação (módulo 26b; contrato §6; Q7, Q21, Q23;
# plano do api, Task 11; papel `care_regulator`; rota só do laudo:
# care_regulation_apac utilizável, senão 403 feature_disabled):
#   GET  /regulation/oci?before=&limit=
#     → { items: [<oci_item>], next_before } (Regulation::OciList): as OCIs
#       abertas, da mais antiga (requested_at, id), cursor opaco (limit
#       1..100, padrão 50: invalid_limit; before inválido: invalid_cursor).
#       Sem laudo, CID, justificativa nem paciente, e por isso sem trilha;
#   POST /regulation/requests/:id/procedures/:pid/performed { performed_at, version }
#     → Regulation::MarkPerformed;
#   POST /regulation/requests/:id/oci_close { outcome, exit_reason, version }
#     → Regulation::CloseOci.
# Os POSTs respondem 200 com o <regulation_request> completo (como as
# decisões, com a trilha por pessoa; na OCI com `oci: { outcome, exit_reason,
# closed_at }`). Recusas { error, path? }: 409 stale_version e
# invalid_transition; 422 invalid_request (path), oci_needs_two_secondaries e
# oci_needs_consultation; pedido fora da fila ou solicitado de outro pedido →
# 404. Na URL só a paginação; o resto só do corpo JSON.
module CareRegulation
  class OciController < BaseController
    QUERY = %w[before limit].freeze
    MARK_KEYS = %w[performed_at version].freeze
    CLOSE_KEYS = %w[outcome exit_reason version].freeze

    before_action :require_care_regulation_apac!
    before_action { forbid unless regulator? }
    before_action :load_request, except: :index

    def index
      return unless query_only!(*QUERY)

      limit = page_limit
      return unless limit

      render json: Regulation::OciList.page(before: request.query_parameters["before"].presence, limit: limit, today: Time.zone.today)
    rescue Cursor::Invalid
      render_error("invalid_cursor")
    end

    def performed
      return if unknown_key!(MARK_KEYS)

      procedure = uuid?(params[:pid]) ? @regulation_request.requested_procedures.find_by(id: params[:pid]) : nil
      return not_found unless procedure

      respond Regulation::MarkPerformed.call(request: @regulation_request, procedure: procedure, performed_at: body_param("performed_at"),
                                             version: body_param("version"), by: Current.user)
    end

    def close
      return if unknown_key!(CLOSE_KEYS)

      respond Regulation::CloseOci.call(request: @regulation_request, outcome: body_param("outcome"), exit_reason: body_param("exit_reason"),
                                        version: body_param("version"), by: Current.user)
    end

    private

    def unknown_key!(allowed)
      unknown = (body.keys - allowed).first
      return false unless unknown

      render(json: { error: "invalid_request", path: unknown.to_s[0, KEY_PATH_MAX] }, status: :unprocessable_entity)
      true
    end

    # Só pedido fora do rascunho (a fila); id malformado, desconhecido ou de rascunho → 404.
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
      render json: Json.request(saved, events: true, today: Time.zone.today, laudo: true, review_reason: true)
    end
  end
end
