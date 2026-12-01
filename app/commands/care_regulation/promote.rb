# Os rascunhos de regulação valem na finalização e no adendo (ADR 0044;
# contrato §3, §13 G4, G10, G12 #3–#5; plano do api, Desvio 1). Roda DENTRO da
# transação do chamador (Consultations::Finalize / AddAddendum, que já
# travaram a consulta e leram o interruptor fora do savepoint) e trava os
# `draft` da consulta em ordem (created_at, id).
#
# Cada rascunho é revalidado como no SaveDraft, na data de hoje e pelo CBO
# ATUAL da consulta (a designação a outro profissional muda o CBO; a lista do
# enfermeiro pode ter mudado): Targets.resolve → Requesters.check →
# Diagnosis.check. O que não vale mais NUNCA recusa (G4): fica intocado em
# `draft` (mesma versão, sem andamento, sem evento) e volta em `not_sent` com
# o índice na ordem acima, o id, o motivo e o path — nunca alvo, diagnóstico
# nem justificativa. O que vale vira `pending` (ou `external` com
# state_regulated), com o evento `regulation_request.created` (só ids).
#
# Módulo 26b (contrato §3; pré-voo A-c17): o rascunho por laudo (apac, oci,
# aih) exige `apac` (o interruptor care_regulation_apac, lido pelo chamador
# fora da transação); sem ele fica em `draft` e volta em `not_sent` com
# invalid_target, path authorization_kind. Com ele: Targets.resolve com o
# `kind` → quem pede (LaudoRequest, Q34) → Diagnosis.check → LaudoRules sobre o
# laudo e os procedimentos guardados, na release de hoje (fuso da cidade). A
# promoção não muda o laudo.
#
# Task 15 (Q10, Q12; A-c17): cada laudo promovido abre o pedido de assinatura
# (Signatures::OpenRequest, com `signing` = digital_signature lido pelo
# chamador fora da transação): sem certificado ativo do solicitante → :manual
# (nada; o PDF sai para assinar à mão, Task 13). Paciente sem CPF → não abre (o
# $defs/patient do esquema exige CPF): o laudo sai impresso e é assinado à mão.
module CareRegulation
  module Promote
    module_function

    # -> Result.ok(count:, not_sent: [ { index:, id:, error:, path: } ])
    # `dental_care` (O40) e `apac` (26b): os interruptores lidos pelo chamador fora da transação.
    # `signing` (26b, Task 15): o digital_signature utilizável, para abrir a assinatura do laudo.
    def call(consultation:, by:, addendum: nil, now: Time.current, dental_care: false, apac: false, signing: false)
      drafts = RegulationRequest.where(consultation_id: consultation.id, status: "draft").order(:created_at, :id).lock.to_a
      count = 0
      not_sent = []
      drafts.each_with_index do |draft, index|
        target = revalidate(draft, consultation, now, dental_care, apac)
        if target.is_a?(Result)
          not_sent << { index: index, id: draft.id, error: target.reason.to_s, path: target.details[:path] }.compact
          next
        end

        promote!(draft, target, consultation, by, addendum, now)
        open_signature!(draft, now, signing) if LaudoRequest.laudo_kind?(draft.authorization_kind)
        count += 1
      end
      Result.ok(count: count, not_sent: not_sent)
    end

    # -> Target | Result (recusa, com path).
    def revalidate(draft, consultation, now, dental_care, apac)
      kind = draft.authorization_kind
      laudo = LaudoRequest.laudo_kind?(kind)
      return Result.fail(:invalid_target, details: { path: "authorization_kind" }) if laudo && !apac

      today = now.in_time_zone.to_date
      resolved = Targets.resolve(type: draft.target_type, code: draft.target_code, on: today, kind: kind)
      return resolved if resolved.failure?

      target = resolved.payload.fetch(:target)
      cbo = consultation.cbo_code
      if laudo
        refused = LaudoRequest.requester_refusal(cbo: cbo, consultation_kind: consultation.kind)
        return refused if refused
      elsif Requesters.check(cbo: cbo, target: target) != :ok
        return Result.fail(:cbo_not_allowed, details: { path: "target_code" })
      end

      diagnosis = Diagnosis.check(cbo: cbo, cid10: draft.cid10, ciap2: draft.ciap2, dental_care: dental_care)
      return diagnosis if diagnosis.failure?
      return target unless laudo

      rules = LaudoRequest.check(kind: kind, target_code: target.code, cid10: diagnosis.payload[:cid10],
                                 laudo: LaudoRequest.stored_laudo(draft), procedures: LaudoRequest.stored_procedures(draft),
                                 release: Terminology::Sigtap.release_in_force(now)) # Q56/Q57: a release do ato, a do canônico
      rules.failure? ? rules : target
    end

    def promote!(draft, target, consultation, by, addendum, now)
      to = draft.state_regulated ? "external" : "pending"
      changes = { requested_at: now, due_on: Deadlines.due_on(requested_at: now, color: draft.suggested_color),
                  target_name: target.name, requester_user_id: by.id, requester_cbo: consultation.cbo_code,
                  addendum_id: addendum&.id }
      promoted = Transition.call(request: draft, to: to, by: by, changes: changes, event: "created")
      # Sem versão esperada, Transition só falha por erro de programação: nunca conta.
      raise ArgumentError, "promoção recusada: #{promoted.reason}" unless promoted.ok?
    end
    # O laudo relido depois da promoção (o autor do pedido é o solicitante de agora).
    def open_signature!(draft, now, signing)
      return unless signing

      laudo = RegulationLaudo.find_by(regulation_request_id: draft.id)
      Regulation::LaudoSignature.open(laudo, now: now, usable: signing) if laudo
    end
    private_class_method :revalidate, :promote!, :open_signature!
  end
end
