# Formas do comodato (módulo 27; contrato §5; plano do dashboard, tipos
# DeviceLoan, DeviceModel e EnrollmentDevice). O empréstimo traz o
# `patient_id` e o aparelho, nunca o nome do paciente nem o boletim de
# ocorrência. `catalog` é { id => SupplyCatalogItem | ... }
# (Pharmacy::Json.catalog_for, lido fora da transação da cidade); a tira
# compatível sai no <item> do insumo (Pharmacy::Json.supply_item), ou null.
module DeviceLoans
  module Json
    module_function

    PRELOAD = %i[device_model health_unit closed_health_unit].freeze

    # `health_unit`: a de origem; `closed_health_unit`: a do ato que encerrou (Q27), ou null.
    def loan(loan)
      { id: loan.id, version: loan.version, status: loan.status, model: model_ref(loan.device_model), serial_number: loan.serial_number,
        patient_id: loan.patient_id, health_unit: unit_ref(loan.health_unit),
        closed_health_unit: loan.closed_health_unit && unit_ref(loan.closed_health_unit), term_accepted_at: loan.term_accepted_at.iso8601,
        loaned_at: loan.loaned_at.iso8601, returned_at: loan.returned_at&.iso8601, replaced_by_loan_id: loan.replaced_by_loan_id }
    end

    # O aparelho ativo na lista de inscrições da farmácia (a retirada).
    def device(loan, catalog:)
      model = loan.device_model
      { loan_id: loan.id, model: model_ref(model), serial_number: loan.serial_number, compatible_item: compatible_item(model, catalog) }
    end

    def model(model, catalog:)
      { id: model.id, version: model.version, name: model.name, kind: model.kind, supplier: model.supplier,
        compatible_supply_catalog_item_id: model.compatible_supply_catalog_item_id, compatible_item: compatible_item(model, catalog),
        active: model.active }
    end

    # Os materiais das tiras compatíveis dos modelos, numa consulta à plataforma.
    def catalog_for(models) = Pharmacy::Json.catalog_for(models.map(&:compatible_supply_catalog_item_id))

    def model_ref(model) = { id: model.id, name: model.name, kind: model.kind }
    def unit_ref(unit) = { id: unit.id, name: unit.name }

    def compatible_item(model, catalog)
      item = catalog[model.compatible_supply_catalog_item_id]
      item.is_a?(SupplyCatalogItem) ? Pharmacy::Json.supply_item(item, dispensing_unit: item.supply_unit) : nil
    end

    private_class_method :model_ref, :unit_ref, :compatible_item
  end
end
