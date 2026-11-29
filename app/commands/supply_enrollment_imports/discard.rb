# Descarte da importação conferida e não aplicada (módulo 27; Q12; A13):
# `discarded`, o arquivo apagado, version + 1. Q31 (I4, opção b): a aplicação
# interrompida no meio (alguma linha `applied`) também se descarta; as
# inscrições e as linhas aplicadas ficam, e as pendentes não são mais
# aplicadas (o Apply só anda na `validated`). Sem evento.
module SupplyEnrollmentImports
  module Discard
    module_function

    # -> Result.ok(import:) | fail(:expected_version_required | :supply_enrollment_import_changed)
    def call(import:, expected_version:, by:)
      return Changes.version_required unless expected_version.is_a?(Integer)

      SupplyEnrollmentImport.transaction do
        locked = SupplyEnrollmentImport.lock.find(import.id)
        next Changes.changed if locked.status != "validated" || locked.version != expected_version

        locked.update!(status: "discarded", file_data: nil, version: locked.version + 1)
        Result.ok(import: locked)
      end
    end
  end
end
