# Importação dos pacientes atuais dos programas de insumos pela planilha
# conferida (módulo 27; contrato §3; D14, Q12). Nunca some; a situação anda
# uploaded → validated → applied | discarded, sempre com version + 1
# (trigger), sem desfazer. O arquivo é cifrado (CityEncryption), apagado ao
# aplicar ou descartar, e não sai em inspect, to_s, pretty_print nem as_json.
# O relatório (`report`) leva só códigos e contagens.
class SupplyEnrollmentImport < ApplicationRecord
  STATUSES = %w[uploaded validated applied discarded].freeze

  encrypts :file_data

  belongs_to :uploaded_by_user, class_name: "User"
  belongs_to :applied_by_user, class_name: "User", optional: true
  has_many :rows, class_name: "SupplyEnrollmentImportRow", inverse_of: :supply_enrollment_import

  # O relatório lido das linhas gravadas: só contagens e códigos.
  def report_snapshot
    counts = SupplyEnrollmentImportRow.where(supply_enrollment_import_id: id).group(:status).count
    codes = SupplyEnrollmentImportRow.where(supply_enrollment_import_id: id, status: "error").pluck(:error_codes).flatten
    { "rows_valid" => counts.fetch("valid", 0), "rows_applied" => counts.fetch("applied", 0), "rows_error" => counts.fetch("error", 0),
      "errors_by_code" => codes.tally.sort.to_h }
  end

  def inspect = "#<SupplyEnrollmentImport id=#{id} status=#{status} version=#{version}>"
  def to_s = inspect
  def pretty_print(pp) = pp.text(inspect)
  def as_json(*) = { "id" => id }
end
