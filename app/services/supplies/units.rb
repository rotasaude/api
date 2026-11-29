# Unidade de fornecimento do material, pelo PDM (D2): a UNIDADE ativa vence;
# senão a de menor sequência (e mais de uma unidade pede revisão); sem
# nenhuma, "unidade" com revisão.
module Supplies
  module Units
    module_function

    # units: [Medications::Catmat::UnitRow] -> [nome em minúsculas, unit_review]
    def pick(units)
      units = Array(units)
      return [ "unidade", true ] if units.empty?

      unit = units.find { |u| unit?(u) }
      return [ "unidade", false ] if unit

      first = units.min_by(&:sequencia)
      [ first.nome.to_s.strip.downcase, units.size > 1 ]
    end

    def unit?(row) = row.nome.to_s.strip.casecmp?("UNIDADE")
    private_class_method :unit?
  end
end
