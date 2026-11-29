# Catálogo de materiais da plataforma (módulo 27; Q16): sem cidade, sem dado de pessoa.
module Maintenance
  module Types
    class SupplyCatalogType < BaseObject
      description "Catálogo de materiais da plataforma (CATMAT 6515 e 6550)"

      field :current_release, SupplyCatalogReleaseType, null: true
      field :group_counts, [ SupplyGroupCountType ], null: false
      field :review_items, [ SupplyCatalogItemType ], null: false do
        argument :first, Integer, required: true
      end

      def current_release = SupplyCatalogRelease.current

      # Q33: todo grupo conhecido (Supplies::Catalog::GROUPS, na ordem dela: os
      # do groups.yml e o `other`), também o vazio — a regra do YAML que não
      # casou nada aparece com 0 em vez de sumir. Um GROUP BY só.
      def group_counts
        counts = SupplyCatalogItem.where(status: "active").group(:group).count
        Supplies::Catalog::GROUPS.map { |group| { group: group, count: counts.fetch(group, 0) } }
      end

      def review_items(first:)
        SupplyCatalogItem.where(status: "active").where("\"group\" = 'other' OR unit_review").order(:catmat_code).limit(first.clamp(1, 200))
      end
    end
  end
end
