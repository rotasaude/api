require "rails_helper"
require Rails.root.join("lib/signature_crew").to_s
require Rails.root.join("lib/professional_crew").to_s
require Rails.root.join("lib/triage_catalog_crew").to_s
require Rails.root.join("lib/screening_crew").to_s
require Rails.root.join("lib/clinical_record_crew").to_s
require Rails.root.join("lib/care_lines_crew").to_s
require Rails.root.join("lib/regulation_crew").to_s
require Rails.root.join("lib/regulation_apac_crew").to_s

# Semente de dev do módulo 26b (regulação por laudo) no banco de teste (nunca
# no de dev), com o elenco na ordem do db/seeds.rb até o RegulationCrew (a
# reguladora, a UBS, a médica, a recepção e os prestadores do 26a). A semente
# sob teste roda uma vez (api#159); quem chama `seed` de novo prova a segunda
# rodada. Cada exemplo prova o que a prova no navegador precisa achar sem
# preparo manual: interruptor, faixas de dev, autorizadora, FPO com teto não
# zero (a pesquisa achou teto zero no real, achado 3), a OCI emitida com um
# secundário feito, a AIH em revisão e o prestador sem FPO. A saída nunca leva
# dado de paciente, texto do laudo nem número de autorização.
RSpec.describe RegulationApacCrew, type: :model do
  include ActiveSupport::Testing::TimeHelpers

  # A cidade com os interruptores que a cadeia ligou, sempre com bloco (nunca Current.city solto).
  def in_city(&) = Current.set(city: City.find_by!(slug: TEST_CITY_A.slug), &)

  seed_once do
    Current.set(city: clinical_city!(record_mode: "off", enabled: false)) do
      create_default_protocol!
      admin = staff_with("admin@curitiba.demo", "municipal_admin")
      Maintainer.create!(email_address: "dev@local", password: "s3nha-forte-1", otp_secret: ROTP::Base32.random, otp_enabled_at: Time.current)
      city_profile!.update!(ibge_code: "4106902", uf: "PR")
      SignatureCrew.seed_current_city(slug: "curitiba", password: "dev-password")
      ProfessionalCrew.seed_current_city(slug: "curitiba", password: "dev-password", admin: admin)
      Territory::Seed.call(path: Territory::Seed.path_for("curitiba"))
      TriageCatalogCrew.seed_current_city(slug: "curitiba", ddd: "41")
      ScreeningCrew.seed_platform!
      ScreeningCrew.seed_current_city(slug: "curitiba", ddd: "41")
      ClinicalRecordCrew.seed_platform!
      ClinicalRecordCrew.seed_current_city(slug: "curitiba", ddd: "41")
      CareLinesCrew.seed_platform!
      RegulationCrew.seed_platform!
      CityCatalog.reset_cache!
    end
    in_city do
      CareLinesCrew.seed_current_city(slug: "curitiba", ddd: "41", password: "dev-password")
      RegulationCrew.seed_current_city(slug: "curitiba", ddd: "41", password: "dev-password")
    end
    @platform = described_class.seed_platform!
    @platform_again = described_class.seed_platform!
    CityCatalog.reset_cache!
    @seeded = in_city { described_class.seed_current_city(slug: "curitiba", ddd: "41") }
  end

  after do
    Rails.cache.clear
    OtpSender::Test.reset!
  end

  def seeded = @seeded

  def seed = in_city { described_class.seed_current_city(slug: "curitiba", ddd: "41") }

  def request_of(key) = RegulationCrew.request_of("curitiba", described_class::REQUESTS.fetch(key))

  def provider(key) = CareProvider.find_by!(name: described_class::PROVIDERS.fetch(key)[:name])

  def ceiling_line = FpoLine.find_by!(care_provider: provider(:clinic), competence: Time.zone.today.strftime("%Y%m"))

  it "a plataforma: a SIGTAP de dev com o faturamento do 26b (mês e anterior) e a CID-10 com os diagnósticos dos laudos" do
    today = Time.zone.today
    competences = [ (today << 1).strftime("%Y%m"), today.strftime("%Y%m") ]

    aggregate_failures do
      expect(@platform[:sigtap][:competences]).to eq(competences)
      expect(@platform_again).to eq(sigtap: { competences: competences, status: :complete }, cid10: :complete)
      competences.each do |competence|
        release = TerminologyRelease.active.find_by!(kind: "sigtap", version: competence)
        expect(SigtapFinancing.exists?(release_id: release.id)).to be(true)
        expect(SigtapProcedureCompatibility.exists?(release_id: release.id, principal_code: described_class::OCI)).to be(true)
        expect(SigtapProcedureInstrument.where(release_id: release.id, procedure_code: SigtapSample::APAC_CODES).distinct.count(:procedure_code))
          .to eq(SigtapSample::APAC_CODES.size)
      end
      expect(Terminology::SigtapBilling.loaded?).to be(true)
      expect(described_class::CID10.keys.map { |code| ClinicalTerms.find("cid10", code).present? }).to all(be(true))
    end
  end

  it "interruptor, momento before, faixas de dev (APAC 2 e 7, AIH 5) e a reguladora como autorizadora" do
    regulator = User.find_by!(email_address: "regulacao.municipal@curitiba.demo")
    ranges = AuthorizationNumberRange.where(year: Time.zone.today.year).pluck(:kind, :fifth_digit, :first_number, :last_number)

    aggregate_failures do
      expect(in_city { Regulation::ApacGate.usable?(Current.city) }).to be(true)
      expect(seeded[:switch]).to eq("ligado (care_regulation_apac)")
      expect(RegulationApacSetting.current.authorization_moment).to eq("before")
      expect(ranges).to contain_exactly([ "apac", "2", 1, 9_999 ], [ "apac", "7", 1, 9_999 ], [ "aih", "5", 1, 9_999 ])
      expect(regulator.professional).to have_attributes(council: "CRM", professional_name: RegulationCrew::REGULATOR[:name])
      expect(Professionals::Cns.valid?(regulator.professional.cns)).to be(true)
      expect(CitizenIdentity::Cpf.check_digits_ok?(regulator.professional.cpf)).to be(true)
      expect(regulator.professional.links.active.pluck(:cbo_code)).to eq([ described_class::AUTHORIZER_CBO ])
      expect(Regulation::Authorizer.check(user: regulator, request: request_of(:oci))).to eq(:ok)
    end
  end

  # A pesquisa (achado 3) achou o teto zero no real: a FPO de dev tem teto e saldo.
  it "o teto do prestador contratado não é zero: duas autorizações, uma reservada pela OCI emitida" do
    line = ceiling_line
    unit_cents = SigtapProcedure.find_by!(release_id: Terminology::Sigtap.release_for(line.competence).id, code: described_class::OCI)
                                .amount_total_cents

    aggregate_failures do
      expect(provider(:clinic).kind).to eq("contracted")
      expect(line).to have_attributes(level: "procedure", code: described_class::OCI, financing: "faec", faec_program: described_class::OCI_PROGRAM,
                                      quantity: 2)
      expect(unit_cents).to be_positive
      expect(line.amount_cents).to eq(unit_cents * described_class::CEILING_AUTHORIZATIONS)
      expect(Regulation::Reservations.balance(line)).to eq(unit_cents)
      expect(FpoReservation.live.where(fpo_line_id: line.id).pluck(:regulation_authorization_id))
        .to eq([ request_of(:oci).current_authorization.id ])
      expect(seeded[:fpo]).to include(amount_cents: line.amount_cents, balance_cents: unit_cents, per_authorization_cents: unit_cents)
    end
  end

  it "a OCI emitida (número da faixa 7) com a mamografia realizada; a AIH em revisão no prestador sem FPO" do
    oci = request_of(:oci)
    aih = request_of(:aih)

    aggregate_failures do
      expect(oci).to have_attributes(status: "authorized", authorization_kind: "oci")
      expect(oci.current_authorization).to have_attributes(stage: "issued", financing: "faec", faec_program: described_class::OCI_PROGRAM)
      expect(oci.current_authorization.number).to match(/\A\d{4}7\d{8}\z/)
      expect(oci.current_authorization.care_offer.care_provider).to eq(provider(:clinic))
      expect(oci.requested_procedures.map { |row| [ row.sigtap_code, row.performed_source ] })
        .to contain_exactly([ described_class::OCI, nil ], [ described_class::MAMMOGRAPHY, "manual" ], [ described_class::SPECIALIST_CONSULTATION, nil ])
      expect(oci.laudo).to have_attributes(cid_principal: "N63", cid_secondary: "Z803")

      expect(aih).to have_attributes(status: "authorized", authorization_kind: "aih")
      expect(aih.current_authorization).to have_attributes(stage: "awaiting_review", number: nil, fpo_line_id: nil)
      expect(aih.laudo).to have_attributes(character: "elective", clinic: "01")
      expect(Regulation::ReviewAuthorization.awaiting.pluck(:id)).to eq([ aih.current_authorization.id ])
      expect(FpoLine.where(care_provider: provider(:hospital))).to be_empty
      expect(aih.current_authorization.care_offer.care_provider).to eq(provider(:hospital))
      expect(seeded[:requests]).to contain_exactly(
        { kind: "oci", status: "authorized", stage: "issued", procedures: 3, performed: 1 },
        { kind: "aih", status: "authorized", stage: "awaiting_review", procedures: 1, performed: 0 }
      )
    end
  end

  # N11 (26c): procedimento dos grupos 03/04 agendado pede o CBO do executante; Q12/Q46: CPF e demografia completos.
  it "executantes com CBO válido e pacientes completos (CPF, CNS, nascimento, sexo, CEP e endereço)" do
    cbos = YAML.safe_load_file(Rails.root.join("config/professionals/cbo_saude.yml")).map { |row| row.fetch("code") }
    patients = [ request_of(:oci), request_of(:aih) ].map(&:patient)

    aggregate_failures do
      described_class::PROVIDERS.each_key do |key|
        expect(cbos).to include(provider(key).default_performer_cbo)
      end
      expect(CareOffer.find_by!(care_provider: provider(:hospital), target_code: described_class::CHOLECYSTECTOMY).performer_cbo).to eq("225225")
      expect(Regulation::RndsLimits::CBO_GROUPS).to include(described_class::CHOLECYSTECTOMY[0, 2])
      patients.each do |patient|
        expect(CitizenIdentity::Cpf.check_digits_ok?(patient.cpf)).to be(true)
        expect(Professionals::Cns.valid?(patient.cns)).to be(true)
        expect(patient.address_zip).to match(/\A\d{8}\z/)
        expect([ patient.full_name, patient.mother_name, patient.sex, patient.birth_date, patient.address_street, patient.race_color ]).to all(be_present)
        expect(Regulation::ApacRemittance.send(:demographics?, patient)).to be(true)
      end
    end
  end

  it "nenhum segredo nas summary_lines: faixas marcadas de dev, sem paciente, laudo, CID nem número" do
    text = described_class.summary_lines(seeded).join("\n")
    oci = request_of(:oci)
    aih = request_of(:aih)
    secrets = [ oci, aih ].flat_map do |request|
      patient = request.patient
      [ patient.full_name, patient.mother_name, patient.cpf, patient.cns, request.laudo.clinical_summary, request.justification,
        request.laudo.cid_principal ]
    end + [ oci.laudo.findings, oci.laudo.cid_secondary, oci.current_authorization.number ]

    aggregate_failures do
      expect(text).to include("FICTÍCIAS de dev", "APAC 2", "APAC 7", "AIH 5", described_class::PROVIDERS[:hospital][:name], "momento before")
      secrets.compact.each { |secret| expect(text).not_to include(secret), secret }
      expect(text).not_to match(/staging|production|produção|homolog/i)
      expect(text).not_to match(/\d{11}/)
    end
  end

  it "idempotente: semear de novo não grava nada" do
    tables = [ RegulationRequest, RegulationRequestEvent, RegulationAuthorization, RegulationLaudo, RegulationRequestedProcedure, FpoLine,
               FpoReservation, AuthorizationNumberRange, CareOffer, CareProvider, HealthUnit, Professional, ProfessionalLink, Patient, Citizen,
               CityFeature, Consultation ]
    before_counts = tables.map(&:count)
    setting = RegulationApacSetting.current
    numbers = AuthorizationNumberRange.order(:id).pluck(:id, :next_number)

    again = seed

    aggregate_failures do
      expect(tables.map(&:count)).to eq(before_counts)
      expect(RegulationApacSetting.current.attributes).to eq(setting.attributes)
      expect(AuthorizationNumberRange.order(:id).pluck(:id, :next_number)).to eq(numbers)
      expect(again).to eq(seeded)
    end
  end
end
