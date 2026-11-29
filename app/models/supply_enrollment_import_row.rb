# Linha da planilha dos pacientes dos programas (módulo 27; D14, Q12): só a
# situação (valid | error | applied), os códigos e a inscrição que gerou;
# nada do que foi lido (o apply relê a linha do arquivo). A válida vira erro
# ou aplicada, uma vez (trigger).
class SupplyEnrollmentImportRow < ApplicationRecord
  STATUSES = %w[valid error applied].freeze

  belongs_to :supply_enrollment_import
  belongs_to :supply_enrollment, optional: true
end
