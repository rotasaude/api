# Interruptor do módulo 27 (programas de insumos: diabetes e estomia).
# Pré-requisitos: pharmacy_supplies e clinical_record (Q13). Sem cascata:
# desligar não apaga inscrição nem lote.
module SupplyPrograms
  module Gate
    KEY = "supply_programs".freeze

    module_function

    def usable?(city)
      return false if city.nil? || city.id.nil?

      Platform::Features.usable?(city, KEY)
    end
  end
end
