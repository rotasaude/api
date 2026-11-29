require "rails_helper"

# Módulo 27 insumos, Task 15 (pré-voo A16): inscrição ativa sem retirada nem
# (re)ativação há mais de 180 dias vira `inactive`; o corte é
# GREATEST(last_withdrawal_at, activated_at) < agora - 180 dias.
RSpec.describe SupplyPrograms::InactivateJob, type: :job do
  include ActiveSupport::Testing::TimeHelpers

  before do
    @city = supplies_city!
    Platform::Features.set!(city: @city, key: SupplyPrograms::Gate::KEY, enabled: true, maintainer: ledi_maintainer!)
    CityCatalog.reset_cache!
    travel_to(now)
  end
  after { travel_back }

  let(:now) { Time.utc(2026, 12, 10, 12, 0, 0) }
  let(:quotas) { [ { "rule_id" => nil, "group" => "glucose_strip", "quantity" => 100, "period_days" => 30 } ] }

  def enrollment!(**over)
    supply_enrollment!(patient: registry_patient!, program: "diabetes", quotas: quotas, **over)
  end

  def run! = described_class.perform_now
  def reload(enrollment) = SupplyEnrollment.find(enrollment.id)
  def trail(enrollment) = SupplyEnrollmentEvent.where(supply_enrollment_id: enrollment.id, kind: "inactivated")
  def published(enrollment) = DomainEvent.where(name: "supply_enrollment.inactivated").select { |e| e.payload["supply_enrollment_id"] == enrollment.id }

  it "sem retirada há 181 dias: vira inactive, sobe a version em 1 e grava trilha e evento só com id" do
    e = enrollment!(activated_at: 300.days.ago, last_withdrawal_at: 181.days.ago)

    run!

    fresh = reload(e)
    expect(fresh.status).to eq("inactive")
    expect(fresh.version).to eq(e.version + 1)
    row = trail(e).sole
    expect(row.origin).to be_nil
    expect(row.user_id).to be_nil
    expect(row.at).to eq(now)
    event = published(e).sole
    expect(event.payload).to eq("supply_enrollment_id" => e.id)
  end

  it "sem nenhuma retirada, aberta há 181 dias: inativa" do
    e = enrollment!(activated_at: 181.days.ago, last_withdrawal_at: nil)
    run!
    expect(reload(e).status).to eq("inactive")
  end

  it "exatamente 180 dias: fica ativa (corte estrito)" do
    e = enrollment!(activated_at: 180.days.ago, last_withdrawal_at: nil)
    run!
    expect(reload(e).status).to eq("active")
  end

  it "aberta há 200 dias com retirada há 10: fica ativa" do
    e = enrollment!(activated_at: 200.days.ago, last_withdrawal_at: 10.days.ago)
    run!
    expect(reload(e).status).to eq("active")
    expect(trail(e)).to be_empty
  end

  it "renovada há 5 dias depois de 300 sem retirada: fica ativa" do
    e = enrollment!(activated_at: 5.days.ago, last_withdrawal_at: 300.days.ago)
    run!
    expect(reload(e).status).to eq("active")
  end

  it "rodar duas vezes não duplica trilha nem evento" do
    e = enrollment!(activated_at: 300.days.ago)
    run!
    run!
    expect(reload(e).version).to eq(e.version + 1)
    expect(trail(e).count).to eq(1)
    expect(published(e).size).to eq(1)
  end

  it "inactive e closed não mudam" do
    inactive = enrollment!(activated_at: 300.days.ago, status: "inactive")
    closed = enrollment!(activated_at: 300.days.ago, status: "closed")
    run!
    expect(reload(inactive).version).to eq(inactive.version)
    expect(reload(closed).status).to eq("closed")
    expect(reload(closed).version).to eq(closed.version)
    expect(SupplyEnrollmentEvent.where(kind: "inactivated")).to be_empty
  end

  it "interruptor desligado: nada" do
    e = enrollment!(activated_at: 300.days.ago)
    Platform::Features.set!(city: @city, key: SupplyPrograms::Gate::KEY, enabled: false, maintainer: ledi_maintainer!)
    expect(SupplyEnrollment).not_to receive(:where)

    run!

    expect(reload(e).status).to eq("active")
    expect(trail(e)).to be_empty
  end

  it "mais inscrições que o lote: todas inativadas" do
    stub_const("#{described_class}::BATCH_SIZE", 2)
    list = Array.new(5) { enrollment!(activated_at: 300.days.ago) }
    run!
    expect(list.map { |e| reload(e).status }).to all(eq("inactive"))
    expect(SupplyEnrollmentEvent.where(kind: "inactivated").count).to eq(5)
  end

  # Retirada que commitou entre a leitura do lote e a trava: o corte é conferido
  # de novo sob a trava, na própria linha.
  it "retirada gravada depois da seleção do lote mantém a inscrição ativa" do
    e = enrollment!(activated_at: 300.days.ago)
    stale = SupplyEnrollment.find(e.id)
    e.update_columns(last_withdrawal_at: 1.day.ago)

    expect(described_class.new.send(:inactivate!, [ stale.id ], cutoff: Time.current - 180.days, now: Time.current)).to eq(0)
    expect(reload(e).status).to eq("active")
    expect(trail(e)).to be_empty
  end

  # A outra metade da reconferência: o estado mudou entre a leitura e a trava.
  it "inscrição encerrada depois da seleção do lote não é inativada" do
    e = enrollment!(activated_at: 300.days.ago)
    stale = SupplyEnrollment.find(e.id)
    e.update!(status: "closed", version: e.version + 1)

    expect(described_class.new.send(:inactivate!, [ stale.id ], cutoff: Time.current - 180.days, now: Time.current)).to eq(0)
    expect(reload(e)).to have_attributes(status: "closed", version: e.version)
    expect(trail(e)).to be_empty
  end
end
