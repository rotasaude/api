require "tmpdir"
require "zlib"
require_relative "dev_terminology"
require_relative "sigtap_sample"
require_relative "signature_crew"
require_relative "professional_crew"
require_relative "digital_signature_crew"
require_relative "clinical_record_crew"
require_relative "regulation_crew"

# Semente de dev do módulo 26b (regulação por laudo: APAC, OCI e AIH), para a
# prova no navegador. Roda depois do RegulationCrew (e do RegulationRndsCrew)
# e só em Curitiba, a única cidade de dev com a regulação do 26a semeada. Tudo
# pelos comandos do app (Platform::Features.set!, Regulation::SaveNumberRange,
# SaveFpoLine, SaveApacSettings, MarkPerformed, CareRegulation::SaveProvider,
# SaveOffer, SaveDraft, Authorize e a finalização da consulta que promove o
# pedido); as exceções estão marcadas.
#
#   o quê                                    onde / como
#   interruptor care_regulation_apac         LIGADO pelo mantenedor de dev
#   faixas de numeração (FICTÍCIAS, de dev)  APAC 5º dígito 2 e 7 e AIH 5º dígito 5, no ano corrente,
#                                            0000001..0009999 (as reais vêm da SES)
#   autorizadora                             a reguladora Rosângela (regulacao.municipal@) ganha o
#                                            cadastro profissional (CRM, CNS e CPF de dev) e o vínculo
#                                            de médica clínica (225125) na Central Municipal de
#                                            Regulação: só nível superior autoriza laudo (Q1)
#   prestador com FPO                        Clínica da Mulher Bacacheri (contratada; CBO padrão
#                                            225250): a OCI de câncer de mama (FAEC 040086) com teto
#                                            para DUAS autorizações na competência corrente
#   prestador sem FPO                        Hospital Santa Felicidade (contratado; CBO padrão e da
#                                            oferta 225225, N11): a AIH de colecistectomia, sem teto (Q37)
#   momento da autorização                   `before` (o número sai na autorização)
#   pedido OCI                               emitido na clínica (número da faixa 7, uma das duas vagas do
#                                            teto reservada), a mamografia marcada como realizada hoje
#   pedido AIH                               `awaiting_review` no hospital: autorizado com o momento
#                                            trocado para `after` pelo SaveApacSettings e devolvido a
#                                            `before` em seguida (não há outra cidade de dev com a
#                                            regulação do 26a para guardar o modo `after`)
#
# Pessoas novas (par validado, paciente com CPF, CNS, nascimento, sexo e
# endereço completo, para a remessa APAC não pulá-las por demografia, Q46),
# celular +55 <ddd> 99333-NNNN. A médica da UBS Jardim das Flores pede os dois
# laudos na consulta (Consultations::Start/SaveDraft/Finalize), como no 26a.
# A SIGTAP de dev (SigtapSample, billing: true) leva financiamento, valores e
# compatibilidades do 26b; seed_platform! republica a competência corrente e a
# anterior quando faltam (uma SIGTAP real ativa nunca é tocada). Idempotente:
# cada peça é achada por chave estável antes de criar; o pedido existente é
# retomado do estado em que está. A saída nunca leva dado de paciente, texto do
# laudo nem número de autorização.
class RegulationApacCrew
  DEV_MAINTAINER = "dev@local".freeze
  PHONE_PREFIX = "99333".freeze
  RANGES = [ %w[apac 2], %w[apac 7], %w[aih 5] ].freeze
  RANGE_FIRST = 1
  RANGE_LAST = 9_999
  OCI = "0901010014".freeze
  OCI_PROGRAM = "040086".freeze
  MAMMOGRAPHY = "0204030030".freeze
  SPECIALIST_CONSULTATION = "0301010072".freeze
  CHOLECYSTECTOMY = "0407030026".freeze
  CEILING_AUTHORIZATIONS = 2
  REGULATION_UNIT = "Central Municipal de Regulação".freeze
  AUTHORIZER_CBO = "225125".freeze
  PROVIDERS = {
    clinic: { name: "Clínica da Mulher Bacacheri", kind: "contracted", cbo: "225250" },
    hospital: { name: "Hospital Santa Felicidade", kind: "contracted", cbo: "225225" }
  }.freeze
  OFFERS = { clinic: { code: OCI, quantity: 4 }, hospital: { code: CHOLECYSTECTOMY, quantity: 3 } }.freeze

  # CID-10 reais (DATASUS) dos laudos, para o recorte de dev.
  CID10 = { "N63" => "Nódulo mamário não especificado", "Z803" => "História familiar de neoplasia maligna de mama",
            "K802" => "Calculose da vesícula biliar sem colecistite" }.freeze
  CID10_VERSION = "dev-regulacao-laudo".freeze

  PEOPLE = {
    laudo_oci: { phone: 1, name: "Marlene Aparecida Szymanski", mother: "Teresa Szymanski", birth: "1968-04-15", sex: "female",
                 race_color: "01", zip: "82510000", street: "Rua Estados Unidos", number: "1500", district: "Bacacheri" },
    laudo_aih: { phone: 2, name: "Edson Luiz Bortolotto", mother: "Ana Bortolotto", birth: "1959-08-09", sex: "male",
                 race_color: "03", zip: "81070000", street: "Rua João Bettega", number: "3200", district: "Portão" }
  }.transform_values { |person| person.merge(phone_prefix: PHONE_PREFIX) }.freeze

  REQUESTS = {
    oci: { n: 1, who: :laudo_oci, type: "procedure", code: OCI, kind: "oci", cid10: "N63", color: "yellow", provider: :clinic,
           justification: "Nódulo mamário palpável em mulher acima dos 50 anos; solicito a OCI de avaliação diagnóstica inicial de câncer de mama.",
           laudo: { "clinical_summary" => "Nódulo palpável de cerca de 2 cm no quadrante superior externo da mama esquerda, móvel e indolor, " \
                                          "percebido há dois meses; sem descarga papilar nem linfonodo axilar palpável.",
                    "cid_secondary" => "Z803", "findings" => "Mamografia de rastreamento de 2025 sem alterações (BI-RADS 1)." },
           procedures: [ [ OCI, "principal" ], [ MAMMOGRAPHY, "secondary" ], [ SPECIALIST_CONSULTATION, "secondary" ] ],
           performed: MAMMOGRAPHY },
    aih: { n: 2, who: :laudo_aih, type: "procedure", code: CHOLECYSTECTOMY, kind: "aih", cid10: "K802", color: "green", provider: :hospital,
           justification: "Colelitíase sintomática com cólicas biliares de repetição; solicito colecistectomia eletiva.",
           laudo: { "clinical_summary" => "Cólica biliar recorrente há oito meses, com três episódios no último trimestre; ultrassonografia com " \
                                          "múltiplos cálculos na vesícula biliar, sem espessamento da parede nem dilatação das vias biliares.",
                    "character" => "elective", "clinic" => "01" },
           procedures: [ [ CHOLECYSTECTOMY, "principal" ] ], moment: "after" }
  }.freeze
  VISIT = RegulationCrew::VISIT

  class << self
    # A SIGTAP de dev com o faturamento do 26b (competência corrente e anterior) e a
    # CID-10 de dev com os diagnósticos dos laudos. Depois dos outros crews da SIGTAP.
    def seed_platform!
      guard_environment!
      { sigtap: sigtap!, cid10: cid10! }
    end

    def seed_current_city(slug:, ddd: "41")
      guard_environment!
      return off("fora (só Curitiba tem a regulação do 26a de dev)") unless slug == "curitiba"

      maintainer = Maintainer.find_by(email_address: DEV_MAINTAINER)
      unless maintainer
        warn "[seeds] regulação por laudo: sem mantenedor de dev (#{DEV_MAINTAINER}) — interruptor não ligado"
        return off("desligado (sem mantenedor #{DEV_MAINTAINER})")
      end
      return off("desligado (sem a regulação do 26a)") unless RegulationRequest.exists?

      RegulationCrew.send(:guard_month_start!)
      city = City.find(Current.city.id)
      Platform::Features.set!(city: city, key: Regulation::ApacGate::KEY, enabled: true, maintainer: maintainer)
      CityCatalog.reset_cache!
      admin = User.find_by!(email_address: "admin@#{slug}.demo")
      regulator = authorizer!(slug, admin)
      doctor = User.find_by!(email_address: "profissional@#{slug}.demo")
      unit = HealthUnit.find_by!(name: RegulationCrew::UNIT)

      ranges!(admin)
      providers = providers!(admin)
      offers = offers!(providers, admin)
      line = fpo!(providers.fetch(:clinic), admin)
      requests = REQUESTS.transform_values do |spec|
        request = request!(slug, ddd, spec, unit, doctor)
        advance!(request, spec, offers, regulator, admin)
        demographics!(slug, spec, request.reload.patient)
        request.reload
      end

      { switch: Regulation::ApacGate.usable?(city) ? "ligado (care_regulation_apac)" : "ligado, não utilizável",
        moment: RegulationApacSetting.current.authorization_moment, ranges: range_rows,
        fpo: { provider: line.care_provider.name, amount_cents: line.amount_cents, balance_cents: Regulation::Reservations.balance(line),
               per_authorization_cents: per_authorization_cents(line) },
        without_fpo: providers.fetch(:hospital).name, requests: request_rows(requests) }
    end

    # As linhas que o db/seeds.rb imprime: só faixas de dev, prestadores, valores e estados
    # (nunca dado de paciente, texto do laudo nem número de autorização).
    def summary_lines(result)
      head = "[seeds] regulação por laudo .. #{result[:switch]}"
      return [ head ] unless result[:fpo]

      fpo = result[:fpo]
      [ "#{head}; momento #{result[:moment]}",
        "[seeds]               faixas FICTÍCIAS de dev (as reais vêm da SES): " \
        "#{result[:ranges].map { |r| "#{r[:kind].upcase} #{r[:fifth_digit]} (#{r[:year]}, #{r[:first]}..#{r[:last]})" }.join(', ')}",
        "[seeds]               FPO de dev: #{fpo[:provider]}, OCI #{OCI} FAEC #{OCI_PROGRAM}, teto #{money(fpo[:amount_cents])} " \
        "(#{CEILING_AUTHORIZATIONS} autorizações de #{money(fpo[:per_authorization_cents])}), saldo #{money(fpo[:balance_cents])}",
        "[seeds]               prestador sem FPO: #{result[:without_fpo]} (a AIH sai sem teto)",
        "[seeds]               pedidos por laudo: " \
        "#{result[:requests].map { |r| "#{r[:kind].upcase} #{r[:status]}/#{r[:stage] || '-'} (#{r[:performed]}/#{r[:procedures]} realizados)" }.join('; ')}",
        "[seeds]               a AIH foi autorizada com o momento after e a cidade voltou a before: a revisão fica em /regulation/authorizations" ]
    end

    private

    def guard_environment!
      raise "semente da regulação por laudo: ambiente implantado; a semente é só de dev" if Rota.deployed?
    end

    def off(switch) = { switch: switch }

    def check!(result, what)
      raise "semente da regulação por laudo: #{what} recusado (#{result.reason} #{result.details})" if result.failure?

      result
    end

    def money(cents) = format("R$ %.2f", cents / 100.0).tr(".", ",")

    def dev_cnes(name) = format("%07d", (Zlib.crc32("care-provider:#{name}") % 9_000_000) + 1_000_000)

    # --- plataforma -----------------------------------------------------

    def sigtap!
      today = Time.zone.today
      competences = [ (today << 1).strftime("%Y%m"), today.strftime("%Y%m") ]
      if DevTerminology.real_sigtap_active?
        warn "[seeds] regulação por laudo: SIGTAP real ativa — faturamento do 26b não republicado"
        return { competences: competences, status: :real_sigtap }
      end

      imported = competences.reject { |competence| billing_complete?(competence) }
      imported.each do |competence|
        Dir.mktmpdir do |dir|
          result = Terminology::Import.call(kind: "sigtap", version: competence,
                                            path: SigtapSample.write_to(dir, competence: competence, billing: true), by: "db:seed")
          raise "semente da regulação por laudo: SIGTAP recusada (#{result.reason} #{result.message})" if result.failure?
        end
      end
      { competences: competences, status: imported.any? ? :republished : :complete }
    end

    # A release ativa da competência tem o faturamento do 26b: financiamento, os
    # códigos do 26b com instrumento e as compatibilidades da OCI.
    def billing_complete?(competence)
      release = TerminologyRelease.active.find_by(kind: "sigtap", version: competence)
      return false unless release && SigtapFinancing.exists?(release_id: release.id)
      return false unless SigtapProcedureCompatibility.exists?(release_id: release.id, principal_code: OCI)

      SigtapProcedureInstrument.where(release_id: release.id, procedure_code: SigtapSample::APAC_CODES)
                               .distinct.count(:procedure_code) == SigtapSample::APAC_CODES.size
    end

    def cid10!
      status = DevTerminology.add_cid10!(codes: CID10.transform_values { |description| [ description, nil ] }, version: CID10_VERSION,
                                         label: "semente da regulação por laudo: CID-10")
      warn "[seeds] regulação por laudo: CID-10 ativa não é o recorte de dev — diagnósticos dos laudos não republicados" if status == :real_cid10
      status
    end

    # --- configuração da cidade -------------------------------------------

    # A reguladora do 26a autoriza laudo (Q1): cadastro profissional (sem o papel
    # health_professional, gravado direto, como o da farmácia) e o vínculo de
    # nível superior na central de regulação.
    def authorizer!(slug, admin)
      regulator = User.find_by!(email_address: "#{RegulationCrew::REGULATOR[:email_prefix]}@#{slug}.demo")
      unless regulator.professional
        seed = "#{slug}:regulation-apac:authorizer"
        Professional.create!(user: regulator, professional_name: RegulationCrew::REGULATOR[:name], council: "CRM",
                             council_state: CityProfile.current&.uf.presence || "PR", registration_number: (Zlib.crc32(seed) % 90_000 + 10_000).to_s,
                             cns: Professionals::Cns.generate(seed))
        regulator.reload
      end
      professional = regulator.professional
      professional.update!(cpf: DigitalSignatureCrew.free_cpf_for(slug, professional)) if professional.cpf.blank?
      unit = HealthUnit.find_or_create_by!(name: REGULATION_UNIT) do |new_unit|
        new_unit.kind = "other"
        new_unit.cnes = dev_cnes(REGULATION_UNIT)
      end
      ProfessionalCrew.send(:ensure_link, professional, unit, AUTHORIZER_CBO, admin)
      regulator.reload
    end

    def ranges!(admin)
      year = Time.zone.today.year
      RANGES.each do |kind, digit|
        next if AuthorizationNumberRange.exists?(kind: kind, fifth_digit: digit, year: year)

        check!(Regulation::SaveNumberRange.call(attrs: { "kind" => kind, "fifth_digit" => digit, "year" => year, "first_number" => RANGE_FIRST,
                                                         "last_number" => RANGE_LAST }, by: admin), "faixa #{kind} #{digit}")
      end
    end

    def range_rows
      AuthorizationNumberRange.where(year: Time.zone.today.year).order(:kind, :fifth_digit).map do |range|
        { kind: range.kind, fifth_digit: range.fifth_digit, year: range.year, first: range.first_number, last: range.last_number }
      end
    end

    def providers!(admin)
      PROVIDERS.transform_values do |spec|
        provider = CareProvider.find_by(name: spec[:name]) ||
                   check!(CareRegulation::SaveProvider.call(attrs: { "name" => spec[:name], "kind" => spec[:kind], "cnes" => dev_cnes(spec[:name]),
                                                                     "default_performer_cbo" => spec[:cbo] }, by: admin),
                          "prestador #{spec[:name]}").payload.fetch(:provider)
        next provider if provider.default_performer_cbo.present?

        check!(CareRegulation::SaveProvider.call(attrs: { "default_performer_cbo" => spec[:cbo] }, by: admin, provider: provider),
               "CBO padrão de #{spec[:name]}").payload.fetch(:provider)
      end
    end

    # Ofertas do mês corrente pelo SaveOffer (o procedimento do laudo só resolve com o interruptor ligado).
    def offers!(providers, admin)
      month = Time.zone.today.beginning_of_month
      OFFERS.to_h do |key, spec|
        provider = providers.fetch(key)
        offer = CareOffer.find_by(care_provider_id: provider.id, target_type: "procedure", target_code: spec[:code], month: month) ||
                check!(CareRegulation::SaveOffer.call(attrs: { "provider_id" => provider.id, "target_type" => "procedure",
                                                               "target_code" => spec[:code], "month" => month.strftime("%Y-%m"),
                                                               "quantity" => spec[:quantity], "performer_cbo" => PROVIDERS.fetch(key)[:cbo] },
                                                      by: admin), "oferta #{spec[:code]}").payload.fetch(:offer)
        [ key, offer ]
      end
    end

    # A linha da FPO da OCI na competência corrente: teto para CEILING_AUTHORIZATIONS
    # autorizações pelo valor SIGTAP da competência (a pesquisa achou teto zero no real).
    def fpo!(provider, admin)
      competence = Time.zone.today.strftime("%Y%m")
      existing = FpoLine.find_by(care_provider_id: provider.id, competence: competence, level: "procedure", code: OCI, financing: "faec",
                                 faec_program: OCI_PROGRAM)
      return existing if existing

      procedure = SigtapProcedure.find_by(release_id: Terminology::Sigtap.release_for(competence)&.id, code: OCI)
      cents = procedure&.amount_total_cents.to_i
      raise "semente da regulação por laudo: a OCI #{OCI} sem valor na SIGTAP de #{competence}" unless cents.positive?

      attrs = { "competence" => competence, "care_provider_id" => provider.id, "level" => "procedure", "code" => OCI, "financing" => "faec",
                "faec_program" => OCI_PROGRAM, "quantity" => CEILING_AUTHORIZATIONS, "amount_cents" => cents * CEILING_AUTHORIZATIONS }
      check!(Regulation::SaveFpoLine.call(attrs: attrs, by: admin), "linha da FPO").payload.fetch(:line)
    end

    def per_authorization_cents(line)
      SigtapProcedure.find_by(release_id: Terminology::Sigtap.release_for(line.competence)&.id, code: OCI)&.amount_total_cents.to_i
    end

    # --- pessoas e pedidos ------------------------------------------------

    def person_spec(spec) = spec.merge(person: PEOPLE.fetch(spec[:who]))

    # O pedido existente é retomado; senão a consulta da médica, o rascunho por
    # laudo (apac: true) e a finalização que o promove.
    def request!(slug, ddd, spec, unit, doctor)
      citizen = RegulationCrew.send(:citizen!, slug, ddd, person_spec(spec))
      existing = RegulationCrew.request_of(slug, spec)
      return existing if existing && existing.status != "draft"

      consultation = existing&.consultation || consultation!(slug, unit, doctor, citizen, spec)
      unless existing
        drafted = CareRegulation::SaveDraft.call(consultation: consultation, attrs: draft_attrs(spec), by: doctor, apac: true)
        check!(drafted, "rascunho do laudo #{spec[:kind]}")
        visit = VISIT.merge("evaluated_problems" => [ { "terminology" => "cid10", "code" => spec[:cid10], "action" => "add" } ])
        check!(Consultations::SaveDraft.call(consultation: consultation.reload, params: visit, by: doctor), "consulta do laudo #{spec[:kind]}")
      end
      finalized = Consultations::Finalize.call(consultation: consultation.reload, outcome_params: { "outcome" => "discharged" }, by: doctor)
      check!(finalized, "finalização do laudo #{spec[:kind]}")
      request = RegulationCrew.request_of(slug, spec)
      raise "semente da regulação por laudo: laudo #{spec[:kind]} não promovido" unless request && request.status != "draft"

      request
    end

    def consultation!(slug, unit, doctor, citizen, spec)
      attendance = ClinicalRecordCrew.checked_in!(slug, unit, citizen, "regulacao-laudo-#{spec[:n]}")
      called = Attendances::Call.call(attendance: attendance, health_unit_id: unit.id, by: doctor)
      check!(called, "chamada do laudo #{spec[:kind]}")
      started = check!(Consultations::Start.call(attendance: attendance.reload, by: doctor), "consulta do laudo #{spec[:kind]}")
      started.payload.fetch(:consultation)
    end

    def draft_attrs(spec)
      { "type" => spec[:type], "target_code" => spec[:code], "authorization_kind" => spec[:kind], "cid10" => spec[:cid10],
        "justification" => spec[:justification], "suggested_color" => spec[:color], "laudo" => spec[:laudo],
        "procedures" => spec[:procedures].map { |code, role| { "sigtap_code" => code, "role" => role, "quantity" => 1 } } }
    end

    # Retoma o pedido até a situação da tabela; o que saiu do caminho na prova fica como está.
    def advance!(request, spec, offers, regulator, admin)
      request.reload
      authorize!(request, spec, offers, regulator, admin) if request.status == "pending"
      request.reload
      return unless spec[:performed] && request.status == "authorized" && request.current_authorization&.stage == "issued"

      procedure = request.requested_procedures.find_by!(sigtap_code: spec[:performed])
      return if procedure.performed_at

      check!(Regulation::MarkPerformed.call(request: request, procedure: procedure, performed_at: Time.zone.today.iso8601,
                                            version: request.version, by: regulator), "realizado #{spec[:performed]}")
    end

    # Cor confirmada (igual à sugerida). A AIH sai no momento `after` (aguarda a
    # revisão) e a cidade volta a `before` em seguida.
    def authorize!(request, spec, offers, regulator, admin)
      after = spec[:moment] == "after"
      moment!("after", admin) if after
      authorized = CareRegulation::Authorize.call(request: request, offer_id: offers.fetch(spec[:provider]).id, version: request.version,
                                                  by: regulator, color: spec[:color], apac: true)
      check!(authorized, "autorização do laudo #{spec[:kind]}")
    ensure
      moment!("before", admin) if after
    end

    def moment!(moment, admin)
      setting = RegulationApacSetting.current
      return if setting.authorization_moment == moment

      check!(Regulation::SaveApacSettings.call(attrs: { "authorization_moment" => moment }, expected_version: setting.version, by: admin),
             "momento #{moment}")
    end

    # CPF já vem do par; CNS e demografia (raça/cor e endereço) completos, como a remessa APAC pede (Q46).
    def demographics!(slug, spec, patient)
      patient.update!(cns: Professionals::Cns.generate("#{slug}:regulation-apac:patient:#{spec[:who]}")) if patient.cns.blank?
      return if patient.race_color.present?

      person = PEOPLE.fetch(spec[:who])
      parsed = check!(Patients::Demographics.parse("race_color" => person[:race_color], "address_zip" => person[:zip],
                                                   "address_street" => person[:street], "address_number" => person[:number],
                                                   "address_district" => person[:district]), "demografia de #{spec[:who]}")
      saved = patient.with_lock { Patients::Demographics.save!(patient, parsed.payload.fetch(:values)) }
      check!(saved, "demografia de #{spec[:who]}")
    end

    def request_rows(requests)
      requests.values.map do |request|
        rows = request.requested_procedures.to_a
        { kind: request.authorization_kind, status: request.status, stage: request.current_authorization&.stage,
          procedures: rows.size, performed: rows.count(&:performed?) }
      end
    end
  end
end
