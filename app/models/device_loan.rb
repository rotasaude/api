# Empréstimo de aparelho ao paciente (módulo 27; contrato §5; N11): o serial é
# único entre os ativos; o fim (devolução, troca ou perda) grava `returned_at`
# e a unidade do ato (`closed_health_unit`, Q27; a de origem é `health_unit`)
# e só acontece uma vez, subindo `version` (trigger). A troca aponta o
# empréstimo novo; a perda leva o boletim de ocorrência, cifrado com a chave da
# cidade, que nunca sai em inspect, to_s, pretty_print nem as_json — só o id.
class DeviceLoan < ApplicationRecord
  STATUSES = Supplies::Catalog::LOAN_STATUSES
  ENDINGS = (STATUSES - %w[active]).freeze
  ACTIVE_SERIAL_INDEX = "idx_device_loans_active_serial".freeze

  encrypts :police_report_number

  belongs_to :device_model, inverse_of: :loans
  belongs_to :patient
  belongs_to :health_unit
  belongs_to :closed_health_unit, class_name: "HealthUnit", optional: true
  belongs_to :created_by_user, class_name: "User"
  belongs_to :replaced_by_loan, class_name: "DeviceLoan", optional: true

  scope :active, -> { where(status: "active") }

  def active? = status == "active"

  def inspect = "#<DeviceLoan id=#{id} status=#{status}>"
  def to_s = inspect
  def pretty_print(pp) = pp.text(inspect)
  def as_json(*) = { "id" => id }
end
