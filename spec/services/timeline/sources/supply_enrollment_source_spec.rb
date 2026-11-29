require "rails_helper"

# Módulo 27 insumos, Task 17 (D18): a inscrição no programa de insumos na linha
# do tempo do PROFISSIONAL. Uma entrada por andamento clínico (aberta, renovada,
# encerrada) pela `at`; a inativação automática não é ato clínico e fica fora.
# Resumo = o rótulo do programa; nunca CID nem perfil. Não lê interruptor.
RSpec.describe Timeline::Sources::SupplyEnrollmentSource, type: :model do
  include ActiveSupport::Testing::TimeHelpers

  def now = Time.zone.local(2026, 11, 25, 10)
  around { |example| travel_to(now) { example.run } }

  let!(:city) { supplies_city! }
  let(:patient) { pharmacy_consultation!.patient }
  let(:person) { Timeline::Person.for_patient(patient) }
  let(:quotas) { [ { "rule_id" => nil, "group" => "glucose_strip", "quantity" => 50, "period_days" => 30 } ] }
  let(:enrollment) { supply_enrollment!(patient: patient, program: "diabetes", quotas: quotas) }

  def entries(**opts) = described_class.entries(person: person, before: nil, limit: 10, from: nil, to: nil, **opts)

  def event!(kind, at, of: enrollment, user: pharmacy_admin!)
    SupplyEnrollmentEvent.create!(supply_enrollment: of, kind: kind, at: at, user: user)
  end

  it "abertura e renovação viram duas entradas sem CID" do
    opened = event!("opened", now - 40.days)
    renewed = event!("renewed", now - 2.days)

    rows = entries
    expect(rows.map(&:source_id)).to eq([ renewed.id, opened.id ])
    expect(rows.first).to have_attributes(kind: "supply_enrollment", occurred_at: renewed.at, title: "Renovação em programa de insumos",
                                          summary: "Diabetes", status: "recorded", detail_ref: nil, citizen: nil, document: nil, unit: nil)
    expect(rows.last).to have_attributes(title: "Inscrição em programa de insumos", summary: "Diabetes")
    shown = rows.map { |entry| Timeline::Json.professional(entry) }
    expect(shown.first).to include(id: "supply_enrollment:#{renewed.id}", kind: "supply_enrollment")
    expect(shown.to_json).not_to include("E11", "nph", "applications_per_day", "cid10", "profile")
    expect(rows.map { |entry| Timeline::Json.citizen(entry) }).to eq([ nil, nil ])
  end

  it "encerramento entra com o rótulo do programa; estomia como Estomia" do
    ostomy = supply_enrollment!(patient: patient, program: "ostomy", quotas: [])
    event!("opened", now - 10.days, of: ostomy)
    closed = event!("closed", now - 1.day, of: ostomy)

    expect(entries.first).to have_attributes(source_id: closed.id, title: "Encerramento em programa de insumos", summary: "Estomia")
  end

  # Task 17 m1: o rótulo de cada programa do catálogo (um programa novo sem
  # rótulo não derruba a linha do tempo, mas o spec cobra o rótulo).
  it "Labels::SUPPLY_PROGRAMS cobre exatamente Supplies::Catalog::PROGRAMS" do
    expect(Timeline::Sources::Labels::SUPPLY_PROGRAMS.keys).to match_array(Supplies::Catalog::PROGRAMS)
  end

  it "inativação não entra" do
    opened = event!("opened", now - 200.days)
    event!("inactivated", now - 1.day, user: nil)

    expect(entries.map(&:source_id)).to eq([ opened.id ])
  end

  it "janela e cursor pela `at`; vazia sem paciente; segue visível com o interruptor desligado" do
    old = event!("opened", now - 30.days)
    recent = event!("renewed", now - 3.days)
    expect(entries(from: now - 10.days).map(&:source_id)).to eq([ recent.id ])
    expect(described_class.entries(person: person, before: Timeline::Cursor.new(at: recent.at, kind: "supply_enrollment", id: recent.id),
                                   limit: 10, from: nil, to: nil).map(&:source_id)).to eq([ old.id ])
    Platform::Features.set!(city: city, key: Supplies::Gate::KEY, enabled: false, maintainer: ledi_maintainer!)
    CityCatalog.reset_cache!
    expect(entries.map(&:source_id)).to eq([ recent.id, old.id ])
    expect(described_class.entries(person: Timeline::Person.new(citizen_ids: [], patient_id: nil, verified: true), before: nil, limit: 10,
                                   from: nil, to: nil)).to eq([])
  end
end
