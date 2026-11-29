# Descarte da importação conferida e não aplicada (módulo 27; Q12; A13):
# `discarded`, o arquivo apagado, version + 1. A importação com alguma linha
# já aplicada (aplicação interrompida no meio) não se descarta.
module SupplyEnrollmentImports
  module Discard
    module_function

    # -> Result.ok(import:) | fail(:expected_version_required | :supply_enrollment_import_changed)
    def call(import:, expected_version:, by:)
      return Changes.version_required unless expected_version.is_a?(Integer)

      SupplyEnrollmentImport.transaction do
        locked = SupplyEnrollmentImport.lock.find(import.id)
        partly_applied = SupplyEnrollmentImportRow.where(supply_enrollment_import_id: locked.id, status: "applied").exists?
        next Changes.changed if locked.status != "validated" || locked.version != expected_version || partly_applied

        locked.update!(status: "discarded", file_data: nil, version: locked.version + 1)
        Result.ok(import: locked)
      end
    end
  end
end
