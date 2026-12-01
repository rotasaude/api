# Descarte da importação conferida e não aplicada da FPO (módulo 26b; Q10):
# `discarded` com version + 1 — o único passo validated → discarded que a
# guarda (rota_fpo_import_guard) deixa (só `status` e `version`).
module Regulation
  module DiscardFpoImport
    module_function

    # -> Result.ok(import:) | fail(:expected_version_required | :fpo_import_changed)
    def call(import:, expected_version:, by:)
      return Result.fail(:expected_version_required) unless expected_version.is_a?(Integer)

      FpoImport.transaction(requires_new: true) do
        locked = FpoImport.lock.find(import.id)
        next Result.fail(:fpo_import_changed) unless locked.status == "validated" && locked.version == expected_version

        locked.update!(status: "discarded", version: locked.version + 1)
        Result.ok(import: locked)
      end
    end
  end
end
