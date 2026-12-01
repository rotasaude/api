# app/controllers/signatures/signatures_controller.rb
# Assinatura gravada (contrato §6, §13): conteúdo legível, PDF, pacote e
# revalidação. Atrás do clinical_record (o assinado continua visível com o
# digital_signature desligado) e das regras de leitura revisadas do 19a
# (ADR 0031, Revisão): a autora sempre (trilha author); outro profissional em
# contexto ou por abertura justificada (senão 403 opening_required); o
# municipal_admin só o conteúdo (sem PDF, pacote nem revalidação sob demanda),
# com step-up, linha em clinical_record_administrative_reads e trilha
# administrative. Quem tem os dois papéis tenta primeiro como profissional.
# Toda leitura deixa trilha clinical_record.viewed.
#
# Módulo 26b (Task 15; Q50, Q25): a assinatura do laudo de regulação
# (RegulationLaudo) só se lê pelo regulador e por quem pediu
# (RegulationRequest#laudo_reader?, a regra da rota laudo.pdf), em todas as
# ações; qualquer outro recebe o mesmo 404 do id que não existe — nem a
# abertura do prontuário nem a leitura administrativa alcançam o laudo. O
# regulador só com o care_regulator lê só o laudo. Trilha access "regulation".
module Signatures
  class SignaturesController < BaseController
    include ClinicalRecordGate

    ADMIN_ACTIONS = %w[show].freeze

    skip_before_action :require_digital_signature!
    skip_before_action :require_professional
    before_action :require_clinical_record!
    before_action :require_reader_role
    before_action :set_signature
    before_action :authorize_read

    def show = render(json: Json.signature(Verify.call(@signature)))

    def verify = render(json: Json.signature(Verify.call(@signature, explicit: true)))

    def pdf
      Verify.call(@signature)
      response.headers["Cache-Control"] = "no-store"
      send_data @signature.signed_pdf_bytes, type: "application/pdf", disposition: "attachment", filename: "documento-assinado.pdf"
    end

    def package
      response.headers["Cache-Control"] = "no-store"
      send_data Package.zip(@signature), type: "application/zip", disposition: "attachment", filename: Package.filename(@signature)
    end

    private

    def policy = (@policy ||= CitizenVerificationPolicy.new(Current.user, nil))

    def reader? = policy.care? || policy.manage?

    def require_reader_role
      forbid("missing_role") unless reader? || Current.user.has_role?("care_regulator")
    end

    def set_signature
      @signature = Signature.find_by(id: params[:id])
      laudo = @signature&.document_type == "RegulationLaudo"
      # Só com o care_regulator: só o laudo (o resto, como antes, missing_role).
      return forbid("missing_role") unless laudo || reader?
      return not_found unless @signature
      return laudo_request if laudo
      # ADR 0037: a assinatura do laudo (sem consulta) se lê por /lab.
      return not_found unless @signature.signature_request.consultation_id

      @consultation = Consultation.find(@signature.signature_request.consultation_id)
    end

    # O pedido do laudo assinado, se quem lê o alcança; senão o mesmo 404.
    def laudo_request
      @laudo_request = RegulationRequest.joins(:laudo).find_by(regulation_laudos: { id: @signature.document_id })
      not_found unless @laudo_request&.laudo_reader?(Current.user)
    end

    def not_found = render(json: { error: "not_found" }, status: :not_found)

    def authorize_read
      return CareRegulation::Trail.person_viewed!(user: Current.user, patient_id: @laudo_request.patient_id) if @laudo_request

      if policy.care?
        grant = ClinicalRecord::Access.for_consultation(user: Current.user, consultation: @consultation)
        return ClinicalRecord::Trail.viewed!(patient: @consultation.patient, user: Current.user, grant: grant) if grant.allowed?
        unless policy.manage? && ADMIN_ACTIONS.include?(action_name)
          return forbid(grant.reason == :out_of_context ? "opening_required" : grant.reason.to_s)
        end
      end

      administrative_read
    end

    # Igual à leitura administrativa da consulta do 19a
    # (ClinicalRecordConsultationsController#show): a linha e a trilha juntas.
    def administrative_read
      return forbid("missing_role") unless ADMIN_ACTIONS.include?(action_name)
      return render(json: { error: "mfa_required" }, status: :unauthorized) unless reauthenticated_recently?

      grant = ClinicalRecord::Access::Grant.new(kind: :administrative, opening: nil, reason: nil)
      ApplicationRecord.transaction do
        ClinicalRecordAdministrativeRead.create!(user: Current.user, patient: @consultation.patient, consultation: @consultation)
        ClinicalRecord::Trail.viewed!(patient: @consultation.patient, user: Current.user, grant: grant,
                                      consultation_id: @consultation.id)
      end
    end
  end
end
