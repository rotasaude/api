require "csv"
require "zlib"
require_relative "dev_terminology"

# Semente de dev do módulo 27 (insumos na farmácia e programas de diabetes e
# estomia), para a prova no navegador. Dev é fictício mas imita o real, e TUDO
# passa pelos comandos do módulo (CatalogImport, RecordEntry, SaveRules,
# RecordExternal, DispenseSupplies, DeviceModels::Save, DeviceLoans::Lend), com
# as datas passadas vindas do `now:` de cada comando.
#
# Plataforma (`seed_platform!`): sete materiais fictícios com CATMAT reservado
# 99xxxxx (o nome leva "FICTICIO"), pela CatalogImport com um cliente de
# bancada (nunca a rede): tira, lanceta, seringa de insulina, agulha de caneta,
# bolsa de estomia e gaze (`other`). A bolsa recebe o `sigtap_code` pelo
# Supplies::SigtapMap real (a descrição "FECHADA" dá 0701050012; fora de
# Rota.deployed? a regra `review: true` vale, Q18). A SIGTAP de dev ganha os
# quatro códigos de estomia como BPA-I "02" com teto de 30 (SigtapSample, via
# DevTerminology.ensure_sigtap!; nomes e teto FICTÍCIOS, o gate da Q14 confere
# o real) e a CID-10 de dev ganha Z932/Z933. Catálogo ou SIGTAP reais ativos
# nunca são tocados.
#
# Cidade (`seed_current_city`): em Curitiba, os interruptores `pharmacy_supplies`,
# `supply_programs` e `procedure_billing` ligados; as regras de cota (modelo "São
# Paulo": diabetes por prescrição, com teto; Maringá recebe o modelo "Campinas":
# diabetes fixo; estomia fixa nas duas); o "Ambulatório de Estomaterapia" (kind
# `other`, com CNES, ponto de estomia, a enfermeira responsável com vínculo ativo
# e farmácia própria); os lotes de cada material no central, na UBS e (só a
# bolsa) no ambulatório; os pacientes fictícios e as inscrições; uma retirada de
# diabetes; o glicosímetro com a tira compatível e um empréstimo ativo; e a
# planilha `tmp/supply_enrollment_import_ok.csv` para a tela de importação.
#
# Um caso por motivo de recusa (ver PROOF; o relatório da task traz o passo a
# passo): quota_exceeded, enrollment_expired, item_not_in_program,
# not_ostomy_service, patient_without_cns, sigtap_max_quantity, serial_in_use e
# identifier_conflict (no CSV). Roda depois do PharmacyCrew e do BillingCrew
# (UBS Jardim das Flores, farmácia, equipe, enfermeira). Idempotente: cada peça
# é achada por chave estável antes de criar. Só dev; só Curitiba (e as regras
# de Maringá).
class SuppliesCrew
  DEV_MAINTAINER = "dev@local".freeze
  UBS = "UBS Jardim das Flores".freeze
  OSTOMY_UNIT = "Ambulatório de Estomaterapia".freeze
  OSTOMY_PHARMACY = "Farmácia do Ambulatório de Estomaterapia".freeze
  NURSE = "enfermeira".freeze
  NURSE_CBO = "223505".freeze
  CSV_PATH = Rails.root.join("tmp/supply_enrollment_import_ok.csv")
  CSV_HEADER = %w[programa cpf cns cid10 tipo_insulina aplicacoes_dia medicoes_dia tipo_estoma validade cnes_unidade].freeze
  FEATURES = [ Supplies::Gate::KEY, SupplyPrograms::Gate::KEY, Billing::Gate::KEY ].freeze

  # Material fictício: CATMAT 99xxxxx reservado. `pdm` e a descrição são o que o
  # Groups e o SigtapMap leem (o CATMAT real tem o mesmo formato).
  ITEMS = {
    strip: { code: 9_900_101, klass: 6550, pdm: 402, pdm_name: "TIRA REAGENTE",
             description: "TIRA REAGENTE, TIPO: GLICOSE, APLICAÇÃO: MEDIÇÃO GLICEMIA CAPILAR (ITEM FICTICIO DE DEV)" },
    lancet: { code: 9_900_102, klass: 6550, pdm: 7001, pdm_name: "LANCETA", description: "LANCETA, TIPO: DESCARTÁVEL, CALIBRE: 28G (ITEM FICTICIO DE DEV)" },
    syringe: { code: 9_900_103, klass: 6515, pdm: 8001, pdm_name: "SERINGA",
               description: "SERINGA, TIPO: INSULINA, CAPACIDADE: 1 ML, AGULHA: 6 MM (ITEM FICTICIO DE DEV)" },
    needle: { code: 9_900_104, klass: 6515, pdm: 8002, pdm_name: "AGULHA P/ CANETA INSULINA",
              description: "AGULHA P/ CANETA INSULINA, CALIBRE: 32G, COMPRIMENTO: 4 MM (ITEM FICTICIO DE DEV)" },
    bag: { code: 9_900_105, klass: 6515, pdm: 19_897, pdm_name: "SISTEMA P/ ESTOMIA",
           description: "SISTEMA P/ ESTOMIA, APLICAÇÃO: INTESTINAL, TIPO: BOLSA FECHADA, MODELO: COLOSTOMIA (ITEM FICTICIO DE DEV)" },
    gauze: { code: 9_900_106, klass: 6515, pdm: 9001, pdm_name: "GAZE", description: "GAZE, TIPO: HIDRÓFILA, DIMENSÃO: 7,5 X 7,5 CM (ITEM FICTICIO DE DEV)" }
  }.freeze
  BAG_SIGTAP = "0701050012".freeze

  # Pessoas fictícias (nomes e documentos inventados; CPF e CNS com dígito verificador válido e estáveis pela semente).
  PEOPLE = {
    rosangela: { name: "Rosângela Aparecida Menezes", sex: "female", born: "1961-03-18", mother: "Maria da Glória Menezes" },
    walter: { name: "Walter Henrique Sampaio", sex: "male", born: "1954-09-02", mother: "Lúcia Helena Sampaio" },
    neuza: { name: "Neuza Maria Gouveia", sex: "female", born: "1949-11-25", mother: "Ana Rita Gouveia" },
    osvaldo: { name: "Osvaldo Pereira Dias", sex: "male", born: "1958-06-30", mother: "Cecília Pereira Dias", cns: false },
    eliane: { name: "Eliane Cristina Braga", sex: "female", born: "1972-01-14", mother: "Terezinha Braga" },
    jorge: { name: "Jorge Luiz Ferraz", sex: "male", born: "1966-08-09", mother: "Helena Ferraz" },
    ivone: { name: "Ivone Batista Carvalho", sex: "female", born: "1969-05-21", mother: "Dalva Batista" },
    marlene: { name: "Marlene de Fátima Kowalski", sex: "female", born: "1957-12-03", mother: "Josefa Kowalski" },
    sebastiao: { name: "Sebastião Roberto Nunes", sex: "male", born: "1963-02-27", mother: "Aparecida Nunes" },
    claudio: { name: "Cláudio Antônio Ribeiro", sex: "male", born: "1975-10-16", mother: "Neide Ribeiro" },
    adelaide: { name: "Adelaide Moreira Pinto", sex: "female", born: "1952-07-08", mother: "Zilda Moreira" }
  }.freeze

  # Quem tem inscrição e retirada (dias atrás). O laudo externo é fictício.
  ENROLLMENTS = {
    rosangela: { program: "diabetes", cid10: "E11", opened_days_ago: 20, valid_in_days: 60, unit: :ubs,
                 profile: { "insulin_type" => "nph", "applications_per_day" => 2, "measurements_per_day" => 3 },
                 report: { "professional_name" => "Dr. Fábio Augusto Lemos", "council" => "CRM", "council_state" => "PR", "council_number" => "31842" } },
    walter: { program: "diabetes", cid10: "E11", opened_days_ago: 120, valid_in_days: -45, unit: :ubs,
              profile: { "insulin_type" => "regular", "applications_per_day" => 1, "measurements_per_day" => 2 },
              report: { "professional_name" => "Dra. Simone Tavares Pires", "council" => "CRM", "council_state" => "PR", "council_number" => "27519" } },
    neuza: { program: "ostomy", cid10: "Z933", opened_days_ago: 30, valid_in_days: 60, unit: :ostomy, profile: { "stoma_type" => "colostomy" },
             report: { "professional_name" => "Carla Nogueira Prado", "council" => "COREN", "council_state" => "PR", "council_number" => "415237" } },
    osvaldo: { program: "ostomy", cid10: "Z933", opened_days_ago: 30, valid_in_days: 60, unit: :ostomy, profile: { "stoma_type" => "colostomy" },
               report: { "professional_name" => "Carla Nogueira Prado", "council" => "COREN", "council_state" => "PR", "council_number" => "415237" } }
  }.freeze

  # Retirada da Rosângela (50 das 90 tiras e 30 das 60 seringas do ciclo): saldo parcial, ciclo aberto.
  WITHDRAWAL = { person: :rosangela, days_ago: 10, role: "assistant",
                 lines: [ [ :strip, "50" ], [ :syringe, "30" ] ],
                 collector: { "name" => "Sônia Aparecida Menezes", "document" => "MG-4.567.890" } }.freeze

  # Estoque (invoice por local). Quantidades: [central, UBS, ambulatório].
  STOCK = { strip: %w[3000 1200 0], lancet: %w[3000 1200 0], syringe: %w[2000 800 0], needle: %w[2000 800 0], bag: %w[400 60 300],
            gauze: %w[1000 300 0] }.freeze
  STOCK_DAYS_AGO = 45
  LOT_DAYS = 365

  # Regras de cota. Curitiba: modelo "São Paulo" (por prescrição, com teto); Maringá: modelo "Campinas" (fixo). Estomia: fixa nas duas.
  QUOTA_RULES = {
    "curitiba" => {
      "diabetes" => [
        { "group" => "glucose_strip", "kind" => "per_prescription", "factor_field" => "measurements_per_day", "cap" => 150 },
        { "group" => "lancet", "kind" => "per_prescription", "factor_field" => "measurements_per_day", "cap" => 150 },
        { "group" => "insulin_syringe", "kind" => "per_prescription", "factor_field" => "applications_per_day", "cap" => 120,
          "profile_match" => { "insulin_type" => %w[nph regular] } },
        { "group" => "pen_needle", "kind" => "per_prescription", "factor_field" => "applications_per_day", "cap" => 120,
          "profile_match" => { "insulin_type" => %w[analog] } }
      ],
      "ostomy" => [ { "group" => "ostomy_bag", "kind" => "fixed", "quantity" => 60 } ]
    },
    "maringa" => {
      "diabetes" => [
        { "group" => "glucose_strip", "kind" => "fixed", "quantity" => 100 },
        { "group" => "lancet", "kind" => "fixed", "quantity" => 100 },
        { "group" => "insulin_syringe", "kind" => "fixed", "quantity" => 60, "profile_match" => { "insulin_type" => %w[nph regular] } },
        { "group" => "pen_needle", "kind" => "fixed", "quantity" => 60, "profile_match" => { "insulin_type" => %w[analog] } }
      ],
      "ostomy" => [ { "group" => "ostomy_bag", "kind" => "fixed", "quantity" => 60 } ]
    }
  }.freeze

  DEVICE = { name: "Glicosímetro Medidor G100 (fictício)", kind: "glucometer", supplier: "Fornecedora Fictícia de Aparelhos Ltda.",
             serial: "GT-2026-0001", person: :rosangela, days_ago: 15 }.freeze

  # Linhas do CSV (validade = hoje + 6 meses, calculada a cada rodada). `code`: o que a conferência da tela deve mostrar.
  CSV_ROWS = [
    { code: "valid", program: "diabetes", person: :eliane, cid10: "E11", insulin: "nph", apps: "2", meas: "3", unit: :ubs },
    { code: "valid", program: "estomia", person: :jorge, cid10: "Z933", stoma: "colostomia", unit: :ostomy },
    { code: "valid", program: "diabetes", person: :ivone, cid10: "E11", insulin: "analogica", apps: "3", meas: "4", unit: :ubs },
    { code: "invalid_program", program: "hemofilia", person: :marlene, cid10: "E11", insulin: "nph", apps: "2", meas: "3", unit: :ubs },
    { code: "invalid_cpf", program: "diabetes", cpf: "123.456.789-00", cid10: "E11", insulin: "nph", apps: "2", meas: "3", unit: :ubs },
    { code: "invalid_cns", program: "diabetes", cns: "123456789012345", cid10: "E11", insulin: "nph", apps: "2", meas: "3", unit: :ubs },
    { code: "person_not_found", program: "diabetes", cpf: :ghost, cid10: "E11", insulin: "nph", apps: "2", meas: "3", unit: :ubs },
    { code: "identifier_conflict", program: "diabetes", person: :eliane, cns_of: :jorge, cid10: "E11", insulin: "nph", apps: "2", meas: "3", unit: :ubs },
    { code: "invalid_cid10", program: "diabetes", person: :adelaide, cid10: "Q999", insulin: "nph", apps: "2", meas: "3", unit: :ubs },
    { code: "cid_not_in_program", program: "diabetes", person: :sebastiao, cid10: "I10", insulin: "nph", apps: "2", meas: "3", unit: :ubs },
    { code: "invalid_profile", program: "diabetes", person: :claudio, cid10: "E11", insulin: "insulina rapida", apps: "2", meas: "3", unit: :ubs },
    { code: "invalid_validity", program: "estomia", person: :marlene, cid10: "Z933", stoma: "ileostomia", unit: :ostomy, valid: :past },
    { code: "unit_unknown", program: "estomia", person: :sebastiao, cid10: "Z933", stoma: "urostomia", cnes: "0000000" },
    { code: "enrollment_exists", program: "diabetes", person: :rosangela, cid10: "E11", insulin: "nph", apps: "2", meas: "3", unit: :ubs },
    { code: "duplicate_line", program: "diabetes", person: :eliane, cid10: "E11", insulin: "nph", apps: "2", meas: "3", unit: :ubs }
  ].freeze

  # Mapa da prova: motivo de recusa (ou tela) → o caso semeado. Só chaves e nomes de papel, nunca dado de paciente.
  PROOF = {
    "quota_exceeded" => "Rosângela, diabetes, UBS: 60 tiras (saldo 40 de 90)",
    "enrollment_expired" => "Walter, diabetes vencida, UBS: qualquer item da cota",
    "item_not_in_program" => "Rosângela, UBS: a gaze (other) fora do programa",
    "not_ostomy_service" => "Neuza, estomia, na Farmácia da UBS (sem ponto de estomia): a bolsa",
    "patient_without_cns" => "Osvaldo, estomia, no Ambulatório de Estomaterapia: a bolsa",
    "sigtap_max_quantity" => "Neuza, no Ambulatório de Estomaterapia: 31 bolsas (cota 60, teto SIGTAP 30)",
    "serial_in_use" => "Empréstimo: o serial GT-2026-0001 já é da Rosângela; emprestar a outra pessoa",
    "identifier_conflict" => "tmp/supply_enrollment_import_ok.csv: CPF da Eliane com o CNS do Jorge"
  }.freeze

  CID10 = { "Z932" => [ "Presença de ileostomia", nil ], "Z933" => [ "Presença de colostomia", nil ] }.freeze

  # Cliente de bancada da CatalogImport: as linhas fictícias da classe e a unidade "UNIDADE" de cada PDM (nunca a rede).
  class BenchClient
    def initialize(class_code) = @class_code = class_code

    def fetch_all
      ITEMS.values.select { |spec| spec[:klass] == @class_code }.map do |spec|
        Medications::Catmat::Client.build_row({ "codigoItem" => spec[:code], "codigoPdm" => spec[:pdm], "nomePdm" => spec[:pdm_name],
                                                "descricaoItem" => spec[:description], "statusItem" => true,
                                                "dataHoraAtualizacao" => "2026-01-05T10:00:00.000000" }, class_code: @class_code)
      end
    end

    def fetch_units
      ITEMS.values.to_h { |spec| [ spec[:pdm], [ Medications::Catmat::UnitRow.new(sigla: "UN", nome: "UNIDADE", capacidade: nil, sequencia: 1) ] ] }
    end
  end

  class << self
    # Catálogo fictício de materiais, SIGTAP de estomia e CID-10 de estomia. Nunca toca catálogo, SIGTAP ou CID-10 reais.
    def seed_platform!
      guard_environment!
      competences = [ (Time.zone.today << 1).strftime("%Y%m"), Time.zone.today.strftime("%Y%m") ]
      sigtap = DevTerminology.ensure_sigtap!(codes: SigtapSample::OSTOMY_CODES, competences: competences, label: "semente dos insumos: SIGTAP")
      cid10 = DevTerminology.add_cid10!(codes: CID10, version: "dev-insumos", label: "semente dos insumos: CID-10")
      { catalog: catalog!, sigtap: sigtap, cid10: cid10 }
    end

    def seed_current_city(slug:, admin:, password: nil)
      guard_environment!
      rules = rules!(slug, admin)
      return off("fora (só as regras de #{slug})", rules) unless slug == "curitiba"

      maintainer = Maintainer.find_by(email_address: DEV_MAINTAINER)
      return off("desligado (sem mantenedor #{DEV_MAINTAINER})", rules) unless maintainer

      catalog = ITEMS.transform_values { |spec| SupplyCatalogItem.find_by(catmat_code: spec[:code]) }
      return off("sem o catálogo fictício (catálogo real ativo ou seed_platform! não rodou)", rules) if catalog.values.any?(&:nil?)

      city = City.find(Current.city.id)
      FEATURES.each { |key| Platform::Features.set!(city: city, key: key, enabled: true, maintainer: maintainer) }
      CityCatalog.reset_cache!
      place = place!(slug, admin)
      stock!(catalog, place)
      people = people!(slug)
      device_model = device_model!(catalog.fetch(:strip), admin)
      enrolled = enrollments!(people, place, admin: admin)
      withdrawal!(people, enrolled, place, catalog, billing: Billing::Gate.enabled?(city))
      loan!(people, place, device_model)
      sheet = sheet!(people, place)
      { switch: "ligado (#{FEATURES.join(', ')})", rules: rules, locations: place.values_at(:ubs_location, :ostomy_location).map(&:name),
        enrollments: SupplyEnrollment.group(:status).count.sort.to_h, csv: sheet }
    end

    def summary_lines(result)
      lines = [ "[seeds] insumos ...... #{result[:switch]}" ]
      lines << "[seeds]               regras de cota: #{result[:rules]}" if result[:rules]
      return lines unless result[:locations]

      lines + [ "[seeds]               locais #{result[:locations].join(' e ')}; inscrições #{result[:enrollments].map { |k, v| "#{k} #{v}" }.join(', ')}",
                "[seeds]               planilha de importação (fictícia): #{result[:csv]}",
                "[seeds]               casos da prova: #{PROOF.keys.join(', ')}" ]
    end

    private

    def guard_environment!
      raise "semente dos insumos: ambiente implantado; a semente é só de dev" if Rota.deployed?
    end

    def off(switch, rules = nil) = { switch: switch, rules: rules }

    def check!(result, what)
      raise "semente dos insumos: #{what} recusado (#{result.reason} #{result.details.slice(:path, :problems)})" if result.failure?

      result
    end

    # --- plataforma -----------------------------------------------------------

    # Catálogo de bancada: nunca a rede. Só quando não há material real ativo
    # (a importação trata o que sumiu da fonte como removido).
    def catalog!
      codes = ITEMS.values.map { |spec| spec[:code] }
      return :complete if SupplyCatalogItem.where(catmat_code: codes, status: "active").count == codes.size
      return :real_catalog if SupplyCatalogItem.where(status: "active").where.not(catmat_code: codes).exists?

      result = Supplies::CatalogImport.call(by: "db:seed", client_for: ->(klass) { BenchClient.new(klass) })
      raise "semente dos insumos: catálogo recusado (#{result.reason} #{result.details.inspect})" if result.failure?

      :imported
    end

    # --- cidade ---------------------------------------------------------------

    # Só quando a cidade ainda não tem regra ativa do programa (o que a prova mexeu fica).
    def rules!(slug, admin)
      set = QUOTA_RULES[slug]
      return nil unless set

      saved = set.filter_map do |program, rules|
        next if SupplyQuotaRule.exists?(program: program, replaced_at: nil)

        check!(SupplyPrograms::SaveRules.call(program: program, rules: rules, expected_version: SupplyQuotaRuleSet.version_of(program), by: admin),
               "regras de #{program}")
        program
      end
      saved.empty? ? "já gravadas" : "gravadas em #{saved.join(' e ')} (#{slug == 'curitiba' ? 'modelo São Paulo' : 'modelo Campinas'})"
    end

    # { ubs:, ostomy:, central_location:, ubs_location:, ostomy_location:, keeper:, pharmacist:, assistant:, nurse: }
    def place!(slug, admin)
      ubs = HealthUnit.find_by!(name: UBS)
      ubs.update!(cnes: cnes_for(slug, UBS)) if ubs.cnes.nil?
      ostomy = ostomy_unit!(slug, admin)
      central = StockLocation.find_by!(kind: "central")
      ubs_location = StockLocation.find_by!(health_unit_id: ubs.id, kind: "unit")
      ostomy_location = StockLocation.find_by(health_unit_id: ostomy.id, kind: "unit") ||
                        check!(Pharmacy::SaveLocation.call(attrs: { "kind" => "unit", "name" => OSTOMY_PHARMACY, "health_unit_id" => ostomy.id }, by: admin),
                               "farmácia do ambulatório").payload.fetch(:location)
      staff = { keeper: user!(slug, "almoxarifado"), pharmacist: user!(slug, "farmacia"), assistant: user!(slug, "farmacia.auxiliar") }
      { keeper: %w[stock_keeper], pharmacist: %w[pharmacist], assistant: %w[pharmacy_assistant] }.each do |key, (role)|
        link = Pharmacy::LinkStaff.add(location: ostomy_location, user_id: staff.fetch(key).id, role: role, by: admin)
        check!(link, "vínculo de #{key} ao ambulatório") unless link.ok? || link.reason == :already_linked
      end
      { ubs: ubs, ostomy: ostomy, central_location: central, ubs_location: ubs_location, ostomy_location: ostomy_location,
        nurse: user!(slug, NURSE) }.merge(staff)
    end

    def user!(slug, prefix) = User.find_by!(email_address: "#{prefix}@#{slug}.demo")

    def cnes_for(slug, name) = (Zlib.crc32("cnes:#{slug}:#{name}") % 9_000_000 + 1_000_000).to_s

    # Ambulatório (nunca UBS), com CNES e a enfermeira responsável com vínculo ativo, como o HealthUnitsController grava.
    def ostomy_unit!(slug, admin)
      unit = HealthUnit.find_or_create_by!(name: OSTOMY_UNIT) do |u|
        u.kind = "other"
        u.cnes = cnes_for(slug, OSTOMY_UNIT)
      end
      nurse = user!(slug, NURSE)
      professional = nurse.professional or raise "semente dos insumos: a enfermeira não tem perfil profissional (rode o ProfessionalCrew)"
      unless professional.links.active.exists?(health_unit_id: unit.id, cbo_code: NURSE_CBO)
        check!(Professionals::OpenLink.call(professional: professional, health_unit_id: unit.id, cbo_code: NURSE_CBO, by: admin), "vínculo da enfermeira")
      end
      unit.update!(ostomy_service: true, ostomy_responsible_professional: professional) unless unit.ostomy_service && unit.ostomy_responsible_professional_id
      unit
    end

    # Uma nota por local, com todos os materiais; achada pelo número do documento.
    def stock!(catalog, place)
      keeper = place.fetch(:keeper)
      at = Time.current - STOCK_DAYS_AGO.days
      { central_location: [ 0, "NF-SUP-CEN-0001" ], ubs_location: [ 1, "NF-SUP-UBS-0001" ], ostomy_location: [ 2, "NF-SUP-AMB-0001" ] }.each do |key, (column, number)|
        location = place.fetch(key)
        next if StockEntry.exists?(stock_location_id: location.id, kind: "invoice", document_number: number)

        rows = STOCK.filter_map do |item, quantities|
          quantity = quantities.fetch(column)
          next if quantity == "0"

          { "supply_catalog_item_id" => catalog.fetch(item).id, "lot_number" => "#{number.split('-')[2]}-#{ITEMS.fetch(item)[:code]}",
            "expires_on" => (at.to_date + LOT_DAYS).iso8601, "quantity" => quantity }
        end
        result = Pharmacy::RecordEntry.call(location: location, kind: "invoice", document: { "number" => number, "supplier" => "Distribuidora Fictícia de Insumos Ltda." },
                                            items: rows, by: keeper, catalog: catalog.values.index_by(&:id), now: at, supplies: true)
        check!(result, "nota #{number}")
      end
    end

    # Cada pessoa por CPF; sem o CNS só quem diz `cns: false` (o caso do patient_without_cns).
    def people!(slug)
      PEOPLE.to_h do |key, spec|
        seed = "#{slug}:supplies:#{key}"
        cpf = cpf_for(seed)
        patient = Patient.find_by(cpf: cpf) ||
                  Patient.create!(cpf: cpf, cns: (Professionals::Cns.generate(seed) unless spec[:cns] == false), full_name: spec[:name], mother_name: spec[:mother],
                                  sex: spec[:sex], birth_date: spec[:born])
        [ key, patient ]
      end
    end

    # CPF fictício com os dois dígitos verificadores válidos, estável pela semente.
    def cpf_for(seed)
      (0..).each do |attempt|
        base = Digest::SHA256.hexdigest("#{seed}:#{attempt}").scan(/\d/).join[0, 9].ljust(9, "1")
        next if base.chars.uniq.size == 1

        nums = base.chars.map(&:to_i)
        first = CitizenIdentity::Cpf.check_digit(nums)
        return base + first.to_s + CitizenIdentity::Cpf.check_digit(nums + [ first ]).to_s
      end
    end

    def device_model!(strip, admin)
      existing = DeviceModel.where("lower(name) = ?", DEVICE[:name].downcase).first
      return existing if existing

      attrs = { "name" => DEVICE[:name], "kind" => DEVICE[:kind], "supplier" => DEVICE[:supplier], "compatible_supply_catalog_item_id" => strip.id }
      check!(DeviceModels::Save.call(attrs: attrs, by: admin), "modelo de glicosímetro").payload.fetch(:model)
    end

    # Pelo RecordExternal, na data de cada uma; a vencida nasce válida (a validade vencida depois que a data passa).
    def enrollments!(people, place, admin:)
      today = Time.zone.today
      active = SupplyQuotaRule.where(replaced_at: nil).order(:position).group_by(&:program)
      ENROLLMENTS.to_h do |key, spec|
        patient = people.fetch(key)
        existing = SupplyEnrollment.find_by(patient_id: patient.id, program: spec[:program])
        next [ key, existing ] if existing

        now = Time.current - spec[:opened_days_ago].days
        unit = spec[:unit] == :ostomy ? place.fetch(:ostomy) : place.fetch(:ubs)
        attrs = { "program" => spec[:program], "cid10" => spec[:cid10], "profile" => spec[:profile], "preferred_unit_id" => unit.id,
                  "valid_until" => (today + spec[:valid_in_days]).iso8601,
                  "external_report" => spec[:report].merge("issued_on" => (now.to_date - 5).iso8601) }
        result = SupplyPrograms::RecordExternal.call(patient: patient, attrs: attrs, by: admin, rules: active, now: now)
        [ key, check!(result, "inscrição de #{key}").payload.fetch(:enrollment) ]
      end
    end

    def withdrawal!(people, enrolled, place, catalog, billing:)
      spec = WITHDRAWAL
      enrollment = enrolled.fetch(spec[:person])
      return if Dispensation.exists?(supply_enrollment_id: enrollment.id)

      user = place.fetch(spec[:role].to_sym)
      role = spec[:role] == "assistant" ? "pharmacy_assistant" : "pharmacist"
      items = spec[:lines].map do |item, quantity|
        lot = StockLot.find_by!(supply_catalog_item_id: catalog.fetch(item).id, lot_number: "UBS-#{ITEMS.fetch(item)[:code]}")
        { "supply_catalog_item_id" => catalog.fetch(item).id, "lot_id" => lot.id, "quantity" => quantity }
      end
      result = Pharmacy::DispenseSupplies.call(location: place.fetch(:ubs_location), enrollment: enrollment, items: items, collector: spec[:collector],
                                               override: nil, by: user, role: role, catalog: catalog.values.index_by(&:id), billing: billing,
                                               now: Time.current - spec[:days_ago].days)
      check!(result, "retirada de insumos")
    end

    def loan!(people, place, model)
      return if DeviceLoan.exists?(serial_number: DEVICE[:serial])

      attrs = { "device_model_id" => model.id, "serial_number" => DEVICE[:serial], "term_accepted" => true }
      check!(DeviceLoans::Lend.call(location: place.fetch(:ubs_location), patient: people.fetch(DEVICE[:person]), attrs: attrs, by: place.fetch(:pharmacist),
                                    now: Time.current - DEVICE[:days_ago].days), "empréstimo do glicosímetro")
    end

    # --- planilha --------------------------------------------------------------

    # Só dado fictício (as pessoas da PEOPLE), no formato e com os valores em português da D14/Q29.
    def sheet!(people, place)
      today = Time.zone.today
      cnes = { ubs: place.fetch(:ubs).cnes, ostomy: place.fetch(:ostomy).cnes }
      lines = CSV_ROWS.map do |row|
        patient = people[row[:person]]
        cpf = row[:cpf] == :ghost ? cpf_for("supplies:csv:ghost") : (row[:cpf] || patient&.cpf)
        cns = row[:cns_of] ? people.fetch(row[:cns_of]).cns : row[:cns]
        validity = row[:valid] == :past ? today - 30 : today >> 6
        [ row[:program], cpf, cns, row[:cid10], row[:insulin], row[:apps], row[:meas], row[:stoma], validity.iso8601, row[:cnes] || cnes.fetch(row[:unit]) ]
      end
      FileUtils.mkdir_p(CSV_PATH.dirname)
      File.write(CSV_PATH, ([ CSV_HEADER ] + lines).map { |line| line.join(";") }.join("\n") + "\n")
      CSV_PATH.to_s
    end
  end
end
