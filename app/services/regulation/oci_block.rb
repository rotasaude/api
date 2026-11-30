# O secundário de OCI ainda em andamento fica fora do BPA-I (módulo 26b; Task
# 10; contrato §6–§7; Q23, Q41; pré-voo A-n6, A-n7; Portaria SAES 1.640/2024,
# art. 12 — sem cobrança dupla): o realizado vai na APAC da OCI encerrada
# `concluded` (Task 12). A ligação é uma por solicitado (PerformedLink), mas o
# bloqueio cobre TODO realizado do paciente (ligado ou não, em qualquer
# estabelecimento) cujo código é de um secundário de OCI ativa, com a data na
# validade da autorização vigente, até a quantidade solicitada. Alocação
# simulada (fix round 3), em Ruby, por paciente e código:
#   - vagas: as unidades (quantity) de cada secundário de OCI ativa, na
#     validade da autorização vigente dele;
#   - os realizados `recorded` na união das validades, pela ordem de
#     realização (performed_on, created_at, id), tomam vagas livres de
#     secundários cuja validade cobre a data, preferindo a validade que termina
#     antes;
#   - quantidade n ocupa até n unidades; bloqueado se ocupou ao menos uma
#     (ESCOLHA: parte que cabe já bloqueia o realizado inteiro — a APAC é única
#     e o excedente não pode ir ao BPA-I em dobro);
#   - Q42: o realizado LIGADO a um solicitado de OCI encerrada `not_concluded`
#     segue em BPA-I e não ocupa vaga de outra OCI ativa (fica fora da
#     simulação).
# OCI ativa:
#   - pedido `oci` não encerrado `not_concluded` (art. 15: o feito segue em
#     BPA-I); `concluded` mantém o bloqueio;
#   - autorização vigente (RegulationRequest#current_authorization) existe e
#     não está `review_denied` (§5: "deny: os realizados viram BPA-I").
# `blocks_new?` (Billing::Record, antes do INSERT: o novo entra depois dos
# gravados até a mesma data) e `active?` (Billing::Recalculate, a ordem
# gravada) usam a mesma simulação. Só leitura, sem trava (o fechamento
# recalcula tudo).
# Custo na gravação: uma consulta indexada pelo paciente (sem OCI com o
# código, termina aí).
module Regulation
  module OciBlock
    module_function

    NEW = :new
    OPEN_END = Date.new(9999, 12, 31) # validade sem fim (não ocorre na OCI) ordena por último

    # procedure: PerformedProcedure gravado. -> Boolean
    def active?(procedure)
      return false unless procedure&.patient_id && procedure.id && procedure.status == "recorded"

      slots = slots(procedure.patient_id, procedure.sigtap_code)
      return false if slots.empty?

      allocate(slots, recorded(procedure.patient_id, procedure.sigtap_code, slots)).fetch(procedure.id, false)
    end

    # O realizado ainda não gravado (depois dos gravados até a mesma data). -> Boolean
    def blocks_new?(patient:, sigtap_code:, performed_on:, quantity: 1)
      return false unless patient&.id && sigtap_code.is_a?(String)

      slots = slots(patient.id, sigtap_code)
      return false if slots.empty?

      earlier = recorded(patient.id, sigtap_code, slots).take_while { |_, on, _| on <= performed_on }
      allocate(slots, earlier + [ [ NEW, performed_on, quantity ] ]).fetch(NEW)
    end

    # As vagas: [unidades, validade] de cada secundário de OCI ativa com o código.
    def slots(patient_id, code)
      RegulationRequestedProcedure.secondary.joins(:regulation_request)
                                  .where(sigtap_code: code, regulation_requests: { patient_id: patient_id, authorization_kind: "oci" })
                                  .where("regulation_requests.oci_outcome IS DISTINCT FROM 'not_concluded'")
                                  .preload(:regulation_request).to_a.filter_map do |row|
        current = row.regulation_request.current_authorization
        next unless current && current.stage != "review_denied"

        range = window(current)
        range && [ row.quantity, range ]
      end
    end

    # [[id, performed_on, quantity]] na união das validades, pela ordem de
    # realização, sem os ligados a OCI encerrada not_concluded (Q42).
    def recorded(patient_id, code, slots)
      from = slots.map { |_, range| range.begin }.min
      ends = slots.map { |_, range| range.end }
      span = ends.include?(nil) ? (from..) : (from..ends.max)
      released = RegulationRequestedProcedure.joins(:regulation_request)
                                             .where(regulation_requests: { patient_id: patient_id, oci_outcome: "not_concluded" })
                                             .where.not(performed_procedure_id: nil).select(:performed_procedure_id)
      PerformedProcedure.recorded.where(patient_id: patient_id, sigtap_code: code, performed_on: span)
                        .where.not(id: released)
                        .order(:performed_on, :created_at, :id).pluck(:id, :performed_on, :quantity)
    end

    # -> { chave => bloqueado? }
    def allocate(slots, items)
      free = slots.map { |units, range| [ range, units ] }.sort_by { |range, _| range.end || OPEN_END }
      items.to_h do |key, on, quantity|
        wanted = quantity
        free.each do |slot|
          break if wanted.zero?
          next unless slot[1].positive? && slot[0].cover?(on)

          taken = [ slot[1], wanted ].min
          slot[1] -= taken
          wanted -= taken
        end
        [ key, wanted < quantity ]
      end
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

    private_class_method :slots, :recorded, :allocate
  end
end
