module Maintenance
  module Types
    class SupplyCatalogItemType < BaseObject
      description "Material do catálogo em revisão (grupo `other` ou unidade de fornecimento incerta)"

      field :catmat_code, Integer, null: false
      field :class_code, Integer, null: false
      field :pdm_name, String, null: false
      field :description, String, null: false
      field :supply_unit, String, null: false
      field :unit_review, Boolean, null: false
      field :group, String, null: false
      field :sigtap_code, String, null: true
    end
  end
end
