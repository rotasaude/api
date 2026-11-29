module Maintenance
  module Types
    class SupplyCatalogReleaseType < BaseObject
      description "Release ativa do catálogo de materiais (CATMAT 6515 e 6550; módulo 27)"

      field :id, ID, null: false
      field :imported_at, GraphQL::Types::ISO8601DateTime, null: false
      field :items_count, Integer, null: false
      field :hidden_count, Integer, null: false
    end
  end
end
