# Módulo 26b (Valor 2; contrato §2): a SIGTAP da competência tem os dados de
# faturamento (financiamento, SH/SP, compatibilidades, habilitações)? Lê a
# release de Terminology::Sigtap.release_for — a ativa da competência ou a
# última anterior (A6). Release importada antes do 26b não tem financiamento:
# o interruptor care_regulation_apac fica com sigtap_billing_data_missing.
module Terminology
  module SigtapBilling
    module_function

    def loaded?(today: Time.zone.today)
      release = Sigtap.release_for(today.strftime("%Y%m"))
      release.present? && SigtapFinancing.exists?(release_id: release.id)
    end
  end
end
