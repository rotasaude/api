require "rails_helper"

# Módulo 27 insumos, Task 16 (D14; Q12; rulings A17): a conferência da
# planilha dos pacientes atuais, linha a linha, em dry_run. Lê o banco, nunca
# grava: o par validado sem paciente é válido e nenhum paciente nasce aqui.
# Com o CPF preenchido vale o CPF e o CNS é ignorado, salvo o CNS de OUTRO
# paciente da cidade (`identifier_conflict`); sem CPF, o CNS só acha paciente.
RSpec.describe SupplyEnrollmentImports::Validator, type: :service do
  include ActiveSupport::Testing::TimeHelpers

  def now = Time.zone.local(2026, 11, 25, 10)
  around { |example| travel_to(now) { example.run } }

  before do
    supplies_city!
    cid10_release!
  end

  let(:today) { now.to_date }
  let!(:unit) { create_unit("UBS Importação", cnes: "2384299") }
  let!(:patient) { registry_patient! }
  let(:other) { registry_patient!.tap { |found| found.update!(cns: valid_cns(902)) } }

  def row(line: 2, **over)
    { line: line, programa: "diabetes", cpf: patient.cpf, cns: nil, cid10: "E11.9", tipo_insulina: "nph", aplicacoes_dia: "2",
      medicoes_dia: "3", tipo_estoma: nil, validade: (today >> 6).iso8601, cnes_unidade: "2384299" }.merge(over)
  end

  def ostomy(**over) = row(programa: "estomia", cid10: "N185", tipo_insulina: nil, aplicacoes_dia: nil, medicoes_dia: nil, tipo_estoma: "ileostomia", **over)
  def check(*rows) = described_class.call(rows: rows, today: today)
  # Cada linha numa conferência própria (o mesmo paciente em várias linhas daria duplicate_line).
  def codes(*rows) = rows.map { |row| check(row).sole.error_codes }

  it "linha certa do paciente do CPF → válida, com o paciente, o programa, o perfil e a unidade resolvidos" do
    result = check(row).sole
    expect(result).to have_attributes(line: 2, status: "valid", error_codes: [], patient_id: patient.id, program: "diabetes", cid10: "E119",
                                      profile: { "insulin_type" => "nph", "applications_per_day" => 2, "measurements_per_day" => 3 },
                                      valid_until: today >> 6, health_unit_id: unit.id)
    expect(check(ostomy).sole).to have_attributes(status: "valid", program: "ostomy", profile: { "stoma_type" => "ileostomy" })
  end

  it "par validado sem paciente → válido e nenhum paciente criado" do
    citizen = verified_citizen!(31)
    expect { expect(check(row(cpf: citizen.cpf)).sole).to have_attributes(status: "valid", patient_id: nil, creatable: true) }
      .not_to change(Patient, :count)
    expect(citizen.reload.patient_id).to be_nil
    expect(DomainEvent.where(name: %w[patient.created patient.linked])).to be_empty
  end

  it "sem CPF, o CNS acha o paciente; o CNS nunca cria" do
    expect(check(row(cpf: nil, cns: other.cns)).sole).to have_attributes(status: "valid", patient_id: other.id)
  end

  it "invalid_program" do
    expect(codes(row(programa: "hipertensao"), row(programa: nil))).to eq([ [ "invalid_program" ], [ "invalid_program" ] ])
  end

  it "invalid_cpf (malformado, ou sem CPF nem CNS)" do
    expect(codes(row(cpf: "12345678900"), row(cpf: nil, cns: nil))).to eq([ [ "invalid_cpf" ], [ "invalid_cpf" ] ])
  end

  it "invalid_cns (sem CPF)" do
    expect(codes(row(cpf: nil, cns: "123"))).to eq([ [ "invalid_cns" ] ])
  end

  it "person_not_found (CPF ou CNS sem paciente nem par)" do
    expect(codes(row(cpf: valid_cpf(9_991)), row(cpf: nil, cns: valid_cns(9_991)))).to eq([ [ "person_not_found" ], [ "person_not_found" ] ])
  end

  it "citizen_not_verified (par só declarado)" do
    expect(codes(row(cpf: screening_citizen!(32).cpf))).to eq([ [ "citizen_not_verified" ] ])
  end

  describe "identifier_conflict (A17 do coordenador)" do
    it "CPF de A com o CNS de B → identifier_conflict; o par criável com o CNS de B também" do
      creatable = verified_citizen!(33)
      expect(codes(row(cpf: patient.cpf, cns: other.cns), row(line: 3, cpf: creatable.cpf, cns: other.cns)))
        .to eq([ [ "identifier_conflict" ], [ "identifier_conflict" ] ])
      expect(Patient.where(cpf: creatable.cpf)).to be_empty
    end

    it "CNS do mesmo paciente, CNS sem paciente e CNS malformado ao lado do CPF → vale o CPF" do
      expect(codes(row(cpf: other.cpf, cns: other.cns), row(line: 3, cns: valid_cns(9_992)), row(line: 4, cns: "123")))
        .to eq([ [], [], [] ])
    end
  end

  it "invalid_cid10 (fora da release ou malformado; vazio)" do
    expect(codes(row(cid10: "E149"), row(line: 3, cid10: "XYZ"), row(line: 4, cid10: nil)))
      .to eq([ [ "invalid_cid10" ], [ "invalid_cid10" ], [ "invalid_cid10" ] ])
  end

  it "cid_not_in_program (diabetes fora de E10–E14 e O24); a estomia aceita qualquer CID-10 válido" do
    expect(codes(row(cid10: "I10"), ostomy(line: 3, cid10: "I10"))).to eq([ [ "cid_not_in_program" ], [] ])
  end

  # Q29: os valores da planilha em português, sem acento (sem caixa), viram os enums internos.
  {
    [ :tipo_insulina, "nph" ] => { "insulin_type" => "nph" }, [ :tipo_insulina, "regular" ] => { "insulin_type" => "regular" },
    [ :tipo_insulina, "analogica" ] => { "insulin_type" => "analog" }, [ :tipo_insulina, "nenhuma" ] => { "insulin_type" => "none" },
    [ :tipo_insulina, "NPH" ] => { "insulin_type" => "nph" },
    [ :tipo_estoma, "colostomia" ] => { "stoma_type" => "colostomy" }, [ :tipo_estoma, "ileostomia" ] => { "stoma_type" => "ileostomy" },
    [ :tipo_estoma, "urostomia" ] => { "stoma_type" => "urostomy" }, [ :tipo_estoma, "outro" ] => { "stoma_type" => "other" }
  }.each do |(column, value), expected|
    it "#{column} #{value} → #{expected.values.first}" do
      line = column == :tipo_estoma ? ostomy(tipo_estoma: value) : row(tipo_insulina: value)
      result = check(line).sole
      expect(result.error_codes).to eq([])
      expect(result.profile).to include(expected)
    end
  end

  it "programa diabetes → diabetes, estomia → ostomy; o enum interno e o valor com acento na planilha → invalid_program" do
    expect([ check(row).sole.program, check(ostomy).sole.program ]).to eq(%w[diabetes ostomy])
    expect(codes(row(programa: "ostomy"), ostomy(programa: "ostomia"), row(programa: "diabétes"))).to eq([ [ "invalid_program" ] ] * 3)
  end

  it "o enum interno ou o valor com acento no perfil → invalid_profile" do
    expect(codes(row(tipo_insulina: "analog"), row(tipo_insulina: "none"), row(tipo_insulina: "analógica"),
                 ostomy(tipo_estoma: "colostomy"), ostomy(tipo_estoma: "other")))
      .to eq([ [ "invalid_profile" ] ] * 5)
  end

  it "invalid_profile (fora de 0 a 10, coluna do outro programa, coluna que falta, valor fora da lista)" do
    expect(codes(row(aplicacoes_dia: "11"), row(line: 3, tipo_estoma: "ileostomia"), row(line: 4, medicoes_dia: nil),
                 row(line: 5, tipo_insulina: "lenta"), ostomy(line: 6, tipo_estoma: nil)))
      .to eq([ [ "invalid_profile" ] ] * 5)
  end

  it "invalid_validity (hoje, depois de hoje >> 12, data inexistente); hoje >> 12 passa" do
    expect(codes(row(validade: today.iso8601), row(line: 3, validade: ((today >> 12) + 1).iso8601), row(line: 4, validade: "2027-02-30"),
                 row(line: 5, validade: "31/03/2027"), row(line: 6, validade: (today >> 12).iso8601)))
      .to eq([ [ "invalid_validity" ] ] * 4 + [ [] ])
  end

  it "unit_unknown (CNES sem unidade, ou de unidade inativa)" do
    create_unit("UBS Fechada", cnes: "7654321", active: false)
    expect(codes(row(cnes_unidade: "9999999"), row(line: 3, cnes_unidade: "7654321"), row(line: 4, cnes_unidade: nil)))
      .to eq([ [ "unit_unknown" ] ] * 3)
  end

  it "enrollment_exists (ativa do programa); a inativa e a de outro programa não contam" do
    supply_enrollment!(patient: patient, program: "diabetes", quotas: [])
    supply_enrollment!(patient: other, program: "diabetes", quotas: [], status: "inactive")
    expect(codes(row, ostomy(line: 3), row(line: 4, cpf: other.cpf))).to eq([ [ "enrollment_exists" ], [], [] ])
  end

  it "duplicate_line (o mesmo paciente e programa outra vez, pelo CPF ou pelo CNS; o mesmo par criável)" do
    citizen = verified_citizen!(34)
    expect(check(row(cpf: other.cpf), row(line: 3, cpf: nil, cns: other.cns), ostomy(line: 4, cpf: other.cpf),
                 row(line: 5, cpf: citizen.cpf), row(line: 6, cpf: citizen.cpf.sub(/\A(\d{3})(\d{3})(\d{3})/, '\1.\2.\3-'))).map(&:error_codes))
      .to eq([ [], [ "duplicate_line" ], [], [], [ "duplicate_line" ] ])
  end

  it "a linha junta os códigos na ordem das colunas" do
    expect(codes(row(programa: "x", cpf: "1", cid10: "XYZ", validade: "x", cnes_unidade: "1")))
      .to eq([ %w[invalid_program invalid_cpf invalid_cid10 invalid_validity unit_unknown] ])
  end

  # M2: Data#as_json do ActiveSupport seria o to_h (CPF, CNS, CID e perfil).
  it "o resultado da linha não mostra CPF, CNS, CID nem perfil no inspect, to_s, pretty_print, as_json nem to_json" do
    result = check(row(cns: other.cns.dup)).sole
    expect(result.cid10).to be_present
    texts = [ result.inspect, result.to_s, result.pretty_inspect, result.as_json.to_s, result.to_json ]
    texts.each { |text| expect(text).not_to include(patient.cpf, other.cns, "E119", "E11.9", "nph", "diabetes", patient.id) }
    expect(result.as_json).to eq("line" => 2, "error_codes" => result.error_codes)
  end
end
