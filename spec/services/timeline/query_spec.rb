require "rails_helper"

# ADR 0035 (spec §4; contrato §2–§3): junta os fornecedores, ordena por
# occurred_at DESC, kind, id; corta em limit; next_before é o cursor da
# última entrada quando há mais. Review Focus 1.
RSpec.describe Timeline::Query do
  include ActiveSupport::Testing::TimeHelpers
  before do
    timeline_city!(record_mode: "integrated", clinical_record: false)
    ensure_appointment_types!
  end

  let(:unit) { create_unit }
  let(:citizen) { verified_citizen!(81) }
  let(:person) { Timeline::Person.for_cpf(citizen.cpf) }
  let(:at) { Time.zone.parse("2026-09-15 08:00:00.123456") }
  # walk_in_attendance! cria também a triagem de origem (agora): o recorte de
  # kinds deixa o exemplo sobre os empates que ele monta.
  let(:kinds) { %w[attendance campaign] }

  def walk(n, at:) = Array.new(n) { walk_in_attendance!(unit, citizen: citizen, checked_in_at: at) }

  # campaign_recipients só aceita mudar a leitura e o SMS (trigger): o
  # instante vem do relógio, com microssegundos.
  def campaign_at(at)
    travel_to(at, with_usec: true) { recipient!(sent_campaign!(title: "Campanha #{SecureRandom.hex(2)}"), citizen) }
  end

  def drain(**opts)
    seen = []
    before = nil
    loop do
      page = described_class.call(person: person, before: before, limit: 2, **{ kinds: kinds }.merge(opts))
      seen.concat(page.entries.map { |e| "#{e.kind}:#{e.source_id}" })
      break unless page.next_before

      before = Timeline::Cursor.decode(page.next_before)
    end
    seen
  end

  it "percorre tudo com empates de horário entre kinds e no mesmo kind, sem repetir nem perder (Review Focus 1)" do
    walk(3, at: at)
    2.times { campaign_at(at) }
    walk(1, at: at - 1.day)
    campaign_at(at + 1.day)
    all = described_class.call(person: person, kinds: kinds, limit: 100).entries
    expect(all.size).to eq(7)
    expect(all.map(&:sort_key)).to eq(all.map(&:sort_key).sort)
    expect(drain).to eq(all.map { |e| "#{e.kind}:#{e.source_id}" })
    expect(drain(kinds: %w[attendance]).size).to eq(4)
    expect(drain(from: at.beginning_of_day, to: at.end_of_day).size).to eq(5)
  end

  it "limit corta e só a última página tem next_before nulo" do
    walk(3, at: at)
    first = described_class.call(person: person, kinds: kinds, limit: 2)
    expect(first.entries.size).to eq(2)
    expect(first.next_before).to be_present
    last = described_class.call(person: person, kinds: kinds, limit: 2, before: Timeline::Cursor.decode(first.next_before))
    expect([ last.entries.size, last.next_before ]).to eq([ 1, nil ])
  end

  it "limit: padrão 50, teto 100, lixo vira padrão" do
    expect([ nil, "", "abc", "0", "-3", 7, "7", "150" ].map { |raw| described_class.limit(raw) }).to eq([ 50, 50, 50, 50, 50, 7, 7, 100 ])
  end

  it "kinds do cidadão: declarado só triage e appointment; documentos só com o interruptor" do
    expect(described_class.citizen_kinds(verified: false, documents: true)).to eq(%w[triage appointment])
    expect(described_class.citizen_kinds(verified: true, documents: false)).not_to include("clinical_document", "controlled_notification")
    # 27a: dispensação só para o profissional (nunca na visão do cidadão).
    # 24b: a atividade coletiva também é só do profissional.
    expect(described_class.citizen_kinds(verified: true, documents: true)).to eq(Timeline::KINDS - %w[dispensation collective_activity supply_enrollment])
    expect(described_class.citizen_kinds(verified: true, documents: false)).not_to include("dispensation")
    expect(described_class::PROFESSIONAL_ONLY_KINDS).to eq(%w[dispensation collective_activity supply_enrollment])
    expect(Timeline::KINDS.last(7)).to eq(%w[dispensation vaccination transport urgency home_visit collective_activity supply_enrollment])
  end

  # Módulo 24b (contrato §12, Q1/W-1, Q22, Q23): as listas novas moram em
  # Timeline::Query. A visita entra para o cidadão validado, com recorte
  # próprio (citizen_view), e fica fora do par declarado; a atividade coletiva
  # é só do profissional.
  it "24b: home_visit e collective_activity nas listas da Query (W-1)" do
    expect(Timeline::KINDS).to include("home_visit", "collective_activity")
    expect(described_class::SOURCES).to include("home_visit" => Timeline::Sources::HomeVisitSource,
                                                "collective_activity" => Timeline::Sources::CollectiveActivitySource)
    expect(described_class::PROFESSIONAL_ONLY_KINDS).to include("collective_activity")
    expect(described_class::PROFESSIONAL_ONLY_KINDS).not_to include("home_visit")
    expect(described_class::CITIZEN_FILTERED_KINDS).to eq(%w[urgency procedure home_visit])
    expect(described_class::DECLARED_KINDS).to eq(%w[triage appointment])
    expect(described_class::PEC_FILTERED_KINDS).to eq(%w[urgency])
    expect(described_class::PROFESSIONAL_KINDS).to include("home_visit", "collective_activity")
    expect(described_class.citizen_kinds(verified: true, documents: false)).to include("home_visit")
    expect(described_class.citizen_kinds(verified: false, documents: true)).not_to include("home_visit")
    expect(Timeline::Cursor.decode(Timeline::Cursor.encode(Timeline::Entry.new(kind: "home_visit", source_id: SecureRandom.uuid,
                                                                               occurred_at: Time.current, unit: nil, professional: nil,
                                                                               title: "x", summary: nil, status: nil, detail_ref: nil,
                                                                               citizen: nil, document: nil))).kind).to eq("home_visit")
  end

  # Módulo 31 (contrato §10, P18): os kinds do CAPS ficam FORA de Timeline::KINDS
  # — o cidadão, o PEC externo e os filtros que validam contra KINDS nunca os
  # veem. O marcador entra só na lista do profissional; a fonte do CAPS, só na
  # rota da equipe lotada. O cursor aceita os dois (paginação dessas rotas).
  it "módulo 31: psychosocial e psychosocial_link fora de KINDS, do cidadão e do PEC; o marcador só na lista do profissional" do
    expect(Timeline::KINDS).not_to include("psychosocial", "psychosocial_link")
    expect(described_class::CAPS_ONLY_KINDS).to eq(%w[psychosocial])
    expect(described_class::LINK_KINDS).to eq(%w[psychosocial_link])
    expect(described_class::PROFESSIONAL_KINDS).to eq(Timeline::KINDS + %w[psychosocial_link])
    expect(described_class::PROFESSIONAL_KINDS).not_to include("psychosocial")
    [ true, false ].product([ true, false ]).each do |verified, documents|
      expect(described_class.citizen_kinds(verified: verified, documents: documents).grep(/\Apsychosocial/)).to eq([])
    end
    expect(PecTimelinesController::KINDS.grep(/\Apsychosocial/)).to eq([])
    expect(described_class::SOURCES.keys).to include("psychosocial", "psychosocial_link")
    expect(described_class::SOURCES.keys.grep(/\Apsychosocial/)).to match_array(described_class::CAPS_ONLY_KINDS + described_class::LINK_KINDS)
  end

  # Módulo 27 insumos, Task 17: o kind novo é só do profissional e o cursor o aceita.
  it "cursor aceita o kind novo; supply_enrollment é só do profissional" do
    entry = Timeline::Entry.new(kind: "supply_enrollment", source_id: SecureRandom.uuid, occurred_at: Time.zone.local(2026, 11, 25, 10), unit: nil,
                                professional: nil, title: "x", summary: nil, status: "recorded", detail_ref: nil, citizen: nil, document: nil)
    decoded = Timeline::Cursor.decode(Timeline::Cursor.encode(entry))
    expect([ decoded.kind, decoded.id ]).to eq([ "supply_enrollment", entry.source_id ])
    expect(described_class::SOURCES.fetch("supply_enrollment")).to eq(Timeline::Sources::SupplyEnrollmentSource)
    expect(described_class::PROFESSIONAL_KINDS).to include("supply_enrollment")
    [ true, false ].each { |documents| expect(described_class.citizen_kinds(verified: true, documents: documents)).not_to include("supply_enrollment") }
  end

  it "kinds: dispensation recorta só a dispensação (o filtro kinds[]=dispensation do controlador)" do
    import_test_catalog!
    admin = pharmacy_admin!
    patient = billing_patient!
    external = ExternalPrescription.create!(patient: patient, stock_location: unit_location!, prescriber_name: "Dra. Beltrana Souza", council: "CRM",
                                            council_state: "PR", council_number: "54321", issued_on: Time.zone.today, recorded_by_user: admin)
    row = ExternalPrescriptionItem.create!(external_prescription: external, position: 1, catalog_item_id: losartana.id, catmat_code: losartana.catmat_code,
                                           quantity: 30, quantity_unit: "comprimido", dosage_instructions: "1 comprimido ao dia", continuous: false)
    lot = StockLot.create!(catalog_item_id: losartana.id, catmat_code: losartana.catmat_code, lot_number: "LOTE-Q", expires_on: Time.zone.today + 90,
                           dispensing_unit: "comprimido", created_by_user: admin)
    dispensation = Dispensation.create!(stock_location: external.stock_location, patient: patient, external_prescription: external,
                                        dispensed_by_user: admin, dispensed_by_role: "pharmacist", dispensed_at: Time.current)
    DispensationItem.create!(dispensation: dispensation, external_prescription_item: row, stock_lot: lot, catalog_item_id: losartana.id, quantity: 30)
    person = Timeline::Person.for_patient(patient)
    expect(described_class.call(person: person, kinds: %w[dispensation]).entries.map { |e| [ e.kind, e.source_id ] }).to eq([ [ "dispensation", dispensation.id ] ])
    expect(described_class.call(person: person).entries.map(&:kind)).to include("dispensation")
    expect(described_class.call(person: person, kinds: %w[consultation]).entries.map(&:kind)).not_to include("dispensation")
    expect(Timeline::Cursor.decode(Timeline::Cursor.encode(described_class.call(person: person, kinds: %w[dispensation]).entries.sole)).kind).to eq("dispensation")
  end

  it "formas JSON do profissional e do cidadão" do
    walk(1, at: at)
    entry = described_class.call(person: person, kinds: %w[attendance]).entries.sole
    expect(Timeline::Json.professional(entry).keys)
      .to eq(%i[id kind occurred_at unit professional title summary status detail_ref])
    expect(Timeline::Json.professional(entry)[:id]).to eq("attendance:#{entry.source_id}")
    expect(Timeline::Json.citizen(entry).keys).to eq(%i[id kind occurred_at unit professional_name title summary status document])
    expect(Timeline::Json.citizen(entry)[:document]).to be_nil
    expect(Timeline::Json.citizen(entry)[:unit]).to eq(name: unit.name)
  end

  it "trilha só com ids, acesso da lista e person_ref" do
    Timeline::Trail.viewed!(person: person, access: "citizen")
    expect(DomainEvent.where(name: "clinical_record.viewed").order(:occurred_at, :created_at).last.payload)
      .to eq("patient_id" => nil, "user_id" => nil, "access" => "citizen", "reason_code" => nil,
             "person_ref" => "citizen:#{citizen.id}")
    expect { Timeline::Trail.viewed!(person: person, access: "outro") }.to raise_error(ArgumentError)
  end
end
