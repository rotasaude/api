require "rails_helper"

# Módulo 27 (contrato §3; Valor 5, D4; Q7; pré-voo A14–A16): na finalização da
# consulta `general`, o SupplyPrograms::Materialize abre, renova ou encerra a
# inscrição, depois do dental e antes do finalized, na mesma transação. A
# cota é recalculada pelas regras de agora e congelada. Review Focus 4: a
# farmácia abre a mesma inscrição entre o rascunho e a finalização → só uma
# ativa; a consulta volta a rascunho, nada gravado.
RSpec.describe Consultations::Finalize, type: :model do
  include ActiveSupport::Testing::TimeHelpers

  before do
    city = supplies_city!
    Platform::Features.set!(city: city, key: SupplyPrograms::Gate::KEY, enabled: true, maintainer: ledi_maintainer!)
    CityCatalog.reset_cache!
    ciap2_release!; cid10_release!; sigtap_release!
    quota_rules!(program: "diabetes", rules: [
                   { group: "glucose_strip", kind: "per_prescription", factor_field: "measurements_per_day" },
                   { group: "lancet", kind: "fixed", quantity: 100 }
                 ])
  end
  after { Current.reset }

  let(:unit) { create_unit }
  let(:doctor) { doctor!(unit) }
  let(:consultation) { started_consultation!(unit: unit, doctor: doctor, citizen: verified_citizen!(1)) }
  let(:patient) { consultation.patient }
  let(:today) { Time.zone.today }
  let(:profile) { { "insulin_type" => "nph", "applications_per_day" => 2, "measurements_per_day" => 4 } }

  def open_line(**over)
    { "action" => "open", "program" => "diabetes", "cid10" => "E119", "profile" => profile,
      "valid_until" => (today >> 6).iso8601, "preferred_unit_id" => unit.id }.merge(over.transform_keys(&:to_s))
  end

  def draft!(lines)
    saved = Consultations::SaveDraft.call(consultation: consultation, params: draft_body(supply_programs: lines), by: doctor)
    raise "rascunho recusado: #{saved.reason} #{saved.details}" if saved.failure?
  end

  def finalize(outcome = { "outcome" => "discharged" })
    described_class.call(consultation: consultation.reload, outcome_params: outcome, by: doctor)
  end

  def supply_events = DomainEvent.where("name LIKE 'supply_enrollment.%'")

  def nothing_saved!(result, reason, path)
    expect([ result.reason, result.details ]).to eq([ reason, { path: path } ])
    expect(consultation.reload).to have_attributes(status: "draft")
    expect(consultation.draft_items["supply_programs"]).to be_present
    expect([ SupplyEnrollmentEvent.count, supply_events.count, DomainEvent.where(name: "consultation.finalized").count ]).to eq([ 0, 0, 0 ])
    expect(consultation.attendance.reload.status).to eq("in_care")
  end

  it "abrir cria `active` com a cota congelada, evento `opened` e `activated_at`" do
    draft!([ open_line ])
    freeze_time do
      expect(finalize).to be_ok
      enrollment = SupplyEnrollment.sole
      rules = SupplyQuotaRule.active.index_by(&:group)
      expect(enrollment).to have_attributes(patient_id: patient.id, program: "diabetes", status: "active", origin: "consultation",
                                            cid10: "E119", profile: profile, valid_until: today >> 6, preferred_unit_id: unit.id,
                                            opened_in_consultation_id: consultation.id, opened_by_user_id: doctor.id,
                                            activated_at: Time.current, version: 1, override_reason: nil)
      expect(enrollment.quotas).to eq([ { "rule_id" => rules["glucose_strip"].id, "group" => "glucose_strip", "quantity" => 120, "period_days" => 30 },
                                        { "rule_id" => rules["lancet"].id, "group" => "lancet", "quantity" => 100, "period_days" => 30 } ])
      expect(enrollment.events.sole).to have_attributes(kind: "opened", origin: "consultation", consultation_id: consultation.id,
                                                        user_id: doctor.id, at: Time.current)
      expect(supply_events.sole).to have_attributes(name: "supply_enrollment.opened")
      expect(supply_events.sole.payload)
        .to eq("supply_enrollment_id" => enrollment.id, "consultation_id" => consultation.id, "user_id" => doctor.id)
      expect(consultation.reload).to have_attributes(status: "finalized", draft_items: {})
    end
  end

  it "renovar recalcula a cota pelas regras de agora e grava `renewed_in_consultation_id`" do
    current = supply_enrollment!(patient: patient, program: "diabetes", status: "inactive", activated_at: 200.days.ago,
                                 quotas: [ { "rule_id" => nil, "group" => "lancet", "quantity" => 10, "period_days" => 30 } ])
    draft!([ open_line(action: "renew", enrollment_id: current.id, cid10: "E119", valid_until: (today >> 12).iso8601) ])
    # As regras mudam entre o rascunho e a finalização: vale a de agora.
    quota_rules!(program: "diabetes", rules: [ { group: "lancet", kind: "fixed", quantity: 150 } ])
    freeze_time do
      expect(finalize).to be_ok
      current.reload
      expect(current).to have_attributes(status: "active", cid10: "E119", profile: profile, valid_until: today >> 12, version: 2,
                                         renewed_in_consultation_id: consultation.id, activated_at: Time.current, origin: "import")
      expect(current.quotas).to eq([ { "rule_id" => SupplyQuotaRule.active.sole.id, "group" => "lancet", "quantity" => 150, "period_days" => 30 } ])
      expect(current.events.sole).to have_attributes(kind: "renewed", consultation_id: consultation.id)
      expect(supply_events.sole).to have_attributes(name: "supply_enrollment.renewed")
    end
  end

  it "encerrar → `closed` com `closed_in_consultation_id`" do
    current = supply_enrollment!(patient: patient, program: "diabetes", quotas: [])
    draft!([ { "action" => "close", "program" => "diabetes", "enrollment_id" => current.id } ])
    expect(finalize).to be_ok
    expect(current.reload).to have_attributes(status: "closed", closed_in_consultation_id: consultation.id, version: 2, cid10: "E11")
    expect(current.events.sole).to have_attributes(kind: "closed", consultation_id: consultation.id)
    expect(supply_events.sole).to have_attributes(name: "supply_enrollment.closed")
  end

  it "inscrição ativa criada pela farmácia entre o rascunho e a finalização → `enrollment_exists`, a consulta segue `draft` e nada gravado (Review Focus 4)" do
    draft!([ open_line ])
    pharmacy = supply_enrollment!(patient: patient, program: "diabetes", origin: "import", quotas: [])
    nothing_saved!(finalize, :enrollment_exists, "supply_programs[0].program")
    expect(SupplyEnrollment.sole).to have_attributes(id: pharmacy.id, version: 1)
  end

  # A15: a outra abertura entra depois da revalidação (sob a trava do
  # paciente), e o índice único parcial recusa no savepoint: a transação da
  # finalização não aborta, e a falha volta com o rollback.
  it "corrida no índice único (A15) → `enrollment_exists` pelo savepoint; nada gravado" do
    draft!([ open_line ])
    allow(SupplyPrograms::DraftInput).to receive(:call).and_wrap_original do |original, *args, **kwargs|
      original.call(*args, **kwargs).tap { supply_enrollment!(patient: patient, program: "diabetes", quotas: []) }
    end
    nothing_saved!(finalize, :enrollment_exists, "supply_programs[0].program")
    expect(SupplyEnrollment.count).to eq(0)
  end

  # A15 (revisão, m1): sem o savepoint, a colisão abortaria a transação de
  # quem chama, e a consulta seguinte levantaria PG::InFailedSqlTransaction.
  it "colisão no índice único dentro da transação de quem chama: a consulta seguinte ainda roda (A15)" do
    draft!([ open_line ])
    allow(SupplyPrograms::DraftInput).to receive(:call).and_wrap_original do |original, *args, **kwargs|
      original.call(*args, **kwargs).tap { supply_enrollment!(patient: patient, program: "diabetes", quotas: []) }
    end
    result = nil
    count = nil
    ApplicationRecord.transaction(requires_new: true) do
      result = SupplyPrograms::Materialize.call(consultation: consultation.reload, patient: patient, by: doctor,
                                                rules: SupplyPrograms::DraftInput.active_rules)
      count = Consultation.count
      raise ActiveRecord::Rollback
    end
    expect([ result.reason, result.details ]).to eq([ :enrollment_exists, { path: "supply_programs[0].program" } ])
    expect(count).to eq(1)
    expect(SupplyEnrollment.count).to eq(0)
  end

  it "falha no `Attendances::Close` desfaz a inscrição" do
    draft!([ open_line ])
    inactive = create_unit("UPA Norte", kind: "upa", active: false)
    result = finalize({ "outcome" => "referred", "referral_unit_id" => inactive.id })
    expect(result.reason).to eq(:invalid_unit)
    expect(consultation.reload.status).to eq("draft")
    expect([ SupplyEnrollment.count, SupplyEnrollmentEvent.count, supply_events.count ]).to eq([ 0, 0, 0 ])
  end

  it "interruptor desligado entre o rascunho e a finalização → 403 `feature_disabled` antes da transação (A14)" do
    draft!([ open_line ])
    Platform::Features.set!(city: Current.city, key: SupplyPrograms::Gate::KEY, enabled: false, maintainer: ledi_maintainer!)
    CityCatalog.reset_cache!
    expect(ApplicationRecord).not_to receive(:transaction)
    result = finalize
    expect([ result.reason, result.details ]).to eq([ :feature_disabled, { feature: "supply_programs" } ])
    expect(consultation.reload.status).to eq("draft")
  end

  it "renovar ou encerrar inscrição encerrada entre o rascunho e a finalização → `enrollment_not_active` (A14), não o trigger" do
    current = supply_enrollment!(patient: patient, program: "diabetes", quotas: [])
    draft!([ { "action" => "close", "program" => "diabetes", "enrollment_id" => current.id } ])
    current.update!(status: "closed", version: 2)
    nothing_saved!(finalize, :enrollment_not_active, "supply_programs[0].enrollment_id")
  end

  it "validade revalidada na finalização: a de 3 meses no limite vencido → `invalid_validity`" do
    draft!([ open_line(valid_until: (today >> 3).iso8601) ])
    travel_to(Time.current + 5.days) do
      nothing_saved!(finalize, :invalid_validity, "supply_programs[0].valid_until")
    end
  end
end

# A consulta odontológica não passa pelo bloco (nem com linhas plantadas no rascunho).
RSpec.describe Consultations::Finalize, type: :model do
  before do
    city = dental_city!
    supplies_city!
    Platform::Features.set!(city: city, key: SupplyPrograms::Gate::KEY, enabled: true, maintainer: ledi_maintainer!)
    CityCatalog.reset_cache!
  end
  after { Current.reset }

  it "consulta odontológica não passa pelo bloco" do
    unit = create_unit
    dentist = dentist!(unit)
    consultation = dental_consultation!(unit: unit, by: dentist, citizen: verified_citizen!(1))
    saved = Consultations::SaveDraft.call(consultation: consultation, params: dental_body, by: dentist)
    raise "rascunho recusado: #{saved.reason} #{saved.details}" if saved.failure?

    line = { "action" => "open", "program" => "diabetes", "cid10" => "E119", "valid_until" => (Time.zone.today >> 6).iso8601,
             "profile" => { "insulin_type" => "none", "applications_per_day" => 0, "measurements_per_day" => 2 }, "preferred_unit_id" => unit.id }
    refused = Consultations::SaveDraft.call(consultation: consultation, params: { "supply_programs" => [ line ] }, by: dentist)
    expect([ refused.reason, refused.details ]).to eq([ :invalid_request, { path: "supply_programs" } ])
    consultation.update_columns(draft_items: consultation.reload.draft_items.merge("supply_programs" => [ line ]))
    expect(SupplyPrograms::Materialize).not_to receive(:call)
    expect(described_class.call(consultation: consultation.reload, outcome_params: { "outcome" => "discharged" }, by: dentist)).to be_ok
    expect(SupplyEnrollment.count).to eq(0)
  end
end
