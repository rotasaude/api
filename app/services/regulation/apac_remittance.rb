# As APAC de uma remessa (módulo 26b; Task 12; contrato §7; Q10, Q23, Q31, Q41,
# Q43, Q44, Q45, Q46, Q48, Q49; pré-voo B8, A-c6, N-n9): a seleção e a montagem das
# Regulation::ApacFile::Apac de uma unidade própria numa competência. Só
# leitura (o comando chama dentro da transação, com a unidade travada).
#
# Candidatas (filtro em SQL): as autorizações `apac`/`oci` do prestador `own`
# da unidade, não liberadas, NUMERADAS (`issued`; awaiting_review e
# review_denied ficam fora, Q43 b), de pedido não regulado pelo estado, e
#   - OCI: encerrada `concluded` com oci_closed_at no mês da competência (fuso
#     da cidade; Q23). A aberta e a `not_concluded` ficam fora;
#   - APAC fora da OCI: validade que cobre a competência.
# Em Ruby: a vigente do pedido (current_authorization) e número ainda não
# exportado em competência ANTERIOR da unidade (Q44: a APAC única vai a uma
# remessa só; Q49: só a versão mais nova de cada competência anterior conta —
# a regeração da mesma competência a repete, e a competência posterior não
# tira a APAC da anterior).
#
# Contagem (só o realizado que NÃO foi ao BPA — ruling do controlador:
# `recorded`, sem billing_export_id e `not_bpa` ou bloqueado por
# oci_secondary_active; um realizado conta para UMA APAC só — na remessa e
# entre remessas: as remessas ANTERIORES já geradas são refeitas antes, fix
# round 2 e Q49):
#   - OCI: o principal (quantidade 1, com o valor da OCI) e os secundários com
#     valor zerado, cada um com as unidades das vagas DELE na simulação do
#     Regulation::OciBlock.allocation (Q41: nunca pela ligação; Q45: só a
#     unidade executante ocupa vaga);
#   - APAC única fora da OCI (Q44): cada solicitado conta os realizados do
#     paciente com o código, na unidade, da validade até o fim da competência,
#     até a quantidade solicitada. Entra numa remessa só: a da competência em
#     que TODOS os solicitados estão completos (o solicitado de código com
#     instrumento BPA na SIGTAP não conta para isso: ele vai ao BPA) ou a da
#     ÚLTIMA competência da validade — o que vier antes; até lá está pendente
#     e fora do arquivo (não é `skipped`). Sem o principal realizado: pendente
#     e, na última competência, `skipped` principal_not_performed (Q48 2).
#
# Recusas por APAC (Q46; nunca 500, sem dado pessoal): a APAC sai do arquivo
# e vai a `skipped` ({ authorization_id, reason }):
#   - principal_not_performed (Q48 2): APAC única na ÚLTIMA competência da
#     validade sem o principal contado na unidade. Nada é gravado: os
#     realizados dela com instrumento BPA (procedures.yml bpa_instruments)
#     nunca foram segurados fora do BPA (oci_secondary_active é só da OCI, o
#     Regulation::OciBlock), então já estão no BPA da unidade desde a gravação
#     — o mesmo estado a que o caminho da Q42 (Regulation::OciRecalculation)
#     leva o secundário de OCI not_concluded; os só-APAC (`not_bpa`) ficam sem
#     faturamento;
#   - oci_without_secondary: OCI concluída sem secundário contado na unidade
#     (marcados à mão sem realizado gravado, ou feitos em outra unidade);
#   - missing_demographics: nome, nome da mãe, sexo, nascimento, CEP (8
#     dígitos), logradouro do paciente ou a etnia com raça 05;
#   - missing_patient_cns: apa_cnspct obrigatório;
#   - missing_requester_cns: apa_cnsres (o solicitante sem CNS);
#   - missing_authorizer: apa_cnsdir/apa_nomediretor (sem o autorizador);
#   - missing_cid: CID principal ausente ou fora do formato;
#   - missing_cbo: realizado contado sem CBO;
#   - invalid_field: a rede de segurança — qualquer campo que o
#     Regulation::ApacFile recuse (ArgumentError sem o valor).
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
    CID = /\A[A-Z]\d{2}[0-9X]?\z/
    PRINCIPAL_NOT_PERFORMED = "principal_not_performed".freeze
    BODY_KIND = "14".freeze
    PROCEDURE_KIND = "13".freeze
    NUMBER = (8...21) # apa_num, posições 9–21 do registro 14

    Selection = Data.define(:apacs, :skipped)
    # Contados: [[PerformedProcedure, unidades]] por solicitado.
    Counted = Data.define(:row, :items) do
      def units = items.sum(&:last)
    end

    module_function

    def config
      @config ||= YAML.safe_load_file(PROCEDURES_PATH).slice(
        "apac_single_exit_reason", "apac_care_type", "apac_type", "apac_character", "apac_nationality",
        "apac_issuer_prefix", "apac_issuer_suffix", "bpa_instruments"
      ).freeze
    end

    # unit: HealthUnit própria; provider: o CareProvider `own` dela; ibge: os 7
    # dígitos do CityProfile. -> Selection(apacs: [ApacFile::Apac], skipped: [{ authorization_id:, reason: }])
    def build(unit:, provider:, competence:, ibge:, today:)
      first = Date.strptime(competence, "%Y%m")
      month = first..first.end_of_month
      used = Hash.new(0) # unidades já contadas de cada realizado
      sigtap = Sigtap.new(competence, config.fetch("bpa_instruments"))
      exported = replay_exported!(unit, first, used)
      listed = authorizations(provider, competence, month).reject { |a| exported.include?(a.number) }
      contacts = Billing::PatientContact.for(listed.map { |a| a.regulation_request.patient_id }.uniq)
      apacs = []
      skipped = []
      listed.each do |authorization|
        request = authorization.regulation_request
        next unless request.current_authorization&.id == authorization.id

        oci = request.authorization_kind == "oci"
        counted = oci ? oci_procedures(request, unit, used) : apac_procedures(request, authorization, unit, competence, month, used, sigtap)
        next if counted.nil? # APAC pendente (Q44)

        reason = counted == PRINCIPAL_NOT_PERFORMED ? counted : refusal(request, authorization, counted, oci)
        apac = reason ? nil : safely { apac(request, authorization, unit, competence, ibge, today, counted, sigtap, contacts[request.patient_id]) }
        reason ||= "invalid_field" unless apac && ApacFile.writable?(apac)
        reason ? skipped << { authorization_id: authorization.id, reason: reason } : apacs << apac
      end
      Selection.new(apacs: apacs, skipped: skipped)
    end

    # SQL (item 5 do fix round 1): OCI encerrada concluded no mês; APAC com a
    # validade cobrindo a competência.
    def authorizations(provider, competence, month)
      RegulationAuthorization.joins(:care_offer, :regulation_request)
                             .where(authorization_kind: KINDS, stage: "issued", released_at: nil,
                                    care_offers: { care_provider_id: provider.id }, regulation_requests: { state_regulated: false })
                             .where.not(number: nil)
                             .where(<<~SQL.squish, month.begin.in_time_zone, (month.end + 1).in_time_zone, competence, competence)
                               (regulation_authorizations.authorization_kind = 'oci'
                                AND regulation_requests.oci_outcome = 'concluded'
                                AND regulation_requests.oci_closed_at >= ? AND regulation_requests.oci_closed_at < ?)
                               OR (regulation_authorizations.authorization_kind = 'apac'
                                   AND regulation_authorizations.valid_from_competence <= ?
                                   AND COALESCE(regulation_authorizations.valid_until_competence,
                                                regulation_authorizations.valid_from_competence) >= ?)
                             SQL
                             .order(:number)
                             .preload(:authorizer_professional,
                                      regulation_request: [ :authorizations, :laudo, :requested_procedures, :patient, :requester_unit,
                                                            { requester_user: :professional } ])
                             .to_a
    end

    # As remessas da unidade nas competências ANTERIORES da janela (Q49: a
    # versão mais nova de cada uma; versões anteriores da própria competência e
    # competências posteriores não contam). Devolve os números já exportados
    # (Q44: não entram de novo) e marca em `used` os realizados que as APAC
    # fora da OCI delas contaram (fix round 2: um realizado conta para uma APAC
    # só, entre remessas). A contagem é refeita como no dia da geração: mesma
    # janela (início da validade até o fim da competência da remessa), só os
    # realizados gravados até `generated_at`, mesma ordem, até a quantidade de
    # cada código no arquivo (registros 13). Sem coluna nova (Q49).
    def replay_exported!(unit, first, used)
      range = (first << exported_window_months).strftime("%Y%m")..(first << 1).strftime("%Y%m")
      exports = ApacExport.where(health_unit_id: unit.id, competence: range)
                          .order(:competence, version: :desc).to_a.uniq(&:competence)
      numbers = Set.new
      exports.each do |export|
        quantities = Hash.new(0) # [número, código] => unidades no arquivo
        export.bytes.split("\r\n").each do |line|
          numbers << line[NUMBER] if line.start_with?(BODY_KIND)
          quantities[[ line[NUMBER], line[21, 10] ]] += line[37, 7].to_i if line.start_with?(PROCEDURE_KIND)
        end
        replay!(export, unit, quantities, used)
      end
      numbers
    end

    # A janela do replay, C-N..C-1 (Q48 3, Q49), com N da validade da APAC
    # única — ApacCatalog::VALIDITY_EXTRA_MONTHS["apac"], a mesma fonte do
    # Regulation::Validity (validade = F..F+N, N+1 competências). Lido na
    # chamada, nunca um número fixo. Aritmética, gerando a competência C:
    #   - número já exportado: a APAC só é candidata em C se F <= C <= F+N;
    #     uma remessa anterior que a levou é de C' em [F, C-1], e F >= C-N,
    #     logo C' está em [C-N, C-1];
    #   - realizado já contado: a candidata Y conta realizados de Y.F em
    #     diante (Y.F >= C-N); uma APAC X de remessa C' só contou realizados
    #     até o fim de C', então só há disputa se C' >= Y.F >= C-N.
    # Hoje N = 1: só C-1. A OCI entra só na competência do encerramento e não
    # é refeita (conta pelas vagas do OciBlock), então não alarga a janela.
    def exported_window_months = ApacCatalog::VALIDITY_EXTRA_MONTHS.fetch("apac")

    def replay!(export, unit, quantities, used)
      last_day = Date.strptime(export.competence, "%Y%m").end_of_month
      RegulationAuthorization.where(number: quantities.keys.map(&:first).uniq, authorization_kind: "apac")
                             .preload(:regulation_request).order(:number).each do |authorization|
        window = validity(authorization)
        range = window.begin..[ window.end, last_day ].min
        quantities.each do |(number, code), units|
          next unless number == authorization.number

          candidates = not_billed_in_bpa(PerformedProcedure.recorded.where(patient_id: authorization.regulation_request.patient_id,
                                                                           sigtap_code: code, health_unit_id: unit.id,
                                                                           performed_on: range))
                       .where(performed_procedures: { created_at: ..export.generated_at })
                       .order(:performed_on, :created_at, :id).to_a
          take(candidates, units, used)
        end
      end
    end

    # Q44: nil enquanto pendente; PRINCIPAL_NOT_PERFORMED na última competência
    # sem o principal (Q48 2, nada consumido); senão os contados da validade até
    # o fim da competência.
    def apac_procedures(request, authorization, unit, competence, month, used, sigtap)
      window = validity(authorization)
      range = window.begin..[ window.end, month.end ].min
      return nil if range.begin > range.end

      view = used.dup # só vale se a APAC entrar (Q44)
      counted = request.requested_procedures.map do |row|
        candidates = not_billed_in_bpa(PerformedProcedure.recorded.where(patient_id: request.patient_id, sigtap_code: row.sigtap_code,
                                                                         health_unit_id: unit.id, performed_on: range))
                     .order(:performed_on, :created_at, :id).preload(professional_user: :professional).to_a
        Counted.new(row: row, items: take(candidates, row.quantity, view))
      end
      principal = counted.find { |c| c.row.role == "principal" }
      last = (authorization.valid_until_competence || authorization.valid_from_competence) == competence
      # Q48 (2): sem o principal, pendente até a última competência; nela, skipped.
      return last ? PRINCIPAL_NOT_PERFORMED : nil unless principal && principal.items.any?

      complete = counted.all? { |c| c.units >= c.row.quantity || (c.row.role == "secondary" && sigtap.bpa?(c.row.sigtap_code)) }
      return nil unless complete || last

      used.replace(view)
      counted.reject { |c| c.items.empty? }
    end

    # Principal (quantidade 1, sem realizado) e os secundários pelas vagas.
    def oci_procedures(request, unit, used)
      principal = request.requested_procedures.find { |row| row.role == "principal" }
      secondaries = request.requested_procedures.select { |row| row.role == "secondary" }
      counted = secondaries.map do |row|
        slots = OciBlock.allocation(request.patient_id, row.sigtap_code).fetch(row.id, [])
        units = slots.to_h { |procedure_id, taken| [ procedure_id, taken ] }
        candidates = not_billed_in_bpa(PerformedProcedure.where(id: units.keys, health_unit_id: unit.id))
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
    def not_billed_in_bpa(scope)
      scope.where(billing_export_id: nil).where("performed_procedures.instrument = ? OR ? = ANY(performed_procedures.blocking_reasons)",
                                                NOT_BPA, OCI_BLOCK_REASON)
    end

    # Unidades dos candidatos até `limit`, sem repetir o já contado (anota em `used`).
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

    # Q46: o motivo de deixar a APAC fora do arquivo | nil. Antes de montar.
    def refusal(request, authorization, counted, oci)
      patient = request.patient
      return "oci_without_secondary" if oci && counted.none? { |c| c.row.role == "secondary" }
      return "missing_demographics" unless demographics?(patient)
      return "missing_patient_cns" if patient.cns.blank?
      return "missing_requester_cns" if request.requester_user&.professional&.cns.blank?
      return "missing_authorizer" if authorization.authorizer_professional&.cns.blank? ||
                                     authorization.authorizer_professional.professional_name.blank?
      return "missing_cid" unless cid(request).delete(".").upcase.match?(CID)
      return "missing_cbo" if counted.flat_map(&:items).any? { |procedure, _| procedure.cbo_code.blank? }

      nil
    end

    def demographics?(patient)
      patient.full_name.present? && patient.mother_name.present? && Billing::Critic::SEX.key?(patient.sex) &&
        iso_date?(patient.birth_date) && patient.address_zip.to_s.match?(/\A\d{8}\z/) && patient.address_street.present? &&
        (patient.race_color != INDIGENOUS || patient.ethnicity.to_s.match?(/\A\d{1,4}\z/))
    end

    def iso_date?(value)
      value.is_a?(String) && Date.iso8601(value).present?
    rescue Date::Error
      false
    end

    def cid(request) = (request.laudo&.cid_principal.presence || request.cid10).to_s

    # A montagem nunca derruba a remessa: erro vira nil (→ invalid_field), sem a mensagem.
    def safely
      yield
    rescue ArgumentError, KeyError, NoMethodError, Date::Error
      nil
    end

    def apac(request, authorization, unit, competence, ibge, today, counted, sigtap, contact)
      patient = request.patient
      oci = request.authorization_kind == "oci"
      principal = counted.find { |c| c.row.role == "principal" }
      performed = counted.flat_map(&:items).map(&:first)
      executor = executor(principal, counted, oci)
      birth = Date.iso8601(patient.birth_date)
      window = validity(authorization)
      exit_on = performed.map(&:performed_on).max || request.oci_closed_at&.in_time_zone&.to_date
      requester = request.requester_user&.professional
      authorizer = authorization.authorizer_professional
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
        budget_source: authorization.budget_source, cid_principal: cid(request), cid_secondary: request.laudo&.cid_secondary,
        procedures: records(counted, oci, executor&.cbo_code, sigtap)
      )
    end

    # Um registro 13 por código e CBO; o principal da OCI com o CBO do executante.
    def records(counted, oci, cbo, sigtap)
      counted.flat_map do |c|
        if oci && c.row.role == "principal"
          [ ApacFile::Procedure.new(code: c.row.sigtap_code, cbo: cbo, quantity: 1, value_cents: sigtap.unit(c.row.sigtap_code)) ]
        else
          zero = oci # Manual PMAE (atributo 0016): o secundário da OCI tem valor zerado.
          c.items.group_by { |procedure, _| procedure.cbo_code }.map do |procedure_cbo, list|
            quantity = list.sum(&:last)
            ApacFile::Procedure.new(code: c.row.sigtap_code, cbo: procedure_cbo, quantity: quantity,
                                    value_cents: zero ? 0 : sigtap.unit(c.row.sigtap_code) * quantity)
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

    # A SIGTAP da competência (release_for, com fallback): valor unitário (SA +
    # SH + SP) e se o código tem instrumento BPA (procedures.yml bpa_instruments).
    class Sigtap
      def initialize(competence, bpa_instruments)
        @release = Terminology::Sigtap.release_for(competence)
        @bpa_instruments = bpa_instruments
        @values = {}
        @bpa = {}
      end

      def unit(code)
        @values.fetch(code) do
          procedure = @release && SigtapProcedure.find_by(release_id: @release.id, code: code)
          @values[code] = procedure ? procedure.amount_sa_cents.to_i + procedure.amount_sh_cents.to_i + procedure.amount_sp_cents.to_i : 0
        end
      end

      def bpa?(code)
        @bpa.fetch(code) do
          @bpa[code] = !@release.nil? &&
                       SigtapProcedureInstrument.exists?(release_id: @release.id, procedure_code: code, instrument_code: @bpa_instruments)
        end
      end
    end

    private_class_method :authorizations, :replay_exported!, :exported_window_months, :replay!, :apac_procedures, :oci_procedures,
                         :not_billed_in_bpa, :take, :validity, :refusal, :demographics?, :iso_date?, :cid, :safely, :apac, :records,
                         :executor, :consultations, :exit_reason, :responsible
  end
end
