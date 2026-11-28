# Interruptor do módulo 27 (insumos na farmácia). Pré-requisito: pharmacy.
# Sem cascata: desligar não apaga inscrição nem lote.
module Supplies
  module Gate
    KEY = "pharmacy_supplies".freeze

    module_function

    def usable?(city)
      return false if city.nil? || city.id.nil?

      Platform::Features.usable?(city, KEY)
    end
  end
end
