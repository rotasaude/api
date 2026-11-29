require "rails_helper"
require Rails.root.join("lib/signature_crew").to_s
require Rails.root.join("lib/professional_crew").to_s
require Rails.root.join("lib/clinical_record_crew").to_s
require Rails.root.join("lib/clinical_documents_crew").to_s
require Rails.root.join("lib/pharmacy_crew").to_s
require Rails.root.join("lib/supplies_crew").to_s

# Semente de dev do módulo 27 (insumos) no banco de teste (nunca no de dev),
# com o elenco mínimo do db/seeds.rb que ela exige (as unidades e a enfermeira
# do ProfessionalCrew, a CID-10 de dev e a farmácia do PharmacyCrew). Cada
# exemplo prova o que a prova no navegador precisa achar sem preparo manual,
# inclusive um caso por motivo de recusa, rodado pelos comandos reais.
RSpec.describe SuppliesCrew, type: :model do
  include ActiveSupport::Testing::TimeHelpers

  let(:city) { City.find_by!(slug: TEST_CITY_A.slug) }
  let(:today) { Time.zone.today }
  let(:ubs_location) { StockLocation.find_by!(name: PharmacyCrew::PHARMACY) }
  let(:ostomy_location) { StockLocation.find_by!(name: described_class::OSTOMY_PHARMACY) }
  let(:pharmacist) { User.find_by!(email_address: "farmacia@curitiba.demo") }

  FROZEN_AT = Time.utc(2026, 11, 20, 15, 0, 0)

  def admin = User.find_by!(email_address: "admin@curitiba.demo")
  def seed = described_class.seed_current_city(slug: "curitiba", admin: admin)
  def item(key) = SupplyCatalogItem.find_by!(catmat_code: described_class::ITEMS.fetch(key)[:code])
  def person(key) = Patient.find_by!(cpf: described_class.send(:cpf_for, "curitiba:supplies:#{key}"))
  def enrollment(key) = SupplyEnrollment.find_by!(patient_id: person(key).id)

  seed_once do
    city = clinical_city!(record_mode: "off", enabled: false)
    staff_with("admin@curitiba.demo", "municipal_admin")
    Maintainer.create!(email_address: "dev@local", password: "s3nha-forte-1", otp_secret: ROTP::Base32.random, otp_enabled_at: Time.current)
    SignatureCrew.seed_current_city(slug: "curitiba", password: "dev-password")
    ProfessionalCrew.seed_current_city(slug: "curitiba", password: "dev-password", admin: User.find_by!(email_address: "admin@curitiba.demo"))
    ClinicalRecordCrew.seed_platform!
    ClinicalDocumentsCrew.seed_platform!
    PharmacyCrew.seed_platform!
    CityCatalog.reset_cache!
    Current.city = City.find(city.id)
    # As receitas do PharmacyCrew precisam da regulação, que este elenco não tem: ele só avisa (stderr) que pulou.
    original = $stderr
    $stderr = StringIO.new
    begin
      PharmacyCrew.seed_current_city(slug: "curitiba", ddd: "41", password: "dev-password")
    ensure
      $stderr = original
    end
    travel_to(FROZEN_AT) do
      described_class.seed_platform!
      described_class.seed_current_city(slug: "curitiba", admin: User.find_by!(email_address: "admin@curitiba.demo"))
    end
  end

  before do
    travel_to(FROZEN_AT)
    CityCatalog.reset_cache!
    Current.city = City.find(city.id)
  end

  after { travel_back }

  it "é idempotente: a segunda rodada não grava nem publica nada" do
    counts = lambda do
      [ StockEntry, StockMovement, SupplyEnrollment, SupplyEnrollmentEvent, Dispensation, DeviceModel, DeviceLoan, Patient, SupplyQuotaRule,
        HealthUnit, StockLocation, SupplyCatalogItem, SupplyCatalogRelease, TerminologyRelease ].map(&:count)
    end
    csv = File.read(described_class::CSV_PATH)
    events = DomainEvent.count
    before = counts.call
    described_class.seed_platform!
    seed
    expect(counts.call).to eq(before)
    expect(File.read(described_class::CSV_PATH)).to eq(csv)
    expect(DomainEvent.count).to eq(events)
  end

  it "liga os três interruptores" do
    expect(Supplies::Gate::KEY).to eq("pharmacy_supplies")
    described_class::FEATURES.each { |key| expect(Platform::Features.enabled?(city, key)).to be(true) }
  end

  it "há inscrição com saldo parcial e uma vencida" do
    partial = enrollment(:rosangela)
    strips = SupplyPrograms::Balance.for(partial, "glucose_strip")
    expect(partial).to have_attributes(status: "active", program: "diabetes", origin: "external_report")
    expect(strips).to have_attributes(quantity: 90, delivered: 50, available: 40)
    expect(SupplyPrograms::Balance.for(partial, "insulin_syringe")).to have_attributes(quantity: 60, delivered: 30, available: 30)

    expired = enrollment(:walter)
    expect(expired).to have_attributes(status: "active", program: "diabetes")
    expect(expired.valid_until).to be < today
    expect(enrollment(:neuza)).to have_attributes(status: "active", program: "ostomy")
    expect(SupplyEnrollment.where(program: "ostomy").count).to eq(2)
  end

  it "o ponto de estomia não é UBS e tem CNES, com a enfermeira responsável vinculada" do
    unit = HealthUnit.find_by!(name: described_class::OSTOMY_UNIT)
    expect(unit).to have_attributes(kind: "other", ostomy_service: true, active: true)
    expect(unit.cnes).to match(/\A\d{7}\z/)
    expect(unit.ostomy_responsible_professional.user.email_address).to eq("enfermeira@curitiba.demo")
    expect(Billing::Staff.linked?(unit.ostomy_responsible_professional.user, unit.id)).to be(true)
    expect(HealthUnit.find_by!(name: PharmacyCrew::UNIT).ostomy_service).to be(false)
  end

  it "o catálogo é fictício (CATMAT 99xxxxx marcado) e a bolsa tem o sigtap_code pelo SigtapMap real" do
    items = described_class::ITEMS.keys.map { |key| item(key) }
    expect(items.map(&:catmat_code)).to all(be_between(9_900_000, 9_999_999))
    expect(items.map { |i| "#{i.pdm_name} #{i.description}" }).to all(include("FICTICIO"))
    expect(items.map(&:group)).to match_array(%w[glucose_strip lancet insulin_syringe pen_needle ostomy_bag other])
    expect(item(:bag).sigtap_code).to eq("0701050012")
    expect(items.reject { |i| i.group == "ostomy_bag" }.map(&:sigtap_code)).to all(be_nil)
  end

  it "a release SIGTAP de dev tem os quatro códigos de estomia como BPA-I com teto, marcados como fictícios" do
    cache = Billing::SigtapCache.new
    release = cache.release(today.strftime("%Y%m"))
    SigtapSample::OSTOMY_CODES.each do |code|
      expect(Billing::FromSupply.bpa_i_code?(cache, release, code)).to be(true)
      expect(cache.max_quantity(release, code)).to eq(30)
      expect(SigtapProcedure.find_by!(release_id: release.id, code: code).name).to include("FICTICIOS")
    end
  end

  it "o CSV de importação existe, tem o cabeçalho exato e uma linha para cada código de erro" do
    lines = File.read(described_class::CSV_PATH).lines(chomp: true)
    expect(lines.first).to eq("programa;cpf;cns;cid10;tipo_insulina;aplicacoes_dia;medicoes_dia;tipo_estoma;validade;cnes_unidade")
    read = SupplyEnrollmentImports::Reader.call(File.binread(described_class::CSV_PATH))
    expect(read).to be_ok
    checked = SupplyEnrollmentImports::Validator.call(rows: read.payload.fetch(:rows), today: today)
    expect(checked.size).to eq(described_class::CSV_ROWS.size)
    checked.zip(described_class::CSV_ROWS).each do |line, row|
      if row[:code] == "valid" then expect(line.error_codes).to be_empty
      else expect(line.error_codes).to include(row[:code])
      end
    end
    expect(checked.flat_map(&:error_codes).uniq).to include("identifier_conflict", "invalid_cpf", "invalid_cns", "person_not_found")
  end

  describe "um caso por motivo de recusa" do
    def lot(key, prefix) = StockLot.find_by!(supply_catalog_item_id: item(key).id, lot_number: "#{prefix}-#{described_class::ITEMS.fetch(key)[:code]}")

    def dispense(person, location, key, prefix, quantity, role: "pharmacist", billing: true)
      lines = [ { "supply_catalog_item_id" => item(key).id, "lot_id" => lot(key, prefix).id, "quantity" => quantity.to_s } ]
      Pharmacy::DispenseSupplies.call(location: location, enrollment: enrollment(person), items: lines, by: pharmacist, role: role, billing: billing,
                                      collector: { "name" => "Fulano de Tal", "document" => "MG-1234567" }, override: nil,
                                      catalog: { item(key).id => item(key) })
    end

    it "quota_exceeded: a Rosângela pede mais tiras que o saldo" do
      expect(dispense(:rosangela, ubs_location, :strip, "UBS", 60)).to be_failure.and have_attributes(reason: :quota_exceeded)
    end

    it "enrollment_expired: a inscrição do Walter venceu" do
      expect(dispense(:walter, ubs_location, :strip, "UBS", 10)).to have_attributes(reason: :enrollment_expired)
    end

    it "item_not_in_program: a gaze não é de programa nenhum" do
      expect(dispense(:rosangela, ubs_location, :gauze, "UBS", 5)).to have_attributes(reason: :item_not_in_program)
    end

    it "not_ostomy_service: a bolsa na farmácia da UBS" do
      expect(dispense(:neuza, ubs_location, :bag, "UBS", 5)).to have_attributes(reason: :not_ostomy_service)
    end

    it "patient_without_cns: a bolsa do Osvaldo no ambulatório" do
      expect(dispense(:osvaldo, ostomy_location, :bag, "AMB", 5)).to have_attributes(reason: :patient_without_cns)
    end

    it "sigtap_max_quantity: 31 bolsas cabem na cota de 60, mas passam do teto de 30 da SIGTAP" do
      expect(enrollment(:neuza).quotas.find { |quota| quota["group"] == "ostomy_bag" }).to include("quantity" => 60)
      expect(dispense(:neuza, ostomy_location, :bag, "AMB", 31)).to have_attributes(reason: :sigtap_max_quantity)
    end

    it "sigtap_max_quantity não recusa 30: a entrega do ponto passa" do
      expect(dispense(:neuza, ostomy_location, :bag, "AMB", 30, billing: true)).to be_ok
    end

    it "serial_in_use: o serial do empréstimo ativo da Rosângela" do
      model = DeviceModel.find_by!(name: described_class::DEVICE[:name])
      expect(model.compatible_supply_catalog_item_id).to eq(item(:strip).id)
      expect(DeviceLoan.where(serial_number: described_class::DEVICE[:serial], status: "active").count).to eq(1)
      result = DeviceLoans::Lend.call(location: ubs_location, patient: person(:walter), by: pharmacist, now: Time.current,
                                      attrs: { "device_model_id" => model.id, "serial_number" => described_class::DEVICE[:serial], "term_accepted" => true })
      expect(result).to have_attributes(reason: :serial_in_use)
    end
  end
end
