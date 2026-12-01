# As APAC de uma remessa (módulo 26b; Task 12; contrato §7; Q10, Q23, Q31, Q41,
# Q43; pré-voo B8, A-c6, N-n9): a seleção e a montagem das
# Regulation::ApacFile::Apac de uma unidade própria numa competência. Só
# leitura, sem trava (o comando serializa pela unidade).
#
# Entram as autorizações `apac`/`oci` do prestador `own` da unidade que são a
# vigente do pedido (RegulationRequest#current_authorization), não liberadas,
# NUMERADAS (`issued`; awaiting_review e review_denied ficam fora, Q43 b), de
# pedido não regulado pelo estado, e:
#   - OCI: encerrada `concluded` com oci_closed_at na competência (fuso da
#     cidade; Q23). A aberta e a `not_concluded` ficam fora (esta vai por
#     BPA-I). Procedimentos: o principal (quantidade 1, com o valor da OCI) e
#     os secundários com valor zerado, cada um com as unidades das vagas DELE
#     na simulação do Regulation::OciBlock.allocation (Q41, ruling: nunca pela
#     ligação — a simulação pode pôr o ligado na vaga de outra OCI), só os
#     realizados na unidade;
#   - APAC fora da OCI: o principal realizado na competência. Cada
#     procedimento solicitado conta os realizados do paciente com o código, na
#     unidade, na validade E na competência, pela ordem de realização, até a
#     quantidade solicitada (Q41: "APAC qtd 3 com três realizados → 3").
# Só conta o realizado que NÃO foi ao BPA (ruling do controlador, sem
# cobrança dupla): `recorded`, sem billing_export_id e não faturável no BPA —
# instrumento `not_bpa` ou bloqueado por `oci_secondary_active`. O secundário
# de APAC faturado no BPA-I fica fora. Um realizado conta uma vez na remessa.
# Um registro 13 por código e CBO de quem fez.
#
# Motivo de saída (apa_motsaida): o exit_reason da OCI ou, fora dela,
# procedures.yml `apac_single_exit_reason`, sem o ponto (1.2 → "12"; N-n9,
# Q31). Data de saída: o último realizado contado (Manual PMAE p. 14), senão o
# dia do encerramento. Executante (apa_cnsexec): quem fez o principal; na OCI,
# a consulta (oci_consultation_codes.yml), senão o 1º secundário — o mesmo CBO
# vai ao principal da OCI.
# Valores (A-c6): SIGTAP de faturamento na release da competência da remessa
# (Terminology::Sigtap.release_for, com fallback para a anterior):
# (VL_SA + VL_SH + VL_SP) × quantidade; nulo vira 0.
# Padrões provisórios (gate de go-live, Q23/Q31) lidos de procedures.yml:
# apac_care_type, apac_type, apac_character, apac_nationality,
# apac_issuer_prefix/suffix (apa_codemis = prefixo + IBGE6 + sufixo).
module Regulation
  module ApacRemittance
    PROCEDURES_PATH = Rails.root.join("config/regulation/procedures.yml")
    KINDS = %w[apac oci].freeze
    OCI_BLOCK_REASON = "oci_secondary_active".freeze
    NOT_BPA = "not_bpa".freeze
    ADULT_AGE = 18
    NO_RACE = "99".freeze
    INDIGENOUS = "05".freeze

    module_function

    def config
      @config ||= YAML.safe_load_file(PROCEDURES_PATH).slice(
        "apac_single_exit_reason", "apac_care_type", "apac_type", "apac_character", "apac_nationality",
        "apac_issuer_prefix", "apac_issuer_suffix"
      ).freeze
    end

    # unit: HealthUnit própria; provider: o CareProvider `own` dela; ibge: os 7
    # dígitos do CityProfile. -> [ApacFile::Apac]
    def build(unit:, provider:, competence:, ibge:, today:)
      first = Date.strptime(competence, "%Y%m")
      month = first..first.end_of_month
      used = Hash.new(0) # unidades já contadas de cada realizado
      values = Values.new(competence)
      listed = authorizations(provider)
      contacts = Billing::PatientContact.for(listed.map { |a| a.regulation_request.patient_id }.uniq)
      listed.filter_map do |authorization|
        request = authorization.regulation_request
        next unless request.current_authorization&.id == authorization.id

        procedures = if request.authorization_kind == "oci"
                       next unless request.oci_outcome == "concluded" && month.cover?(request.oci_closed_at.in_time_zone.to_date)

                       oci_procedures(request, unit, used)
                     else
                       apac_procedures(request, authorization, unit, month, used).presence || next
                     end
        apac(request, authorization, unit, competence, ibge, today, procedures, values, contacts[request.patient_id])
      end
    end

    def authorizations(provider)
      RegulationAuthorization.joins(:care_offer, :regulation_request)
                             .where(authorization_kind: KINDS, stage: "issued", released_at: nil,
                                    care_offers: { care_provider_id: provider.id }, regulation_requests: { state_regulated: false })
                             .where.not(number: nil)
                             .order(:number)
                             .preload(:authorizer_professional,
                                      regulation_request: [ :authorizations, :laudo, :requested_procedures, :patient, :requester_unit,
                                                            { requester_user: :professional } ])
                             .to_a
    end

    # Contados: [[PerformedProcedure, unidades]] por solicitado.
    Counted = Data.define(:row, :items)

    # Principal na competência; cada solicitado na validade ∩ competência.
    def apac_procedures(request, authorization, unit, month, used)
      window = validity(authorization)
      range = [ window.begin, month.begin ].max..[ window.end, month.end ].min
      return [] if range.begin > range.end

      counted = request.requested_procedures.map do |row|
        candidates = billable_elsewhere_excluded(PerformedProcedure.recorded.where(patient_id: request.patient_id, sigtap_code: row.sigtap_code,
                                                                                   health_unit_id: unit.id, performed_on: range))
                     .order(:performed_on, :created_at, :id).preload(professional_user: :professional).to_a
        Counted.new(row: row, items: take(candidates, row.quantity, used))
      end
      principal = counted.find { |c| c.row.role == "principal" }
      return [] unless principal && principal.items.any?

      counted.reject { |c| c.items.empty? }
    end

    # Principal (quantidade 1, sem realizado) e os secundários pelas vagas.
    def oci_procedures(request, unit, used)
      principal = request.requested_procedures.find { |row| row.role == "principal" }
      secondaries = request.requested_procedures.select { |row| row.role == "secondary" }
      counted = secondaries.map do |row|
        slots = OciBlock.allocation(request.patient_id, row.sigtap_code).fetch(row.id, [])
        units = slots.to_h { |procedure_id, taken| [ procedure_id, taken ] }
        candidates = billable_elsewhere_excluded(PerformedProcedure.where(id: units.keys, health_unit_id: unit.id))
                     .order(:performed_on, :created_at, :id).preload(professional_user: :professional).to_a
        items = candidates.filter_map do |procedure|
          free = [ units.fetch(procedure.id), procedure.quantity - used[procedure.id] ].min
          next unless free.positive?

          used[procedure.id] += free
          [ procedure, free ]
        end
        Counted.new(row: row, items: items)
      end
      [ Counted.new(row: principal, items: []) ] + counted.reject { |c| c.items.empty? }
    end

    # Fora o que foi (ou vai) ao BPA: só `not_bpa` ou bloqueado pela OCI, nunca exportado.
    def billable_elsewhere_excluded(scope)
      scope.where(billing_export_id: nil).where("performed_procedures.instrument = ? OR ? = ANY(performed_procedures.blocking_reasons)",
                                                NOT_BPA, OCI_BLOCK_REASON)
    end

    # Unidades dos candidatos até `limit`, sem repetir o já contado.
    def take(candidates, limit, used)
      remaining = limit
      items = []
      candidates.each do |procedure|
        break if remaining.zero?

        free = [ procedure.quantity - used[procedure.id], remaining ].min
        next unless free.positive?

        used[procedure.id] += free
        remaining -= free
        items << [ procedure, free ]
      end
      items
    end

    def validity(authorization)
      from = Date.strptime(authorization.valid_from_competence, "%Y%m")
      until_competence = authorization.valid_until_competence || authorization.valid_from_competence
      from..Date.strptime(until_competence, "%Y%m").end_of_month
    end

    def apac(request, authorization, unit, competence, ibge, today, counted, values, contact)
      patient = request.patient
      oci = request.authorization_kind == "oci"
      principal = counted.find { |c| c.row.role == "principal" }
      performed = counted.flat_map(&:items).map(&:first)
      executor = executor(principal, counted, oci)
      cbo = executor&.cbo_code
      birth = Date.iso8601(patient.birth_date)
      window = validity(authorization)
      exit_on = performed.map(&:performed_on).max || request.oci_closed_at&.in_time_zone&.to_date
      requester = request.requester_user&.professional
      authorizer = authorization.authorizer_professional
      laudo = request.laudo
      race = patient.race_color.presence || NO_RACE
      ApacFile::Apac.new(
        competence: competence, number: authorization.number, uf: ibge[0, 2], cnes: unit.cnes, processed_on: today,
        valid_from: window.begin, valid_until: window.end, care_type: config.fetch("apac_care_type"),
        apac_type: config.fetch("apac_type"), name: patient.full_name, mother_name: patient.mother_name,
        street: patient.address_street, address_number: patient.address_number.presence || Patients::Demographics::NO_NUMBER,
        complement: patient.address_complement, zip: patient.address_zip, municipality: ibge, birth_date: birth,
        sex: Billing::Critic::SEX.fetch(patient.sex), requester_name: requester&.professional_name,
        principal: principal.row.sigtap_code, exit_reason: exit_reason(oci ? request.oci_exit_reason : config.fetch("apac_single_exit_reason")),
        exit_on: exit_on, authorizer_name: authorizer&.professional_name, cns: patient.cns.presence, requester_cns: requester&.cns,
        authorizer_cns: authorizer&.cns, requester_cnes: request.requester_unit&.cnes,
        requested_on: request.requested_at.in_time_zone.to_date, authorized_on: authorization.created_at.in_time_zone.to_date,
        issuer: config.fetch("apac_issuer_prefix") + ibge[0, 6] + config.fetch("apac_issuer_suffix"),
        character: config.fetch("apac_character"), race_color: race,
        responsible_name: responsible(patient, birth, today), nationality: config.fetch("apac_nationality"),
        ethnicity: race == INDIGENOUS ? patient.ethnicity.presence : nil,
        district: patient.address_district.presence || contact&.district, phone: contact&.phone,
        executor_cns: Billing::Staff.cns(executor&.professional_user), cpf: patient.cpf.presence,
        budget_source: authorization.budget_source, cid_principal: laudo&.cid_principal.presence || request.cid10,
        cid_secondary: laudo&.cid_secondary,
        procedures: records(counted, oci, cbo, values)
      )
    end

    # Um registro 13 por código e CBO; o principal da OCI com o CBO do executante.
    def records(counted, oci, cbo, values)
      counted.flat_map do |c|
        if oci && c.row.role == "principal"
          [ ApacFile::Procedure.new(code: c.row.sigtap_code, cbo: cbo, quantity: 1, value_cents: values.unit(c.row.sigtap_code)) ]
        else
          zero = oci # Manual PMAE (atributo 0016): o secundário da OCI tem valor zerado.
          c.items.group_by { |procedure, _| procedure.cbo_code }.map do |procedure_cbo, list|
            quantity = list.sum(&:last)
            ApacFile::Procedure.new(code: c.row.sigtap_code, cbo: procedure_cbo, quantity: quantity,
                                    value_cents: zero ? 0 : values.unit(c.row.sigtap_code) * quantity)
          end
        end
      end
    end

    # Quem fez o principal; na OCI, a consulta, senão o 1º secundário.
    def executor(principal, counted, oci)
      return principal.items.first&.first unless oci

      secondaries = counted.reject { |c| c.row.role == "principal" }
      consultation = secondaries.find { |c| consultations.include?(c.row.sigtap_code) }
      (consultation || secondaries.first)&.items&.first&.first
    end

    def consultations
      @consultations ||= YAML.safe_load_file(LaudoRules::OCI_CONSULTATIONS_PATH).fetch("codes").map { |row| row.fetch("code") }.to_set.freeze
    end

    # "1.2" → "12" (N-n9, Q31).
    def exit_reason(code) = code.to_s.delete(".")

    # Layout (campo 37): o paciente maior de idade; menor, a mãe.
    def responsible(patient, birth, today)
      return patient.full_name if Citizen.age_between(birth, today) >= ADULT_AGE

      patient.mother_name.presence || patient.full_name
    end

    # Valor unitário (SA + SH + SP) na release da competência, com fallback.
    class Values
      def initialize(competence)
        @release = Terminology::Sigtap.release_for(competence)
        @cache = {}
      end

      def unit(code)
        @cache.fetch(code) do
          procedure = @release && SigtapProcedure.find_by(release_id: @release.id, code: code)
          @cache[code] = procedure ? procedure.amount_sa_cents.to_i + procedure.amount_sh_cents.to_i + procedure.amount_sp_cents.to_i : 0
        end
      end
    end

    private_class_method :authorizations, :apac_procedures, :oci_procedures, :billable_elsewhere_excluded, :take, :validity, :apac,
                         :records, :executor, :consultations, :exit_reason, :responsible
  end
end
