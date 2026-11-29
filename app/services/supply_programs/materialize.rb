# A finalização grava o bloco `supply_programs` do rascunho (módulo 27;
# contrato §3; Valor 5, D4; Q7; pré-voo A14–A16). Roda no Consultations::Finalize,
# depois do DentalCare::Materialize e antes do finalized; quem chama travou
# atendimento, consulta e paciente, e leu o interruptor e as regras fora da
# transação. Aqui: trava as inscrições do paciente (por id), revalida as
# linhas (DraftInput, com as regras e o "hoje" de agora: validade, CID,
# inscrição não encerrada, cota recalculada) e, por linha, num savepoint:
# `open` → inscrição `active` (`origin: consultation`); `renew` → perfil, CID,
# validade, cota e `renewed_in_consultation_id` novos, de volta a `active`;
# `close` → `closed` com `closed_in_consultation_id`. `version` sobe 1 em
# todo UPDATE (A16). Um supply_enrollment_events e um evento de domínio por
# linha, só com ids. Outra ativa do programa no índice único parcial (a
# farmácia, por exemplo) → `enrollment_exists`: o savepoint desfaz a linha
# sem abortar a transação de quem chama (A15), que devolve a falha com rollback.
module SupplyPrograms
  module Materialize
    UNIQUE_ACTIVE = "idx_supply_enrollments_one_active".freeze

    module_function

    # -> nil | Result.fail(<erro>, details: { path: })
    def call(consultation:, patient:, by:, rules:, now: Time.current)
      lines = Array(consultation.draft_items["supply_programs"])
      return nil if lines.empty?

      SupplyEnrollment.where(patient_id: patient.id).order(:id).lock.pluck(:id)
      # O mesmo instante da gravação: a validade é revalidada no dia de `now`, no fuso da cidade.
      checked = DraftInput.call(lines, consultation: consultation, rules: rules, on: now.in_time_zone.to_date)
      return checked if checked.failure?

      checked.payload[:items].each_with_index do |line, index|
        failure = apply(line, index, consultation: consultation, patient: patient, by: by, now: now)
        return failure if failure
      end
      nil
    end

    def apply(line, index, consultation:, patient:, by:, now:)
      SupplyEnrollment.transaction(requires_new: true) do
        enrollment, kind = case line["action"]
                           when "open" then [ open!(line, consultation, patient, by, now), "opened" ]
                           when "renew" then [ renew!(line, consultation, now), "renewed" ]
                           else [ close!(line, consultation), "closed" ]
                           end
        SupplyEnrollmentEvent.create!(supply_enrollment: enrollment, kind: kind, origin: "consultation", consultation: consultation,
                                      user: by, at: now)
        DomainEvents.publish("supply_enrollment.#{kind}", supply_enrollment_id: enrollment.id, consultation_id: consultation.id, user_id: by.id)
      end
      nil
    rescue ActiveRecord::RecordNotUnique => e
      raise unless e.message.include?(UNIQUE_ACTIVE)

      Result.fail(:enrollment_exists, details: { path: "#{DraftInput::ROOT}[#{index}].program" })
    end

    def open!(line, consultation, patient, by, now)
      SupplyEnrollment.create!(patient: patient, program: line["program"], status: "active", origin: "consultation",
                               opened_in_consultation: consultation, opened_by_user: by, activated_at: now, **clinical(line))
    end

    def renew!(line, consultation, now)
      enrollment = SupplyEnrollment.find(line["enrollment_id"])
      enrollment.update!(status: "active", renewed_in_consultation: consultation, activated_at: now, version: enrollment.version + 1,
                         **clinical(line))
      enrollment
    end

    def close!(line, consultation)
      enrollment = SupplyEnrollment.find(line["enrollment_id"])
      enrollment.update!(status: "closed", closed_in_consultation: consultation, version: enrollment.version + 1)
      enrollment
    end

    def clinical(line)
      { cid10: line["cid10"], profile: line["profile"], valid_until: Date.iso8601(line["valid_until"]), quotas: line["quotas"],
        preferred_unit_id: line["preferred_unit_id"], override_reason: line["override_reason"] }
    end

    private_class_method :apply, :open!, :renew!, :close!, :clinical
  end
end
