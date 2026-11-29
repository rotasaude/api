require "rails_helper"

# Busca de pessoa pelo CPF OU pelo CNS (27a §13 H2; 29 §15 V3), com o
# `dry_run:` da importação dos pacientes atuais (módulo 27 insumos, Task 16;
# Q12; rulings A17). Sem `dry_run`, o contrato dos sete chamadores fica como
# está: o par validado sem paciente vira paciente, os dois juntos recusam.
RSpec.describe Patients::LookupByIdentifier, type: :model do
  before { pharmacy_city! }

  it "regressão: o par validado vira paciente; os dois juntos e nenhum → invalid_request com o path" do
    citizen = verified_citizen!(41)
    result = nil
    expect { result = described_class.call(cpf: citizen.cpf, cns: nil) }.to change(Patient, :count).by(1)
    expect(result.payload).to eq(patient: Patient.find_by!(cpf: citizen.cpf))
    expect(citizen.reload.patient_id).to eq(result.payload[:patient].id)

    both = described_class.call(cpf: citizen.cpf, cns: valid_cns(41))
    none = described_class.call(cpf: nil, cns: nil)
    expect([ [ both.reason, both.details ], [ none.reason, none.details ] ])
      .to eq([ [ :invalid_request, { path: "cns" } ], [ :invalid_request, { path: "cpf" } ] ])
    expect(described_class.call(cpf: screening_citizen!(42).cpf, cns: nil).reason).to eq(:citizen_not_verified)
  end

  it "dry_run não cria: o par validado → ok(patient: nil, creatable: true), sem paciente nem evento" do
    citizen = verified_citizen!(43)
    result = nil
    expect { result = described_class.call(cpf: citizen.cpf, cns: nil, dry_run: true) }.not_to change(Patient, :count)
    expect(result).to be_ok
    expect(result.payload).to eq(patient: nil, creatable: true)
    expect(citizen.reload.patient_id).to be_nil
    expect(DomainEvent.where(name: %w[patient.created patient.linked])).to be_empty
  end

  it "dry_run: o paciente que existe vem igual; o par só declarado e o CPF sem ninguém recusam como hoje" do
    patient = registry_patient!
    expect(described_class.call(cpf: patient.cpf, cns: nil, dry_run: true).payload).to eq(patient: patient)
    expect(described_class.call(cpf: screening_citizen!(44).cpf, cns: nil, dry_run: true).reason).to eq(:citizen_not_verified)
    expect(described_class.call(cpf: valid_cpf(9_993), cns: nil, dry_run: true).reason).to eq(:person_not_found)
  end
end
