# Recusas comuns aos atos sobre a importação dos pacientes dos programas
# (módulo 27; Q12; A13): sem versão → 422; versão ou situação diferente → 409.
module SupplyEnrollmentImports
  module Changes
    module_function

    def version_required = Result.fail(:expected_version_required, details: { path: "expected_version" })
    def changed = Result.fail(:supply_enrollment_import_changed)
  end
end
