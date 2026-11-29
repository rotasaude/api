# Inscrição do paciente num programa de insumos (módulo 27; contrato §3; Q7,
# Q8): no máximo uma `active` por (paciente, programa). O CID, o perfil, o
# motivo da exceção de cota e o laudo externo são cifrados com a chave da
# cidade (perfil e laudo em JSON, D16); a cota (`quotas`) é congelada na
# abertura ou renovação, sem cifra. Todo UPDATE sobe `version` em 1, salvo o
# que só grava `last_withdrawal_at` e a re-cifra (trigger, pré-voo A16); nunca
# some; encerrada, congela. O andamento fica em supply_enrollment_events. Dado
# clínico nunca sai em inspect, to_s, pretty_print nem as_json — só o id.
class SupplyEnrollment < ApplicationRecord
  STATUSES = Supplies::Catalog::ENROLLMENT_STATUSES

  serialize :profile, coder: JSON
  serialize :external_report, coder: JSON
  encrypts :cid10, :profile, :override_reason, :external_report

  belongs_to :patient
  belongs_to :preferred_unit, class_name: "HealthUnit", optional: true
  belongs_to :opened_in_consultation, class_name: "Consultation", optional: true
  belongs_to :renewed_in_consultation, class_name: "Consultation", optional: true
  belongs_to :closed_in_consultation, class_name: "Consultation", optional: true
  belongs_to :opened_by_user, class_name: "User"
  has_many :events, -> { order(:at, :id) }, class_name: "SupplyEnrollmentEvent", inverse_of: :supply_enrollment,
                                            dependent: :restrict_with_error
  has_many :dispensations, inverse_of: :supply_enrollment, dependent: :restrict_with_error

  def active? = status == "active"

  def inspect = "#<SupplyEnrollment id=#{id} program=#{program} status=#{status}>"
  def to_s = inspect
  def pretty_print(pp) = pp.text(inspect)
  def as_json(*) = { "id" => id }
end
