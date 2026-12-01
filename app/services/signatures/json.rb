# app/services/signatures/json.rb
# Formas do contrato do 19b (contrato §3–§6). O provider sai como gravado
# (inclusive `simulated`).
module Signatures
  module Json
    module_function

    def certificate(certificate, now: Time.current)
      { id: certificate.id, provider: certificate.provider, issuer: certificate.info.issuer_name,
        serial_number: certificate.serial_number, not_after: certificate.not_after.iso8601, status: certificate.status,
        expires_in_days: certificate.expires_in_days(now) }
    end

    def session(session)
      return { active: false } unless session

      { active: true, expires_at: session.expires_at.iso8601, provider: session.provider }
    end

    # <signature> (contrato §6). O CPF só mascarado; o conteúdo é o JSON
    # canônico; signer_name = nome cadastrado do autor (§13). provider sempre e
    # simulated SEMPRE booleano (R5).
    def signature(signature)
      { id: signature.id, document_type: DocumentTypes.api(signature.document_type), document_id: signature.document_id,
        signed_at: signature.signed_at.iso8601, signer_name: Screenings::Json.staff_name(signature.signature_request.author_user),
        signer_cpf_masked: CitizenIdentity::Cpf.mask(signature.signer_cpf), policy: signature.policy,
        provider: signature.provider, simulated: signature.simulated?,
        verification: signature.last_verification, verification_reasons: signature.last_verification_reasons,
        verified_at: signature.last_verification_at.iso8601, content: JSON.parse(signature.canonical_json) }
    end

    # <request> (contrato §5, §13), sem N+1: consultas, adendos, documentos
    # clínicos, laudos e laudos de regulação numa consulta cada. reason_code só quando há; patient_display_name pode ser nulo.
    def requests(rows)
      consultations = Consultation.where(id: rows.map(&:consultation_id)).includes(:patient).index_by(&:id)
      addendum_ids = rows.select { |row| row.document_type == "ConsultationAddendum" }.map(&:document_id)
      addenda = ConsultationAddendum.where(id: addendum_ids).pluck(:id, :created_at).to_h
      document_ids = rows.select { |row| row.document_type == "ClinicalDocument" }.map(&:document_id)
      # O documento do CAPS (módulo 31) não tem consulta: o paciente vem do documento.
      documents = ClinicalDocument.where(id: document_ids).select(:id, :issued_at, :patient_id).includes(:patient).index_by(&:id)
      # ADR 0037: laudo sem consulta — o paciente vem da requisição; a data, da liberação.
      lab_ids = rows.select { |row| row.document_type == "LabReport" }.map(&:document_id)
      labs = LabReport.where(id: lab_ids).includes(lab_requisition: :patient).index_by(&:id)
      # Módulo 26b: o laudo de regulação tem a consulta do pedido (o paciente vem
      # dela); a data é a do pedido (requested_at), sem ler as colunas cifradas do laudo.
      laudo_ids = rows.select { |row| row.document_type == "RegulationLaudo" }.map(&:document_id)
      laudos = RegulationRequest.joins(:laudo).where(regulation_laudos: { id: laudo_ids })
                                .pluck("regulation_laudos.id", :requested_at).to_h
      rows.map do |row|
        consultation = consultations[row.consultation_id]
        finalized_at = case row.document_type
                       when "Consultation" then consultation&.finalized_at
                       when "ConsultationAddendum" then addenda[row.document_id]
                       when "LabReport" then labs[row.document_id]&.created_at
                       when "RegulationLaudo" then laudos[row.document_id]
                       else documents[row.document_id]&.issued_at # ClinicalDocument: a emissão
                       end
        { id: row.id, document_type: DocumentTypes.api(row.document_type), document_id: row.document_id,
          consultation_id: row.consultation_id,
          patient_display_name: consultation&.patient&.display_name || labs[row.document_id]&.lab_requisition&.patient&.display_name ||
                                documents[row.document_id]&.patient&.display_name,
          finalized_at: finalized_at&.iso8601, status: row.status, reason_code: row.reason_code, attempts: row.attempts }
          .tap { |item| item.delete(:reason_code) if item[:reason_code].nil? }
      end
    end
  end
end
