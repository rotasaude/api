# O secundário de OCI ainda em andamento fica fora do BPA-I (módulo 26b; Task
# 10; contrato §6–§7; Q23, Q41; pré-voo A-n6, A-n7; Portaria SAES 1.640/2024,
# art. 12 — sem cobrança dupla): o realizado vai na APAC da OCI encerrada
# `concluded` (Task 12). A ligação é uma por solicitado (PerformedLink), mas o
# bloqueio cobre TODO realizado do paciente (ligado ou não, em qualquer
# estabelecimento) cujo código é de um secundário de OCI ativa, com a data na
# validade da autorização vigente, até a quantidade solicitada — pela ordem
# de realização (performed_on, created_at, id), somando as quantidades. Duas
# ou mais OCIs ativas do paciente com o mesmo secundário cuja validade cobre a
# data somam as vagas (as quantidades), contra os realizados da união das
# validades delas (todas cobrem a data, então a união é um intervalo). OCI
# ativa:
#   - pedido `oci` não encerrado `not_concluded` (art. 15: o feito segue em
#     BPA-I); `concluded` mantém o bloqueio;
#   - autorização vigente (RegulationRequest#current_authorization) existe e
#     não está `review_denied` (§5: "deny: os realizados viram BPA-I").
# `blocks_new?` serve ao Billing::Record antes do INSERT (os já gravados até a
# mesma data ocupam as vagas antes dele); `active?` ao Billing::Recalculate,
# pela ordem gravada. Só leitura, sem trava (o fechamento recalcula tudo).
# Custo na gravação: uma consulta indexada pelo paciente (sem OCI com o
# código, termina aí).
module Regulation
  module OciBlock
    module_function

    # procedure: PerformedProcedure gravado. -> Boolean
    def active?(procedure)
      return false unless procedure&.patient_id && procedure.id && procedure.status == "recorded"

      blocked?(procedure.patient_id, procedure.sigtap_code, procedure.performed_on) do |scope|
        scope.where("(performed_procedures.performed_on, performed_procedures.created_at, performed_procedures.id) < (?, ?, ?)",
                    procedure.performed_on, procedure.created_at, procedure.id)
      end
    end

    # O realizado ainda não gravado. -> Boolean
    def blocks_new?(patient:, sigtap_code:, performed_on:)
      return false unless patient&.id && sigtap_code.is_a?(String)

      blocked?(patient.id, sigtap_code, performed_on) { |scope| scope.where(performed_on: ..performed_on) }
    end

    # earlier: o recorte dos realizados que ocupam as vagas antes deste.
    def blocked?(patient_id, code, performed_on, &earlier)
      covering = RegulationRequestedProcedure.secondary.joins(:regulation_request)
                                             .where(sigtap_code: code, regulation_requests: { patient_id: patient_id, authorization_kind: "oci" })
                                             .where("regulation_requests.oci_outcome IS DISTINCT FROM 'not_concluded'")
                                             .preload(:regulation_request).to_a.filter_map do |row|
        current = row.regulation_request.current_authorization
        next unless current && current.stage != "review_denied"

        range = window(current)
        [ row.quantity, range ] if range&.cover?(performed_on)
      end
      return false if covering.empty?

      ends = covering.map { |_, range| range.end }
      from = covering.map { |_, range| range.begin }.min
      span = ends.include?(nil) ? (from..) : (from..ends.max)
      used = earlier.call(PerformedProcedure.recorded.where(patient_id: patient_id, sigtap_code: code, performed_on: span))
      used.sum(:quantity) < covering.sum(&:first)
    end

    # As datas da validade (competências AAAAMM) | nil sem início. Pública:
    # a negativa da revisão recalcula os realizados nela.
    def window(authorization)
      from = authorization.valid_from_competence
      return nil unless from

      first = Date.strptime(from, "%Y%m")
      until_competence = authorization.valid_until_competence
      until_competence ? first..Date.strptime(until_competence, "%Y%m").end_of_month : first..
    end

    private_class_method :blocked?
  end
end
