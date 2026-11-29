module Maintenance
  module Types
    class SupplyGroupCountType < BaseObject
      description "Quantos materiais ativos há em um grupo do catálogo"

      field :group, String, null: false
      field :count, Integer, null: false

      def group = object.fetch(:group)
      def count = object.fetch(:count)
    end
  end
end
