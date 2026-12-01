require "rails_helper"

# Contrato §5 com B6: pendências recalculadas na hora (sem gravar), só de
# procedimento BPA não faturável; correção pelo primeiro motivo corrigível;
# o item traz o que a tela mostra.
RSpec.describe Billing::Pending do
  before { billing_city! }

  let(:unit) { upa! }
  let(:doctor) { doctor!(unit) }
  let(:patient) { billing_patient! }

  it "lista o corrigível, com a forma de B6; ignora o faturável e o que não é BPA" do
    recorded_procedure!(unit: unit, professional: doctor, patient: patient)
    apac = recorded_procedure!(unit: unit, professional: doctor, patient: patient, sigtap_code: "0604320124", cid10: nil)
    cid = recorded_procedure!(unit: unit, professional: doctor, patient: patient, cid10: nil)
    items = described_class.call(cid.billing_period)
    expect(items).to eq([ { procedure_id: cid.id, reasons: %w[cid_required], fix: "procedure", late: false, performed_on: cid.performed_on.iso8601,
                            sigtap_code: "0301060029", label: "ATENDIMENTO DE URGENCIA C/ OBSERVACAO ATE 24 HORAS EM ATENCAO ESPECIALIZADA",
                            patient: { id: patient.id, display_name: "Maria Aparecida da Silva", has_cpf: true, cns_masked: nil,
                                       address_from_household: false },
                            professional: { user_id: doctor.id, name: doctor.professional.professional_name } } ])
    expect(items.map { |i| i[:procedure_id] }).not_to include(apac.id)
    expect(described_class::FIX).to include("missing_professional_cns" => "professional", "missing_required_patient_field" => "patient",
                                            "missing_establishment_cnes" => "establishment")
  end

  it "mostra late: true para o procedimento de competência tardia" do
    today = Time.zone.today
    BillingPeriod.create!(health_unit: unit, competence: (today << 1).strftime("%Y%m"), status: "closed", version: 1, closed_at: Time.current, closed_by_user: doctor)
    procedure = recorded_procedure!(unit: unit, professional: doctor, patient: patient, cid10: nil, performed_on: today << 1)
    expect(procedure.late).to be(true)
    expect(described_class.call(procedure.billing_period).sole).to include(late: true)
  end

  it "recalcula sem gravar: o cadastro corrigido some da lista antes do fechamento" do
    unit.update!(cnes: nil)
    procedure = recorded_procedure!(unit: unit, professional: doctor, patient: patient)
    expect(described_class.call(procedure.billing_period).sole).to include(fix: "establishment", reasons: %w[missing_establishment_cnes])
    unit.update!(cnes: billing_cnes)
    expect(described_class.call(procedure.billing_period)).to eq([])
    expect(procedure.reload.blocking_reasons).to eq(%w[missing_establishment_cnes])
  end

  # Módulo 26b, onda final (item 4): o bloqueio do secundário de OCI
  # (Regulation::OciBlock) é conferido em lote — uma consulta pelos pacientes
  # da competência; sem OCI (ou com o interruptor desligado), nenhuma por
  # procedimento. O 22 não regride.
  it "sem OCI: uma consulta à regulação por laudo, qualquer que seja o número de procedimentos (Pending e Close)" do
    billing_settings!
    counted = lambda do |&block|
      sql = []
      callback = ->(*, payload) { sql << payload[:sql] unless payload[:name] == "SCHEMA" }
      ActiveSupport::Notifications.subscribed(callback, "sql.active_record", &block)
      sql.grep(/regulation_requested_procedures|regulation_requests/).size
    end
    first = recorded_procedure!(unit: unit, professional: doctor, cid10: nil)
    period = first.billing_period
    one = counted.call { described_class.call(period) }
    3.times { recorded_procedure!(unit: unit, professional: doctor, cid10: nil) }
    four = counted.call { described_class.call(period) }
    expect([ one, four ]).to eq([ 1, 1 ])
    expect(described_class.call(period).size).to eq(4)
    recorded_procedure!(unit: unit, professional: doctor)
    expect(counted.call { Billing::Close.call(period: period.reload, by: billing_clerk!) }).to eq(1)
    expect(period.reload.status).to eq("closed")
  end
end
