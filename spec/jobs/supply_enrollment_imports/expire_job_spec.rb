require "rails_helper"

# Módulo 27 insumos, Task 16 (Q30): a importação dos pacientes dos programas
# não aplicada nem descartada em 7 dias vira `discarded`, sem o arquivo e sem
# as linhas (salvo as da aplicação interrompida, que ficam com as inscrições:
# Q31); a aplicada nunca é tocada. Com o `supply_programs` ligado ou não
# (a retenção da §9 não depende do interruptor).
RSpec.describe SupplyEnrollmentImports::ExpireJob, type: :job do
  include ActiveSupport::Testing::TimeHelpers

  def now = Time.zone.local(2026, 11, 25, 10)
  around { |example| travel_to(now) { example.run } }

  before do
    @city = supplies_city!
    Platform::Features.set!(city: @city, key: SupplyPrograms::Gate::KEY, enabled: true, maintainer: ledi_maintainer!)
    CityCatalog.reset_cache!
    cid10_release!
    create_unit("UBS Importação", cnes: "2384299")
  end

  let(:admin) { pharmacy_admin! }
  let(:header_line) { SupplyEnrollmentImports::Reader::HEADER.join(";") }

  def upload!(at:)
    line = [ "diabetes", registry_patient!.cpf, "", "E11.9", "nph", "2", "3", "", (at.to_date >> 6).iso8601, "2384299" ].join(";")
    # O Upload grava `created_at` no `now` dado.
    SupplyEnrollmentImports::Upload.call(bytes: "#{header_line}\r\n#{line}\r\n", by: admin, now: at).payload.fetch(:import)
  end

  def rows(import) = SupplyEnrollmentImportRow.where(supply_enrollment_import_id: import.id)
  def run! = described_class.perform_now

  it "conferida há mais de 7 dias → discarded com version + 1, sem o arquivo e sem as linhas; sem evento" do
    import = upload!(at: now - 7.days - 1.minute)
    expect(import.reload.file_data).to start_with(header_line)
    expect(rows(import).count).to eq(1)

    expect { run! }.not_to change(DomainEvent, :count)

    expect(import.reload).to have_attributes(status: "discarded", version: 3, file_data: nil)
    expect(rows(import)).to be_empty
  end

  it "conferida há 6 dias fica intacta" do
    import = upload!(at: now - 6.days)
    run!
    expect(import.reload).to have_attributes(status: "validated", version: 2)
    expect(import.file_data).to be_present
    expect(rows(import).count).to eq(1)
  end

  # Q31 (I4, opção b): a aplicação interrompida expira como a não aplicada,
  # mas as linhas ficam (o trigger só deixa apagar as da importação sem linha
  # aplicada) e a inscrição aberta também.
  it "a aplicada nunca é tocada; a aplicação interrompida (linha aplicada) expira sem o arquivo, com as linhas e a inscrição" do
    applied = upload!(at: now - 10.days)
    expect(SupplyEnrollmentImports::Apply.call(import: applied, expected_version: 2, by: admin, now: Time.current)).to be_ok
    partial = upload!(at: now - 10.days)
    enrollment = supply_enrollment!(patient: registry_patient!, program: "ostomy", quotas: [])
    rows(partial).update_all(status: "applied", supply_enrollment_id: enrollment.id)

    run!

    expect(applied.reload).to have_attributes(status: "applied", version: 3)
    expect(rows(applied).pluck(:status)).to eq([ "applied" ])
    expect(partial.reload).to have_attributes(status: "discarded", version: 3, file_data: nil)
    expect(rows(partial).pluck(:status, :supply_enrollment_id)).to eq([ [ "applied", enrollment.id ] ])
    expect(enrollment.reload).to have_attributes(status: "active")
  end

  # §9: a retenção do CSV não depende do interruptor; desligar não guarda dado por mais tempo.
  it "supply_programs desligado → expira do mesmo jeito (a de 8 dias sai; a de 6 fica)" do
    old = upload!(at: now - 8.days)
    recent = upload!(at: now - 6.days)
    Platform::Features.set!(city: @city, key: SupplyPrograms::Gate::KEY, enabled: false, maintainer: ledi_maintainer!)
    CityCatalog.reset_cache!
    expect(SupplyPrograms::Gate.usable?(@city)).to be(false)
    run!
    expect(old.reload).to have_attributes(status: "discarded", version: 3, file_data: nil)
    expect(rows(old)).to be_empty
    expect(recent.reload).to have_attributes(status: "validated", version: 2)
    expect(rows(recent).count).to eq(1)
  end
end
