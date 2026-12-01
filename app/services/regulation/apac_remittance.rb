# As APAC de uma remessa (módulo 26b; Task 12; contrato §7; Q10, Q23, Q31, Q41,
# Q43, Q44, Q45, Q46, Q48, Q52; pré-voo B8, A-c6, N-n9): a seleção e a montagem das
# Regulation::ApacFile::Apac de uma unidade própria numa competência, com as
# ligações (ApacExportLink) do que cada uma contou. Só leitura (o comando
# chama dentro da transação, com a unidade travada, e grava as ligações).
#
# Candidatas (filtro em SQL): as autorizações `apac`/`oci` do prestador `own`
# da unidade, não liberadas, NUMERADAS (`issued`; awaiting_review e
# review_denied ficam fora, Q43 b), de pedido não regulado pelo estado, e
#   - OCI: encerrada `concluded` com oci_closed_at no mês da competência (fuso
#     da cidade; Q23) OU antes dele (Q65). A aberta e a `not_concluded` ficam
#     fora;
#   - APAC fora da OCI: validade que cobre a competência OU que já acabou
#     (Q65).
# Em Ruby: a vigente do pedido (current_authorization) e ainda não levada
# por OUTRA competência da unidade (Q44: a APAC única vai a uma remessa só).
# Q65 (a): a APAC ou OCI `issued` nunca exportada cuja competência de entrada
# já passou (emitida tarde, na revisão do modo "depois") entra na competência
# gerada; o vínculo da Q52 (taken!) impede a duplicata, e regerar a
# competência de entrada depois não a traz de volta. A APAC única com a
# validade vencida conta toda a validade e entra como na última competência
# (Q44), mas sem o principal fica pendente e fora de `skipped` (o
# principal_not_performed é da última competência, Q48 2, e só dela e das
# regerações dela, Q71). Q70: a APAC ou OCI recusada (skipped) por dado que
# falta volta em skipped em toda remessa seguinte até ser corrigida — é a
# frase da Q47, de propósito.
#
# Já levado (Q52, substitui o replay da Q49 e a janela da Q48 3): as ligações
# gravadas (ApacExportLink: remessa × autorização × realizado × unidades) da
# versão MAIS NOVA da remessa de cada OUTRA competência da unidade, anterior
# ou posterior. As autorizações delas não entram; as unidades delas contam
# como usadas. Versões anteriores da própria competência não contam (a
# regeração a refaz). Invariante (Q61): nenhuma APAC e nenhuma UNIDADE de um
# realizado em duas remessas vigentes (a versão mais nova de cada
# competência) — o realizado de quantidade n pode repartir as unidades entre
# APACs de remessas diferentes. Toda APAC que
# entra tem ao menos um realizado contado (o principal da APAC única; um
# secundário na OCI — sem ele, oci_without_secondary), logo ao menos uma
# ligação. A ligação é o retrato do dia: o cancelamento posterior do
# realizado não a muda.
#
# Contagem (só o realizado que NÃO foi ao BPA — ruling do controlador:
# `recorded`, sem billing_export_id e `not_bpa` ou bloqueado por
# oci_secondary_active; um realizado conta para UMA APAC só — na remessa e,
# pelas ligações, entre remessas):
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
# e vai a `skipped` ({ authorization_id, regulation_request_id, request_ref, sigtap_code, reason }):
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

    # links: [{ regulation_authorization_id:, performed_procedure_id:, units: }] das APAC do arquivo.
    Selection = Data.define(:apacs, :skipped, :links)
    # Contados: [[PerformedProcedure, unidades]] por solicitado.
    Counted = Data.define(:row, :items) do
      def units = items.sum(&:last)
    end
    # A APAC na competência: :due (entra, com os contados), :pending (Q44:
    # fora do arquivo, sem skipped) ou :principal_not_performed (Q48 2).
    Tally = Data.define(:status, :counted) do
      def self.due(counted) = new(status: :due, counted: counted)
      def self.pending = new(status: :pending, counted: [])
      def self.principal_not_performed = new(status: :principal_not_performed, counted: [])
      def pending? = status == :pending
      def principal_not_performed? = status == :principal_not_performed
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
      exported = taken!(unit, competence, used)
      listed = authorizations(provider, competence, month, exported)
      contacts = Billing::PatientContact.for(listed.map { |a| a.regulation_request.patient_id }.uniq)
      apacs = []
      skipped = []
      links = []
      listed.each do |authorization|
        request = authorization.regulation_request
        next unless request.current_authorization&.id == authorization.id

        oci = request.authorization_kind == "oci"
        # Onda final (item 8): o que a APAC conta vai a `view`; vira `used` só se ela entrar no arquivo.
        view = used.dup
        tally = oci ? Tally.due(oci_procedures(request, unit, view)) : apac_procedures(request, authorization, unit, competence, month, view, sigtap)
        next if tally.pending?

        counted = tally.counted
        reason = tally.principal_not_performed? ? PRINCIPAL_NOT_PERFORMED : refusal(request, authorization, counted, oci)
        apac = reason ? nil : safely { apac(request, authorization, unit, competence, ibge, today, counted, sigtap, contacts[request.patient_id]) }
        reason ||= "invalid_field" unless apac && ApacFile.writable?(apac)
        if reason
          skipped << skipped_item(request, authorization, reason)
        else
          used.replace(view)
          apacs << apac
          links.concat(links_of(authorization, counted))
        end
      end
      Selection.new(apacs: apacs, skipped: skipped, links: links)
    end

    # Q74: o item de `skipped` — a autorização, o pedido (id e `request_ref`, como a
    # revisão de APAC), o SIGTAP do principal e o motivo. Nunca o
    # paciente, o laudo, o CID nem o número (os solicitados já vêm no preload).
    def skipped_item(request, authorization, reason)
      principal = request.requested_procedures.find { |row| row.role == "principal" }
      { authorization_id: authorization.id, regulation_request_id: request.id, request_ref: RndsJson.request_ref(request.id),
        sigtap_code: principal&.sigtap_code, reason: reason }
    end

    # Q52: as ligações da versão mais nova da remessa de cada OUTRA competência
    # da unidade. Marca as unidades em `used`; devolve os ids das autorizações.
    def taken!(unit, competence, used)
      newest = ApacExport.where(health_unit_id: unit.id).where.not(competence: competence).order(:competence, version: :desc)
                         .pluck(:competence, :id).uniq(&:first).map(&:last)
      rows = ApacExportLink.where(apac_export_id: newest).pluck(:regulation_authorization_id, :performed_procedure_id, :units)
      rows.each { |_, procedure_id, units| used[procedure_id] += units }
      rows.to_set(&:first)
    end

    # As ligações de uma APAC que entra: uma por realizado, com as unidades somadas.
    def links_of(authorization, counted)
      counted.flat_map(&:items).group_by { |procedure, _| procedure.id }.map do |procedure_id, items|
        { regulation_authorization_id: authorization.id, performed_procedure_id: procedure_id, units: items.sum(&:last) }
      end
    end

    # SQL (item 5 do fix round 1; Q65): OCI encerrada concluded no mês ou
    # antes; APAC com a validade começada até a competência (cobrindo-a ou já
    # vencida). Fora as já levadas por outra competência (exported, Q52). Q70:
    # a recusada numa remessa anterior volta aqui (e em skipped) até entrar.
    def authorizations(provider, competence, month, exported)
      scope = RegulationAuthorization.joins(:care_offer, :regulation_request)
                                     .where(authorization_kind: KINDS, stage: "issued", released_at: nil,
                                            care_offers: { care_provider_id: provider.id },
                                            regulation_requests: { state_regulated: false })
                                     .where.not(number: nil)
      scope = scope.where.not(id: exported.to_a) if exported.any?
      scope.where(<<~SQL.squish, (month.end + 1).in_time_zone, competence)
             (regulation_authorizations.authorization_kind = 'oci'
              AND regulation_requests.oci_outcome = 'concluded'
              AND regulation_requests.oci_closed_at < ?)
             OR (regulation_authorizations.authorization_kind = 'apac'
                 AND regulation_authorizations.valid_from_competence <= ?)
           SQL
           .order(:number)
           .preload(:authorizer_professional,
                    regulation_request: [ :authorizations, :laudo, :requested_procedures, :patient, :requester_unit,
                                          { requester_user: :professional } ])
           .to_a
    end

    # Q44: Tally pendente; principal_not_performed na última competência sem o
    # principal (Q48 2); senão due com os contados da validade até o fim da
    # competência. `view`: a cópia de `used` da APAC (quem chama a guarda só
    # se ela entrar no arquivo).
    def apac_procedures(request, authorization, unit, competence, month, view, sigtap)
      window = validity(authorization)
      range = window.begin..[ window.end, month.end ].min
      return Tally.pending if range.begin > range.end

      counted = request.requested_procedures.map do |row|
        candidates = not_billed_in_bpa(PerformedProcedure.recorded.where(patient_id: request.patient_id, sigtap_code: row.sigtap_code,
                                                                         health_unit_id: unit.id, performed_on: range))
                     .order(:performed_on, :created_at, :id).preload(professional_user: :professional).to_a
        Counted.new(row: row, items: take(candidates, row.quantity, view))
      end
      principal = counted.find { |c| c.row.role == "principal" }
      last = (authorization.valid_until_competence || authorization.valid_from_competence) == competence
      late = window.end < month.begin # Q65: a validade acabou antes da competência
      # Q48 (2): sem o principal, pendente até a última competência; nela, skipped (Q65: depois dela, pendente).
      unless principal && principal.items.any?
        return last ? Tally.principal_not_performed : Tally.pending
      end

      complete = counted.all? { |c| c.units >= c.row.quantity || (c.row.role == "secondary" && sigtap.bpa?(c.row.sigtap_code)) }
      return Tally.pending unless complete || last || late

      Tally.due(counted.reject { |c| c.items.empty? })
    end

    # Principal (quantidade 1, sem realizado) e os secundários pelas vagas.
    # `used`: a cópia da OCI (quem chama a guarda só se ela entrar).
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

    private_class_method :authorizations, :skipped_item, :taken!, :links_of, :apac_procedures, :oci_procedures,
                         :not_billed_in_bpa, :take, :validity, :refusal, :demographics?, :iso_date?, :cid, :safely, :apac, :records,
                         :executor, :consultations, :exit_reason, :responsible
  end
end
