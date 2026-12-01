# /attendance/consultations/:id/regulation_requests (contrato §3; plano Task 4):
# o pedido de regulação em rascunho na consulta. Só a autora (rascunho ou
# finalizada, para o adendo); profissional de saúde. A lista traz rascunhos e
# promovidos, sem trilha (a consulta já deixa). Dado do paciente só do corpo.
# Módulo 26b (contrato §3; Q13): `authorization_kind`, `laudo` e `procedures`
# no corpo; o interruptor care_regulation_apac é lido aqui, fora da transação, e
# o SaveDraft recusa o tipo por laudo sem ele (422 invalid_target, path
# authorization_kind: o BPA segue sem o interruptor). Esta lista é da autora:
# traz o laudo (A-n12).
module CareRegulation
  class ConsultationRequestsController < BaseController
    before_action { forbid unless Current.user.has_role?("health_professional") }
    before_action :load_consultation
    before_action :load_request, only: %i[update destroy]

    PRELOAD = [ :patient, { requester_user: :professional }, :requester_unit, :laudo, :requested_procedures,
                { authorizations: [ { care_offer: :care_provider }, { authorized_by_user: :professional } ] },
                { events: { by_user: :professional } } ].freeze

    def index
      return forbid("not_author") unless @consultation.author_user_id == Current.user.id

      today = Time.zone.today
      rows = RegulationRequest.where(consultation_id: @consultation.id).includes(*PRELOAD).order(:created_at, :id)
      rows = rows.to_a
      batch = Json.batch(rows, today: today, procedures: true, laudo: true) # onda final (item 5)
      render json: { requests: rows.map { |row| Json.request(row, today: today, laudo: true, batch: batch) } }
    end

    def create
      result = SaveDraft.call(consultation: @consultation, attrs: body, by: Current.user, apac: apac_usable?)
      return render_failure(result) if result.failure?

      render json: Json.request(result.payload.fetch(:request), laudo: true), status: :created
    end

    def update
      result = SaveDraft.call(consultation: @consultation, attrs: body, by: Current.user, request: @request_row, apac: apac_usable?)
      return render_failure(result) if result.failure?

      render json: Json.request(result.payload.fetch(:request), laudo: true), status: :ok
    end

    def destroy
      result = DiscardDraft.call(request: @request_row, by: Current.user)
      return render_failure(result) if result.failure?

      head :no_content
    end

    private

    def apac_usable? = Regulation::ApacGate.usable?(Current.city)

    def load_consultation
      @consultation = uuid?(params[:id]) && Consultation.where.not(status: "discarded").find_by(id: params[:id])
      not_found unless @consultation
    end

    def load_request
      @request_row = uuid?(params[:rid]) && RegulationRequest.find_by(id: params[:rid], consultation_id: @consultation.id)
      not_found unless @request_row
    end
  end
end
