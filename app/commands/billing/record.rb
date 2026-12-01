# Gravação do procedimento realizado (ADR 0039; spec §5.1–§5.3; contrato §3).
# Sempre grava: a crítica vai nos campos (Billing::Critic, lida fora da
# transação). A competência do estabelecimento é travada FOR SHARE antes do
# INSERT (Billing::Periods). Data: hoje ou antes, até o 1º dia da
# competência de 3 meses antes (BPA 04.13). Ordem das recusas: código,
# quantidade, data, CID, caráter. `insert!` é o caminho sem validação de
# entrada (laboratório, Billing::FromLab; TFD, Billing::FromTfd; CAPS,
# Billing::FromPsychosocial — a BPA-C da ação de equipe vem com patient: nil;
# urgência, Billing::FromUrgency; bolsa de estomia, Billing::FromSupply).
#
# Módulo 26b (Task 10; Q10, Q41; pré-voo A-c7, A-c14, A-n6): `insert!` liga o
# realizado à autorização por laudo (Regulation::PerformedLink). O candidato
# e oci_secondary_active (Regulation::OciBlock.blocks_new?: secundário de OCI
# ativa na validade, até a quantidade solicitada, ligado ou não) são lidos
# antes da crítica; na transação, depois da competência (FOR SHARE), trava
# pedido → solicitado, confere de novo e grava a ligação no INSERT
# (regulation_authorization_id e o número, quando a autorização já o tem) e
# marca o solicitado (a reserva migra; a AIH fecha a validade). Ligado por
# outro no meio: grava sem ligar (o bloqueio não depende da ligação).
module Billing
  module Record
    CODE = /\A\d{10}\z/
    DATE = /\A\d{4}-\d{2}-\d{2}\z/
    WINDOW_MONTHS = 3

    module_function

    def call(patient:, establishment:, professional:, source:, params:, recorded_by:, cbo_code: nil, attendance: nil, consultation: nil,
             today: Time.zone.today)
      code = params["sigtap_code"]
      return Result.fail(:invalid_sigtap_code) unless code.is_a?(String) && code.match?(CODE)

      quantity = params["quantity"]
      return Result.fail(:invalid_quantity) unless quantity.is_a?(Integer) && PerformedProcedure::QUANTITY.cover?(quantity)

      on = date(params["performed_on"])
      return Result.fail(:invalid_date) unless on && on <= today && on >= (today << WINDOW_MONTHS).beginning_of_month

      cid = cid10(params["cid10"])
      return Result.fail(:invalid_cid10) if cid == :invalid

      character = params["character"].nil? ? "elective" : params["character"]
      return Result.fail(:invalid_character) unless PerformedProcedure::CHARACTERS.include?(character)

      procedure = insert!(patient: patient, establishment: establishment, professional: professional,
                          cbo_code: cbo_code || Staff.cbo_for(professional, establishment), source: source, performed_on: on,
                          sigtap_code: code, quantity: quantity, cid10: cid, character: character, recorded_by: recorded_by,
                          attendance: attendance, consultation: consultation)
      Result.ok(procedure: procedure)
    end

    def insert!(patient:, establishment:, professional:, cbo_code:, source:, performed_on:, sigtap_code:, quantity:, cid10:, character:,
                recorded_by:, attendance: nil, consultation: nil, lab_report_item: nil, tfd_allowance: nil, tfd_leg: nil,
                psychosocial_action: nil, urgency_encounter: nil, dispensation_item: nil)
      candidate = Regulation::PerformedLink.for(patient: patient, establishment: establishment, sigtap_code: sigtap_code,
                                                performed_on: performed_on)
      facts = Critic::Facts.new(establishment: establishment, sigtap_code: sigtap_code, performed_on: performed_on, cbo_code: cbo_code,
                                professional_cns: Staff.cns(professional), cid10: cid10, patient: patient,
                                oci_secondary_active: Regulation::OciBlock.blocks_new?(patient: patient, sigtap_code: sigtap_code,
                                                                                       performed_on: performed_on, quantity: quantity,
                                                                                       establishment: establishment))
      outcome = Critic.call(facts)
      ApplicationRecord.transaction(requires_new: true) do
        period, late = Periods.assign!(establishment, performed_on.strftime("%Y%m"))
        authorization = candidate && Regulation::PerformedLink.lock(candidate, patient: patient, establishment: establishment,
                                                                               sigtap_code: sigtap_code, performed_on: performed_on)
        linked = authorization && candidate
        procedure = PerformedProcedure.create!(
          **establishment.key, patient: patient, professional_user: professional, cbo_code: cbo_code, performed_on: performed_on,
          sigtap_code: sigtap_code, quantity: quantity, cid10: cid10, character: character, source: source, attendance: attendance,
          consultation: consultation, lab_report_item: lab_report_item, tfd_allowance: tfd_allowance, tfd_leg: tfd_leg,
          psychosocial_action: psychosocial_action, urgency_encounter: urgency_encounter, dispensation_item: dispensation_item,
          recorded_by_user: recorded_by,
          instrument: outcome.instrument, billable: outcome.billable, blocking_reasons: outcome.reasons,
          sigtap_competence: outcome.sigtap_competence, sigtap_fallback: outcome.fallback, billing_period: period,
          billing_competence: period&.competence, late: late,
          regulation_authorization_id: authorization&.id, authorization_number: authorization&.number
        )
        Regulation::PerformedLink.mark!(linked, procedure: procedure, authorization: authorization) if linked
        DomainEvents.publish("performed_procedure.recorded", performed_procedure_id: procedure.id, source: source,
                                                              billable: outcome.billable)
        procedure
      end
    end

    def date(value)
      value.is_a?(String) && value.match?(DATE) ? Date.iso8601(value) : nil
    rescue Date::Error
      nil
    end

    # nil (sem CID), o código sem ponto em maiúsculas, ou :invalid (ClinicalTerms.cid10_code).
    def cid10(value) = ClinicalTerms.cid10_code(value)

    private_class_method :date, :cid10
  end
end
