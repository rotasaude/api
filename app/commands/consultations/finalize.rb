# app/commands/consultations/finalize.rb
# Finalizar a consulta (ADR 0031; spec §4): requisitos do registro, e numa
# transação só (savepoint — falha não deixa nada): eventos de problema
# (Patients::ApplyProblemEvent), itens só de acréscimo, finalized, e o
# fechamento do atendimento pelo comando existente (retorno/encaminhamento
# geram o pedido). A consulta vira finalized ANTES do Close: o Close recusa
# rascunho aberto. Ordem de travas: atendimento → consulta → paciente.
# ADR 0032 (decisão do usuário 2026-10-09): com o interruptor utilizável e o
# autor com certificado ativo, o pedido de assinatura nasce AQUI, na mesma
# transação, já pending; o SignJob (fila signatures) só entra depois do commit.
# Só uma linha local: finalizar nunca depende do PSC nem do signer.
# Módulo 26a (ADR 0044; contrato §3, §13 G4, G12 #3/#4): com o interruptor
# care_regulation utilizável (lido aqui fora), os rascunhos de regulação valem
# depois do finalized e antes do Close (CareRegulation::Promote, na mesma
# transação); o que deixou de valer fica em draft e volta em
# `regulation_not_sent` (a chave só existe com o interruptor utilizável). O
# "encaminhado" sem unidade conta os rascunhos presentes, enviados ou não.
# Módulo 26b (pré-voo A-c17): o care_regulation_apac também é lido aqui fora e
# vai ao Promote (`apac:`); o rascunho por laudo sem ele fica em draft. O
# digital_signature (`signing`, já lido fora) também vai: a Task 15 abre ali a
# assinatura de cada laudo promovido.
# Módulo 28 (ADR 0046; contrato §4, §16 O7, O8, O22): na consulta odontológica
# os requisitos são os do DentalCare::Requirements (todas as recusas em
# `problems`, a primeira em `reason`/`path`); a gravação do odontograma, do
# plano e das especialidades é do DentalCare::Materialize, antes do
# finalized. Travas: atendimento → consulta → paciente → planos abertos do
# paciente (por id) → pedidos de prótese citados (por id).
# Módulo 32a (ADR 0050; contrato §7, §14 Q10; plano, Desvio 14): a consulta
# `urgency` finaliza com `{}` — corpo com `outcome` → invalid_request
# `outcome` —, sem tipo de atendimento, sem exigir o nome do provisório, e NÃO
# fecha o atendimento (quem fecha é o desfecho, Urgency::RecordOutcome); nada
# vai ao LEDI (Ledi::ConsultationFichaJob.enqueue_for a exclui).
# Módulo 27 (contrato §3; Valor 5, D4; pré-voo A14, A15): na consulta
# `general` com linhas em `supply_programs`, o interruptor é lido aqui fora
# (desligado → feature_disabled antes da transação; a consulta segue
# rascunho) e as regras de cota também; o SupplyPrograms::Materialize roda
# depois do dental e antes do finalized, e a falha volta com rollback.
# Travas: atendimento → consulta → paciente → inscrições do paciente (por id).
module Consultations
  class Finalize
    OUTCOME_KEYS = %w[outcome referral_unit_id referral_note].freeze

    def self.call(consultation:, outcome_params:, by:)
      if consultation.urgency? && outcome_params.present?
        return Result.fail(:invalid_request, details: { path: "outcome" })
      end

      outcome = normalize(outcome_params)
      # O37: lido fora da transação.
      return Result.fail(:feature_disabled, details: { feature: DentalCare::Gate::KEY }) if consultation.dental? && !DentalCare::Gate.usable?(Current.city)

      # Fora da transação: nenhuma leitura de interruptor dentro do savepoint (OpenRequest).
      signing = Signatures::Gate.usable?(Current.city)
      tracking = Exams::Gate.usable?(Current.city)
      regulating = CareRegulation::Gate.usable?(Current.city)
      dental_care = DentalCare::Gate.usable?(Current.city)
      apac = regulating && Regulation::ApacGate.usable?(Current.city)
      supplying = SupplyPrograms::Gate.usable?(Current.city)
      return Result.fail(:feature_disabled, details: { feature: SupplyPrograms::Gate::KEY }) if supply_lines?(consultation) && !supplying

      supply_rules = SupplyPrograms::DraftInput.active_rules if supplying
      result = nil
      ApplicationRecord.transaction(requires_new: true) do
        attendance = Attendance.lock.find(consultation.attendance_id)
        consultation.lock!
        next result = Result.fail(:not_author) unless consultation.author_user_id == by.id
        next result = Result.fail(:not_draft) unless consultation.draft?

        patient = Patient.lock.find(consultation.patient_id)
        ready = consultation.dental? ? dental_requirements(consultation, patient, regulating) : requirements(consultation, patient)
        next result = ready if ready.failure?

        failure = materialize!(consultation, patient, by, tracking: tracking)
        if failure
          result = failure
          raise ActiveRecord::Rollback
        end
        DentalCare::Materialize.call(consultation: consultation, patient: patient, by: by) if consultation.dental?
        failure = supply_programs!(consultation, patient, by, supplying, supply_rules)
        if failure
          result = failure
          raise ActiveRecord::Rollback
        end
        consultation.update!(status: "finalized", finalized_at: Time.current, draft_items: {})
        if regulating
          promoted = CareRegulation::Promote.call(consultation: consultation, by: by, dental_care: dental_care, apac: apac,
                                                  signing: signing)
        end
        regulation = promoted && (promoted.payload[:count] + promoted.payload[:not_sent].size)
        closed = close(consultation, attendance, outcome, by, regulation)
        if closed.failure?
          result = closed
          raise ActiveRecord::Rollback
        end
        Signatures::OpenRequest.call(consultation, usable: signing)
        DomainEvents.publish("consultation.finalized", consultation_id: consultation.id, attendance_id: attendance.id)
        if consultation.dental?
          DomainEvents.publish("dental_consultation.finalized", consultation_id: consultation.id, attendance_id: attendance.id)
        end
        # ADR 0031 (spec §6): a ficha nasce na finalização (o job relê tudo).
        Ledi::ConsultationFichaJob.enqueue_for(consultation)
        payload = { consultation: consultation, attendance: closed.payload[:attendance],
                    appointment_request: closed.payload[:appointment_request] }
        payload[:regulation_not_sent] = promoted.payload[:not_sent] if promoted
        result = Result.ok(payload)
      end
      consultation.reload if result.failure?
      result
    end

    def self.supply_lines?(consultation)
      consultation.kind == "general" && Array(consultation.draft_items["supply_programs"]).any?
    end

    # Devolve nil, ou o Result de falha. Linhas que chegaram depois da leitura
    # do interruptor (desligado) também recusam.
    def self.supply_programs!(consultation, patient, by, supplying, rules)
      return nil unless supply_lines?(consultation)
      return Result.fail(:feature_disabled, details: { feature: SupplyPrograms::Gate::KEY }) unless supplying

      SupplyPrograms::Materialize.call(consultation: consultation, patient: patient, by: by, rules: rules)
    end

    # A urgência não fecha o atendimento: devolve o atendimento ainda in_care.
    def self.close(consultation, attendance, outcome, by, regulation)
      return Result.ok(attendance: attendance) if consultation.urgency?

      Attendances::Close.call(attendance: attendance, outcome: outcome["outcome"], referral_unit_id: outcome["referral_unit_id"],
                              referral_note: outcome["referral_note"], by: by, regulation: regulation)
    end

    def self.requirements(consultation, patient)
      items = consultation.draft_items
      return Result.fail(:no_problem_evaluated) if Array(items["evaluated_problems"]).empty?
      return Result.fail(:no_conduct) if Array(items["conducts"]).empty?
      return Result.fail(:assessment_or_plan_required) if consultation.assessment.blank? && consultation.plan.blank?
      # Urgência: o provisório (sem nome) é atendido normalmente; sem tipo de atendimento.
      return Result.fail(:patient_name_missing) if patient.full_name.blank? && !(consultation.urgency? && patient.unidentified)
      unless consultation.urgency? || Ledi::ConsultationMapping.care_type?(consultation.care_type)
        return Result.fail(:invalid_care_type)
      end

      physician = Ledi::ConsultationMapping.cid10_allowed?(consultation.cbo_code)
      # Como no ItemsInput: não médico avalia/resolve CID-10 já na lista; só
      # não registra CID-10 novo (add) nem justificativa de exame.
      Array(items["evaluated_problems"]).each_with_index do |item, index|
        if item["action"] == "add" && item["terminology"] == "cid10" && !physician
          return Result.fail(:cid10_not_allowed_for_cbo, details: { index: index })
        end
      end
      Array(items["exam_requests"]).each_with_index do |exam, index|
        if exam["cid10_justification"] && !physician
          return Result.fail(:cid10_not_allowed_for_cbo, details: { index: index })
        end
      end
      # Decisão do usuário 2026-10-08: a ficha de não médico omite os problemas
      # CID-10, e o layout exige ao menos um problemasCondicoes
      # (dicionario-fai.html #28, mínimo 1) — sem CIAP-2 avaliado ela sairia vazia.
      if !physician && Array(items["evaluated_problems"]).none? { |item| item["terminology"] == "ciap2" }
        return Result.fail(:ciap2_required_for_cbo)
      end
      Result.ok
    end

    def self.dental_requirements(consultation, patient, regulating)
      DentalCare::Plans.lock!(patient)
      ids = Array(consultation.draft_items.dig("dental", "procedures")).filter_map { |p| p["prosthesis_order_id"] }.uniq.sort
      DentalProsthesisOrder.where(id: ids).order(:id).lock.to_a if ids.any?
      problems = DentalCare::Requirements.call(consultation, patient, regulating: regulating)
      return Result.ok if problems.empty?

      Result.fail(problems.first[:error].to_sym, details: { path: problems.first[:path], problems: problems })
    end

    # Devolve nil, ou o Result de falha (com o índice do problema).
    def self.materialize!(consultation, patient, by, tracking: false)
      today = Time.zone.today
      items = consultation.draft_items
      Array(items["evaluated_problems"]).each_with_index do |item, index|
        applied = Patients::ApplyProblemEvent.call(
          patient: patient, action: item["action"], by: by, source: { consultation: consultation },
          terminology: item["terminology"], code: item["code"], release_id: item["release_id"],
          problem: item["problem_id"] && PatientProblem.find_by(id: item["problem_id"]),
          onset_on: item["onset_on"] && Date.iso8601(item["onset_on"]), onset_precision: item["onset_precision"], on: today
        )
        return Result.fail(applied.reason, details: { index: index }) if applied.failure?

        record_problem!(consultation, applied.payload[:problem], item["action"])
      end
      Array(items["conducts"]).each { |code| ConsultationConduct.create!(consultation: consultation, code: code, action: "add") }
      Array(items["exam_requests"]).each do |exam|
        ConsultationExamRequest.create!(consultation: consultation, sigtap_code: exam["sigtap_code"],
                                        sigtap_competence: exam["sigtap_competence"],
                                        cid10_justification: exam["cid10_justification"], status: "requested",
                                        priority: exam["priority"] || (consultation.urgency? ? "urgent" : "routine"))
      end
      if tracking
        Exams::FromConsultation.open!(consultation: consultation, requests: consultation.exam_requests.where(status: "requested").order(:created_at, :id).to_a)
      end
      nil
    end

    def self.record_problem!(consultation, problem, action, addendum: nil)
      ConsultationProblem.create!(consultation: consultation, addendum: addendum, patient_problem: problem, action: action,
                                  terminology: problem.terminology, code: problem.code,
                                  terminology_release_id: problem.terminology_release_id, status_after: problem.status,
                                  onset_on: problem.onset_on, onset_precision: problem.onset_precision,
                                  resolved_on: problem.resolved_on)
    end

    def self.normalize(params)
      params = params.to_unsafe_h if params.respond_to?(:to_unsafe_h)
      params.is_a?(Hash) ? params.deep_stringify_keys.slice(*OUTCOME_KEYS) : {}
    end
    private_class_method :close, :supply_lines?, :supply_programs!, :requirements, :dental_requirements, :materialize!, :normalize
  end
end
