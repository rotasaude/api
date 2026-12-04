# GET /regulation/requests/:id/authorization_preview?offer_id=&financing=&faec_program=
# (módulo 26b; contrato §4; Q13; Valor 11; papel `care_regulator`): a linha da
# FPO, o saldo, a reserva e o número que a autorização teria, sem gravar nada
# (Regulation::AuthorizationPreview). Só a query listada (outra chave → 422
# invalid_request com o nome); nenhum dado do paciente nem do laudo na URL nem
# na resposta, e por isso sem trilha. Exige care_regulation_apac utilizável
# (403 feature_disabled); o dashboard também a chama no BPA (teto, Q5) e lê
# esse 403 como "sem teto" (Q77).
module CareRegulation
  class AuthorizationPreviewsController < BaseController
    QUERY = %w[offer_id financing faec_program].freeze

    before_action :require_care_regulation_apac!
    before_action { forbid unless regulator? }

    def show
      return unless query_only!(*QUERY)

      found = uuid?(params[:id]) && RegulationRequest.where(status: Catalog::QUEUE_STATUSES).find_by(id: params[:id])
      return not_found unless found
      return render(json: { error: "invalid_request", path: "offer_id" }, status: :unprocessable_entity) unless uuid?(params[:offer_id])

      offer = CareOffer.find_by(id: params[:offer_id])
      return render_error("invalid_offer") unless offer

      result = Regulation::AuthorizationPreview.call(request: found, offer: offer, financing: params[:financing].presence,
                                                     faec_program: params[:faec_program].presence, today: Time.zone.today)
      return render_failure(result) if result.failure?

      render json: result.payload.fetch(:preview)
    end
  end
end
