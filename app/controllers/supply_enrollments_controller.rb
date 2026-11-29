# Inscrições do paciente nos programas de insumos, no prontuário (módulo 27;
# D5; Q7): o painel da consulta lê a lista (sem CID, perfil nem laudo) e o
# detalhe (com os três), pela regra do prontuário (ClinicalRecord::Access:
# contexto ou abertura), com trilha, no molde do PatientMedicationsController#index.
# Interruptores clinical_record e supply_programs utilizáveis; papel
# health_professional.
class SupplyEnrollmentsController < ApplicationController
  include Authentication
  include AttendanceAccess
  include ClinicalRecordGate

  LIMIT = 100

  wrap_parameters false
  before_action :require_clinical_record!
  before_action :require_supply_programs!
  before_action :require_professional

  def index
    patient = uuid?(params[:id]) ? Patient.find_by(id: params[:id]) : nil
    return not_found unless patient
    return unless granted?(patient)

    enrollments = SupplyEnrollment.where(patient_id: patient.id).includes(:preferred_unit).order(created_at: :desc, id: :desc).limit(LIMIT)
    render json: { items: enrollments.map { |enrollment| SupplyPrograms::Json.summary(enrollment) }, next_before: nil }
  end

  def show
    enrollment = uuid?(params[:id]) ? SupplyEnrollment.find_by(id: params[:id]) : nil
    return not_found unless enrollment
    return unless granted?(enrollment.patient)

    render json: SupplyPrograms::Json.detail(enrollment)
  end

  private

  # Recusa (403 com o motivo) ou grava a trilha e segue.
  def granted?(patient)
    grant = ClinicalRecord::Access.call(user: Current.user, patient: patient)
    unless grant.allowed?
      forbid(grant.reason.to_s)
      return false
    end

    ClinicalRecord::Trail.viewed!(patient: patient, user: Current.user, grant: grant)
    true
  end

  def require_supply_programs!
    return if SupplyPrograms::Gate.usable?(Current.city)

    render json: { error: "feature_disabled", feature: SupplyPrograms::Gate::KEY }, status: :forbidden
  end

  def uuid?(value) = ClinicalDocuments::Uuid.valid?(value)
  def not_found = render(json: { error: "not_found" }, status: :not_found)
end
