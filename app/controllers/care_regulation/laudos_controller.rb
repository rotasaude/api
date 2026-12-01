# O laudo do pedido por laudo em PDF (módulo 26b; contrato §3):
#   GET /regulation/requests/:id/laudo.pdf
# Lê o regulador (`care_regulator`) e o solicitante do pedido. Qualquer outro,
# o rascunho, o pedido sem laudo e o id que não existe recebem o mesmo 404
# (Q50, como a guia do 26a: nada revela a existência). Rota só do laudo
# (`care_regulation_apac`). Uma trilha por pessoa (`clinical_record.viewed`,
# access "regulation"). Laudo com a assinatura concluída: os bytes PAdES
# gravados, sem regerar nem revalidar (Q51; como o documento clínico digital);
# antes disso, o LaudoPdf gerado na hora. Sem cache; o nome do arquivo leva o id
# inteiro e nenhum dado do laudo. Nada do laudo vai a log, URL nem exceção.
module CareRegulation
  class LaudosController < BaseController
    before_action :require_care_regulation_apac!

    def show
      return unless query_only!

      found = uuid?(params[:id]) && RegulationRequest.where.not(status: "draft")
                                                     .where(authorization_kind: Regulation::ApacCatalog::LAUDO_KINDS)
                                                     .preload(:patient, :requester_unit, :requested_procedures, :laudo,
                                                              requester_user: :professional,
                                                              authorizations: { care_offer: :care_provider }).find_by(id: params[:id])
      return not_found unless found && found.laudo && reader?(found)

      bytes = found.laudo.signed_signature&.signed_pdf_bytes || Regulation::LaudoPdf.call(found.laudo)
      Trail.person_viewed!(user: Current.user, patient_id: found.patient_id)
      response.headers["Cache-Control"] = "no-store"
      send_data bytes, type: "application/pdf", disposition: "attachment", filename: "laudo-regulacao-#{found.id}.pdf"
    end

    private

    def reader?(found) = regulator? || found.requester_user_id == Current.user.id
  end
end
