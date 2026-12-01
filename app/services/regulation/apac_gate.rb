# Interruptor da regulação por laudo (módulo 26b; molde Regulation::RndsGate).
# usable?: ligado, com o 26a utilizável e a SIGTAP de faturamento carregada
# (o `requires` do catálogo cobre os dois).
module Regulation
  module ApacGate
    KEY = "care_regulation_apac".freeze

    module_function

    def usable?(city)
      return false if city.nil? || city.id.nil?

      Platform::Features.usable?(city, KEY)
    end
  end
end
