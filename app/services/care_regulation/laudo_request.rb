# O pedido por laudo (APAC, OCI e AIH; módulo 26b, contrato §3) visto pelos
# comandos do 26a (SaveDraft, Promote, Complement):
# - quem pede (Q34): só o CBO que registra CID-10 na consulta
#   (Consultations::ItemsInput.cid10_allowed?: médico; dentista na consulta
#   odontológica); o resto → cid10_not_allowed_for_cbo, path laudo.cid10. Para
#   o pedido por laudo esta regra substitui o Requesters.check (o laudo exige o
#   CID-10 principal, Q6);
# - a release SIGTAP de "hoje" (Terminology::Sigtap.release_for, com o fallback
#   para a anterior; o Time.zone é o da cidade na conexão dela);
# - o laudo e os procedimentos guardados, na forma de entrada do LaudoRules.
module CareRegulation
  module LaudoRequest
    module_function

    def laudo_kind?(kind) = Regulation::ApacCatalog::LAUDO_KINDS.include?(kind)

    # -> nil | Result (recusa)
    def requester_refusal(cbo:, consultation_kind:)
      return nil if Consultations::ItemsInput.cid10_allowed?(cbo, consultation_kind)

      Result.fail(:cid10_not_allowed_for_cbo, details: { path: "laudo.cid10" })
    end

    def release(today = Time.zone.today) = Terminology::Sigtap.release_for(today.strftime("%Y%m"))

    # O LaudoRules sobre o laudo e os procedimentos enviados (ou, ausentes, os guardados no pedido).
    # release: a SIGTAP já escolhida (a em vigor no ato: promoção ou complemento, Q56/Q57); ausente, a de `today`.
    def check(kind:, target_code:, cid10:, laudo:, procedures:, today: Time.zone.today, release: nil)
      Regulation::LaudoRules.check(kind: kind, target_code: target_code, cid10: cid10, laudo: laudo, procedures: procedures,
                                   release: release || self.release(today))
    end

    def stored_laudo(request)
      laudo = request.laudo
      laudo && { "clinical_summary" => laudo.clinical_summary, "cid_secondary" => laudo.cid_secondary, "findings" => laudo.findings,
                 "character" => laudo.character, "clinic" => laudo.clinic }
    end

    def stored_procedures(request)
      request.requested_procedures.map { |row| { "sigtap_code" => row.sigtap_code, "role" => row.role, "quantity" => row.quantity } }
    end
  end
end
