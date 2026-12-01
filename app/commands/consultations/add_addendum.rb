# app/commands/consultations/add_addendum.rb
# Adendo de consulta finalizada (ADR 0031; spec §4; contrato §9; Desvio 6): só
# acréscimo, motivo 10–500, texto cifrado (1–20.000). Só da autora (decisão do
# usuário 2026-10-09): outro profissional recebe not_author antes de qualquer
# validação, mesmo com abertura; novos adendos não gravam opening_id. `changes`:
# `evaluated_problems` = eventos novos de problema; `conducts` e
# `exam_requests` = listas FINAIS (só entram em `changes` quando mudam). O
# banco recebe as diferenças como linhas novas (add/remove; requested/
# cancelled); a conduta efetiva nunca fica vazia. Tudo num savepoint.
# ADR 0032 (decisão do usuário 2026-10-09): o pedido de assinatura do adendo
# nasce aqui, na mesma transação (como na finalização; Signatures::OpenRequest).
# Módulo 26a (contrato §13 G4, G12 #3/#5): com o interruptor care_regulation
# utilizável (lido aqui fora), os rascunhos de regulação da consulta valem no
# adendo (CareRegulation::Promote, addendum_id); rascunho inválido nunca trava
# o adendo — fica em draft e volta em `regulation_not_sent`.
# Módulo 26b (pré-voo A-c17): o care_regulation_apac também é lido aqui fora e
# vai ao Promote (`apac:`); o rascunho por laudo sem ele fica em draft. O
# digital_signature (`signing`, já lido fora) também vai: a Task 15 abre ali a
# assinatura de cada laudo promovido.
# Módulo 28 (ADR 0046; contrato §16 O2; Task 8): `changes.dental` só em
# consulta `dental` (senão invalid_changes) e só com `findings` (eventos do
# odontograma com o addendum_id) e `plan_changes.cancel` (item `planned` do
# plano aberto da unidade; o TSB/ASB não cancela); tudo o mais → invalid_changes
# `changes.dental.<chave>`. Cancelar item que não está aberto →
# plan_item_not_open (`changes.dental.plan_changes.cancel[i].item_id`) antes de
# gravar qualquer coisa. Achado e cancelamento não mudam a FAO: não enfileiram
# ConsultationFichaJob (`ficha_changed` false no payload; Task 9 regera a
# partir dele). Ordem de travas: consulta → paciente → planos.
# Módulo 32b (contrato §12 Q8): na consulta `urgency` finalizada, enquanto o
# encontro e o atendimento estão abertos, qualquer médico (225*) com vínculo
# ativo na UPA também escreve (o autor do adendo é ele); conferido antes e de
# novo sob a trava (consulta → encontro FOR SHARE; o desfecho não trava a
# consulta). Fechado, not_author como no 19a. Os rascunhos de regulação da
# consulta só são promovidos pelo adendo da autora (nunca em nome de outro).
module Consultations
  class AddAddendum
    CHANGE_KEYS = %w[evaluated_problems conducts exam_requests dental].freeze

    def self.call(consultation:, by:, reason:, text:, changes: nil)
      return Result.fail(:missing_role) unless by&.has_role?("health_professional")
      author = consultation.author_user_id == by.id
      return Result.fail(:not_author) unless author || evolver?(consultation, by)

      reason = reason.is_a?(String) ? reason.strip : ""
      unless reason.length.between?(ConsultationAddendum::MIN_REASON, ConsultationAddendum::MAX_REASON)
        return Result.fail(:invalid_reason)
      end
      return Result.fail(:text_required) unless text.is_a?(String) && text.strip.present?
      return Result.fail(:text_too_long, details: { field: "text" }) if text.length > Consultation::MAX_TEXT

      changes = normalize(changes)
      return Result.fail(:invalid_changes) unless changes

      if changes.key?("dental")
        return Result.fail(:invalid_changes, details: { path: "changes.dental" }) unless consultation.dental?

        dental = DentalCare::DraftInput.addendum(changes["dental"], consultation: consultation)
        return dental if dental.failure?
        return Result.fail(:feature_disabled, details: { feature: DentalCare::Gate::KEY }) unless DentalCare::Gate.usable?(Current.city)

        changes["dental"] = dental.payload[:stored]
      end

      # Fora da transação: nenhuma leitura de interruptor dentro do savepoint (OpenRequest).
      signing = Signatures::Gate.usable?(Current.city)
      tracking = Exams::Gate.usable?(Current.city)
      regulating = CareRegulation::Gate.usable?(Current.city)
      dental_care = DentalCare::Gate.usable?(Current.city)
      apac = regulating && Regulation::ApacGate.usable?(Current.city)
      result = nil
      ApplicationRecord.transaction(requires_new: true) do
        consultation.lock!
        next result = Result.fail(:not_author) unless author || Urgency::Access.evolver?(by, consultation.attendance, lock: true)
        next result = Result.fail(:not_finalized) unless consultation.finalized?

        patient = Patient.lock.find(consultation.patient_id)
        plan = prepare(consultation, patient, consultation.cbo_code, changes)
        next result = plan if plan.failure?

        plan.payload[:tracking] = tracking

        addendum = ConsultationAddendum.create!(consultation: consultation, author_user: by, text: text, reason: reason,
                                                item_changes: plan.payload[:stored])
        failure = apply!(consultation, patient, addendum, plan.payload, by)
        if failure
          result = failure
          raise ActiveRecord::Rollback
        end
        if regulating && author
          promoted = CareRegulation::Promote.call(consultation: consultation, by: by, addendum: addendum, dental_care: dental_care,
                                                  apac: apac, signing: signing)
        end
        Signatures::OpenRequest.call(addendum, usable: signing)
        DomainEvents.publish("consultation.addendum_added", consultation_id: consultation.id, addendum_id: addendum.id)
        # ADR 0031 (spec §6): mudança estruturada regera (ou vira correção pendente).
        # O `dental` (achado, cancelamento) não muda a FAO: fora desta condição.
        ficha_changed = plan.payload[:stored].except("dental").any?
        Ledi::ConsultationFichaJob.enqueue_for(consultation, reason: "addendum") if ficha_changed
        payload = { addendum: addendum, structured: plan.payload[:stored].any?, ficha_changed: ficha_changed }
        payload[:regulation_not_sent] = promoted.payload[:not_sent] if promoted
        result = Result.ok(payload)
      end
      result
    end

    def self.normalize(changes)
      changes = changes.to_unsafe_h if changes.respond_to?(:to_unsafe_h)
      return {} if changes.nil?
      return nil unless changes.is_a?(Hash)

      changes = changes.deep_stringify_keys
      (changes.keys - CHANGE_KEYS).empty? ? changes : nil
    end

    # Prioridade do exame é fixa na criação (sem mudança por adendo); para mudar, retire o exame e acrescente de novo. Um adendo que só muda `priority` não gera mudança.
    # Valida tudo antes de gravar; devolve as diferenças a gravar e o que fica em `changes`.
    def self.prepare(consultation, patient, cbo, changes)
      today = Time.zone.today
      effective = Effective.call(consultation)
      stored = {}
      plan = { problems: [], conducts_added: [], conducts_removed: [], exams_added: [], exams_removed: [] }

      if changes.key?("evaluated_problems")
        problems = ItemsInput.problems(changes["evaluated_problems"], patient: patient, cbo: cbo, on: today)
        return problems if problems.failure?

        plan[:problems] = problems.payload[:items]
        stored["evaluated_problems"] = plan[:problems] if plan[:problems].any?
      end

      if changes.key?("conducts")
        conducts = ItemsInput.conducts(changes["conducts"])
        return conducts if conducts.failure?

        final = conducts.payload[:items]
        return Result.fail(:no_conduct) if final.empty?

        plan[:conducts_added] = final - effective[:conducts]
        plan[:conducts_removed] = effective[:conducts] - final
        stored["conducts"] = final if (plan[:conducts_added] + plan[:conducts_removed]).any?
      end

      if changes.key?("exam_requests")
        kept = effective[:exam_requests].map { |row| [ row.sigtap_code, row.cid10_justification ] }
        # Módulo 32a (Desvio 14): na urgência o exame sem prioridade nasce urgent;
        # os demais tipos seguem a regra geral (inclusive a odontológica, como antes).
        exams = ItemsInput.exams(changes["exam_requests"], cbo: cbo, on: today, kept: kept,
                                                           kind: consultation.urgency? ? "urgency" : "general")
        return exams if exams.failure?

        final = exams.payload[:items]
        current = effective[:exam_requests].to_h { |row| [ row.sigtap_code, row.cid10_justification ] }
        wanted = final.to_h { |e| [ e["sigtap_code"], e["cid10_justification"] ] }
        plan[:exams_removed] = current.keys.select { |code| !wanted.key?(code) || wanted[code] != current[code] }
        plan[:exams_added] = final.select { |e| !current.key?(e["sigtap_code"]) || plan[:exams_removed].include?(e["sigtap_code"]) }
        stored["exam_requests"] = final if (plan[:exams_added] + plan[:exams_removed]).any?
      end

      if changes["dental"]&.any?
        refused = dental(consultation, patient, changes["dental"])
        return refused if refused

        plan[:dental] = changes["dental"]
        stored["dental"] = changes["dental"]
      end

      Result.ok(plan.merge(stored: stored))
    end

    # Cancelar item do plano: o TSB/ASB não planeja (Desvio 8); o item tem de
    # estar `planned` no plano aberto da unidade (planos travados aqui).
    def self.dental(consultation, patient, dental)
      cancel = dental.dig("plan_changes", "cancel")
      return nil if cancel.blank?
      if Consultations::Cbos.role(consultation.cbo_code) == :auxiliary
        return Result.fail(:auxiliary_cannot_plan, details: { path: "changes.dental.plan_changes" })
      end

      DentalCare::Plans.lock!(patient)
      index = DentalCare::Plans.first_unopen_cancel(consultation, cancel)
      index && Result.fail(:plan_item_not_open, details: { path: "changes.dental.plan_changes.cancel[#{index}].item_id" })
    end

    # Módulo 32b (§12 Q8): na consulta urgency finalizada, com o encontro
    # aberto, qualquer médico (225*) da UPA também escreve (Urgency::Access.evolver?).
    def self.evolver?(consultation, by)
      consultation.urgency? && consultation.finalized? && Urgency::Access.evolver?(by, consultation.attendance)
    end

    # Devolve nil, ou o Result de falha (problema mudou desde a validação).
    def self.apply!(consultation, patient, addendum, plan, by)
      plan[:problems].each_with_index do |item, index|
        applied = Patients::ApplyProblemEvent.call(
          patient: patient, action: item["action"], by: by, source: { addendum: addendum },
          terminology: item["terminology"], code: item["code"], release_id: item["release_id"],
          problem: item["problem_id"] && PatientProblem.find_by(id: item["problem_id"]),
          onset_on: item["onset_on"] && Date.iso8601(item["onset_on"]), onset_precision: item["onset_precision"]
        )
        return Result.fail(applied.reason, details: { index: index }) if applied.failure?

        Finalize.record_problem!(consultation, applied.payload[:problem], item["action"], addendum: addendum)
      end
      plan[:conducts_added].each { |code| ConsultationConduct.create!(consultation: consultation, addendum: addendum, code: code, action: "add") }
      plan[:conducts_removed].each { |code| ConsultationConduct.create!(consultation: consultation, addendum: addendum, code: code, action: "remove") }
      plan[:exams_removed].each do |code|
        previous = consultation.exam_requests.where(sigtap_code: code, status: "requested").order(:created_at, :id).last
        ConsultationExamRequest.create!(consultation: consultation, addendum: addendum, sigtap_code: code,
                                        sigtap_competence: previous.sigtap_competence, status: "cancelled",
                                        priority: previous.priority)
      end
      plan[:exams_removed].each do |code|
        conflict = Exams::FromConsultation.cancel!(consultation: consultation, sigtap_code: code, by: by)
        return conflict if conflict
      end
      created = plan[:exams_added].map do |exam|
        ConsultationExamRequest.create!(consultation: consultation, addendum: addendum, sigtap_code: exam["sigtap_code"],
                                        sigtap_competence: exam["sigtap_competence"],
                                        cid10_justification: exam["cid10_justification"], status: "requested",
                                        priority: exam["priority"] || "routine")
      end
      Exams::FromConsultation.open!(consultation: consultation, requests: created) if plan[:tracking]
      if plan[:dental]
        DentalCare::Materialize.addendum!(consultation: consultation, patient: patient, addendum: addendum, by: by,
                                          findings: plan[:dental]["findings"])
        cancel = plan[:dental].dig("plan_changes", "cancel")
        DentalCare::Plans.cancel_in_addendum!(consultation: consultation, addendum: addendum, cancel: cancel) if cancel
      end
      nil
    end
    private_class_method :normalize, :prepare, :evolver?, :dental, :apply!
  end
end
