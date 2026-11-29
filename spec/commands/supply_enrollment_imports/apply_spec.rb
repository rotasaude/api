require "rails_helper"

# Módulo 27 insumos, Task 16 (D14; Q12; rulings A17 e Apply): o envio (em
# dry_run) e a aplicação da planilha dos pacientes atuais. Por linha válida,
# numa transação cada: o paciente do par nasce só agora, a inscrição
# `origin: import` leva a cota das regras de agora e o evento `opened`. A
# linha que deixou de valer entre a conferência e a aplicação vira erro com o
# código e o resto entra. Sem desfazer (Q12).
RSpec.describe SupplyEnrollmentImports::Apply, type: :model do
  include ActiveSupport::Testing::TimeHelpers

  def now = Time.zone.local(2026, 11, 25, 10)
  around { |example| travel_to(now) { example.run } }

  before do
    supplies_city!
    cid10_release!
    quota_rules!(program: "diabetes", rules: [ { group: "glucose_strip", kind: "per_prescription", factor_field: "measurements_per_day" },
                                               { group: "lancet", kind: "fixed", quantity: 100 } ])
  end

  let(:today) { now.to_date }
  let!(:unit) { create_unit("UBS Importação", cnes: "2384299") }
  let(:admin) { pharmacy_admin! }
  let(:header_line) { SupplyEnrollmentImports::Reader::HEADER.join(";") }
  let(:rules) { SupplyQuotaRule.active.where(program: "diabetes").order(:position).to_a }
  let(:quotas) do
    [ { "rule_id" => rules.first.id, "group" => "glucose_strip", "quantity" => 90, "period_days" => 30 },
      { "rule_id" => rules.last.id, "group" => "lancet", "quantity" => 100, "period_days" => 30 } ]
  end

  def line(cpf: nil, cns: nil, program: "diabetes", cid10: "E11.9")
    [ program, cpf, cns, cid10, "nph", "2", "3", "", (today >> 6).iso8601, "2384299" ].join(";")
  end

  def upload!(lines)
    result = SupplyEnrollmentImports::Upload.call(bytes: ([ header_line ] + lines).join("\r\n") + "\r\n", by: admin, now: Time.current)
    raise "upload: #{result.reason}" if result.failure?

    result.payload.fetch(:import)
  end

  def apply!(import, version: import.version) = described_class.call(import: import, expected_version: version, by: admin, now: Time.current)
  def rows(import) = SupplyEnrollmentImportRow.where(supply_enrollment_import_id: import.id).order(:line)

  it "200 linhas → inscrições `import` com a cota das regras; os pacientes do par criados só agora" do
    existing = Array.new(100) { registry_patient! }
    pairs = Array.new(100) { |n| verified_citizen!(100 + n) }
    import = upload!(existing.map { |patient| line(cpf: patient.cpf) } + pairs.map { |citizen| line(cpf: citizen.cpf) })
    expect(import).to have_attributes(status: "validated", rows_total: 200, rows_valid: 200, version: 2)
    expect(Patient.where(cpf: pairs.map(&:cpf))).to be_empty
    expect(SupplyEnrollment.count).to eq(0)

    result = nil
    expect { result = apply!(import) }.to change(Patient, :count).by(100)

    expect(result).to be_ok
    enrollments = SupplyEnrollment.all.to_a
    expect(enrollments.size).to eq(200)
    expect(enrollments.map { |enrollment| [ enrollment.origin, enrollment.status, enrollment.program, enrollment.quotas ] }.uniq)
      .to eq([ [ "import", "active", "diabetes", quotas ] ])
    expect(enrollments.first).to have_attributes(cid10: "E119", valid_until: today >> 6, preferred_unit_id: unit.id, opened_by_user_id: admin.id,
                                                 profile: { "insulin_type" => "nph", "applications_per_day" => 2, "measurements_per_day" => 3 })
    expect(enrollments.map(&:patient_id)).to match_array(existing.map(&:id) + Patient.where(cpf: pairs.map(&:cpf)).pluck(:id))
    expect(SupplyEnrollmentEvent.where(kind: "opened", origin: "import", user_id: admin.id).count).to eq(200)
    expect(DomainEvent.where(name: "supply_enrollment.opened").count).to eq(200)
    expect(DomainEvent.where(name: "patient.created").count).to eq(100)
    expect(rows(import).pluck(:status).uniq).to eq([ "applied" ])
    expect(rows(import).pluck(:supply_enrollment_id)).to match_array(enrollments.map(&:id))
  end

  it "inscrição ativa criada entre o upload e o apply → a linha `enrollment_exists`; o resto entra" do
    taken, free = Array.new(2) { registry_patient! }
    import = upload!([ line(cpf: taken.cpf), line(cpf: free.cpf) ])
    supply_enrollment!(patient: taken, program: "diabetes", quotas: [])

    expect(apply!(import)).to be_ok

    expect(rows(import).pluck(:line, :status, :error_codes)).to eq([ [ 2, "error", [ "enrollment_exists" ] ], [ 3, "applied", [] ] ])
    expect(SupplyEnrollment.where(patient_id: taken.id).count).to eq(1)
    expect(SupplyEnrollment.where(patient_id: free.id).sole).to have_attributes(origin: "import", status: "active")
    expect(import.reload).to have_attributes(status: "applied", rows_valid: 1)
    expect(import.report).to include("rows_applied" => 1, "rows_error" => 1, "errors_by_code" => { "enrollment_exists" => 1 })
  end

  # O caminho do savepoint (rulings Apply): a ativa do mesmo paciente e
  # programa entra depois do Validator.check e da conferência sob a trava, logo
  # antes do INSERT. O índice único parcial recusa, o savepoint desfaz só a
  # inscrição e a linha vira `enrollment_exists`; as outras entram.
  it "ativa que entra entre a conferência e o INSERT → RecordNotUnique no savepoint, `enrollment_exists`; o resto entra" do
    racer, free = Array.new(2) { registry_patient! }
    import = upload!([ line(cpf: racer.cpf), line(cpf: free.cpf) ])
    raced = nil
    allow(SupplyEnrollment).to receive(:exists?).and_wrap_original do |original, *args, **kwargs|
      conditions = kwargs.presence || args.first
      if raced.nil? && conditions.is_a?(Hash) && conditions[:patient_id] == racer.id && conditions[:status] == "active"
        raced = supply_enrollment!(patient: racer, program: "diabetes", quotas: [])
        next false
      end
      original.call(*args, **kwargs)
    end

    expect(apply!(import)).to be_ok

    expect(raced).to be_present
    expect(rows(import).pluck(:line, :status, :error_codes)).to eq([ [ 2, "error", [ "enrollment_exists" ] ], [ 3, "applied", [] ] ])
    expect(SupplyEnrollment.where(patient_id: racer.id).pluck(:id)).to eq([ raced.id ])
    expect(SupplyEnrollment.where(patient_id: free.id).sole.origin).to eq("import")
    expect(SupplyEnrollmentEvent.pluck(:supply_enrollment_id)).to eq([ SupplyEnrollment.find_by!(patient_id: free.id).id ])
    expect(DomainEvent.where(name: "supply_enrollment.opened").count).to eq(1)
    expect(import.reload).to have_attributes(status: "applied", rows_valid: 1)
  end

  it "o par deixou de estar validado entre o upload e o apply → a linha `citizen_not_verified`, sem paciente; o resto entra" do
    citizen = verified_citizen!(81)
    other = registry_patient!
    import = upload!([ line(cpf: citizen.cpf), line(cpf: other.cpf) ])
    citizen.update_columns(verification_level: "declared")

    expect(apply!(import)).to be_ok

    expect(rows(import).pluck(:status, :error_codes)).to eq([ [ "error", [ "citizen_not_verified" ] ], [ "applied", [] ] ])
    expect(Patient.where(cpf: citizen.cpf)).to be_empty
    expect(SupplyEnrollment.sole.patient_id).to eq(other.id)
  end

  it "o paciente que ganhou o CNS da linha depois do upload → `identifier_conflict`, nada gravado da linha" do
    owner, other = Array.new(2) { registry_patient! }
    cns = valid_cns(951)
    import = upload!([ line(cpf: owner.cpf, cns: cns), line(cpf: other.cpf) ])
    expect(import.rows_valid).to eq(2)
    registry_patient!.update!(cns: cns)

    expect(apply!(import)).to be_ok

    expect(rows(import).pluck(:status, :error_codes)).to eq([ [ "error", [ "identifier_conflict" ] ], [ "applied", [] ] ])
    expect(SupplyEnrollment.where(patient_id: owner.id)).to be_empty
    expect(SupplyEnrollmentEvent.count).to eq(1)
  end

  it "`file_data` NULL depois, versão + 1 e o evento `supply_enrollment_import.applied` só com ids" do
    import = upload!([ line(cpf: registry_patient!.cpf) ])
    expect(import.reload.file_data).to be_present

    result = apply!(import)

    expect(result.payload[:import]).to have_attributes(status: "applied", file_data: nil, applied_by_user_id: admin.id, applied_at: now, version: 3)
    expect(import.reload.file_data).to be_nil
    expect(DomainEvent.where(name: "supply_enrollment_import.applied").sole.payload)
      .to eq("supply_enrollment_import_id" => import.id, "user_id" => admin.id)
  end

  it "versão velha ou já aplicada → supply_enrollment_import_changed; sem versão → expected_version_required; nada gravado" do
    import = upload!([ line(cpf: registry_patient!.cpf) ])
    expect(apply!(import, version: 1).reason).to eq(:supply_enrollment_import_changed)
    expect(apply!(import, version: nil).reason).to eq(:expected_version_required)
    expect(SupplyEnrollment.count).to eq(0)

    expect(apply!(import)).to be_ok
    expect(apply!(import, version: 3).reason).to eq(:supply_enrollment_import_changed)
    expect(SupplyEnrollment.count).to eq(1)
  end

  # Q31 (I4, opção b): a aplicação cortada no meio (timeout da requisição)
  # deixa a importação `validated` com linhas `applied`. O descarte é aceito, e
  # a expiração de 7 dias faz o mesmo: a importação vira `discarded` (version +
  # 1, sem o arquivo); as inscrições e as linhas aplicadas ficam; as linhas
  # pendentes não são mais aplicadas.
  describe "Q31: descarte e expiração depois da aplicação interrompida" do
    let(:first) { registry_patient! }
    let(:second) { registry_patient! }

    def interrupted!
      import = upload!([ line(cpf: first.cpf), line(cpf: second.cpf) ])
      calls = 0
      allow(described_class).to receive(:apply_line).and_wrap_original do |original, *args|
        calls += 1
        raise "requisição cortada" if calls == 2

        original.call(*args)
      end
      expect { apply!(import) }.to raise_error(RuntimeError, "requisição cortada")
      expect(import.reload).to have_attributes(status: "validated", version: 2)
      expect(rows(import).pluck(:status)).to eq(%w[applied valid])
      import
    end

    def kept!(import, enrollment)
      expect(import.reload).to have_attributes(status: "discarded", version: 3, file_data: nil)
      expect(rows(import).pluck(:line, :status, :supply_enrollment_id)).to eq([ [ 2, "applied", enrollment.id ], [ 3, "valid", nil ] ])
      expect(SupplyEnrollment.sole).to have_attributes(id: enrollment.id, patient_id: first.id, status: "active", origin: "import")
      # A pendente não entra depois.
      expect(apply!(import, version: 3).reason).to eq(:supply_enrollment_import_changed)
      expect(apply!(import, version: 2).reason).to eq(:supply_enrollment_import_changed)
      expect(SupplyEnrollment.where(patient_id: second.id)).to be_empty
      expect(rows(import).pluck(:status)).to eq(%w[applied valid])
    end

    it "o descarte é aceito: discarded sem o arquivo; a inscrição e a linha aplicadas ficam; sem evento" do
      import = interrupted!
      enrollment = SupplyEnrollment.sole
      result = nil
      expect { result = SupplyEnrollmentImports::Discard.call(import: import, expected_version: 2, by: admin) }.not_to change(DomainEvent, :count)
      expect(result).to be_ok
      expect(SupplyEnrollmentImports::Discard.call(import: import, expected_version: 2, by: admin).reason).to eq(:supply_enrollment_import_changed)
      kept!(import, enrollment)
    end

    it "a expiração de 7 dias faz o mesmo (as linhas ficam: há linha aplicada)" do
      import = interrupted!
      enrollment = SupplyEnrollment.sole
      travel_to(now + 7.days + 1.minute)
      expect { SupplyEnrollmentImports::ExpireJob.perform_now }.not_to change(DomainEvent, :count)
      kept!(import, enrollment)
    end
  end
end
