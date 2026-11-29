# Unidade de fornecimento do material, pelo PDM (D2): a UNIDADE ativa vence;
# senão a de menor sequência (e mais de uma unidade pede revisão); sem
# nenhuma, ou com o nome acima de MAX_LENGTH (o limite de
# supply_catalog_items.supply_unit e de stock_lots.dispensing_unit), "unidade"
# com revisão: um nome longo não derruba a carga inteira.
module Supplies
  module Units
    MAX_LENGTH = 20

    module_function

    # units: [Medications::Catmat::UnitRow] -> [nome em minúsculas, unit_review]
    def pick(units)
      units = Array(units)
      return [ "unidade", true ] if units.empty?

      unit = units.find { |u| unit?(u) }
      return [ "unidade", false ] if unit

      name = units.min_by(&:sequencia).nome.to_s.strip.downcase
      return [ "unidade", true ] if name.length > MAX_LENGTH

      [ name, units.size > 1 ]
    end

    def unit?(row) = row.nome.to_s.strip.casecmp?("UNIDADE")
    private_class_method :unit?
  end
end
