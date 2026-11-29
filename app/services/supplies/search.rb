# Busca no catálogo de materiais (módulo 27): ativos e não escondidos, todos
# os termos (sem acento, maiúsculos) no texto de busca; os grupos de programa
# antes de `other`.
module Supplies
  module Search
    LIMIT = 20

    module_function

    def call(q:)
      tokens = Medications::Substances.key(q).split.first(6)
      return [] if tokens.join.size < Medications::Search::MIN_QUERY

      scope = tokens.reduce(SupplyCatalogItem.searchable) do |relation, token|
        relation.where("search_text LIKE ?", "%#{SupplyCatalogItem.sanitize_sql_like(token)}%")
      end
      scope.order(Arel.sql("CASE WHEN \"group\" = 'other' THEN 1 ELSE 0 END"), :description, :catmat_code).limit(LIMIT).to_a
    end
  end
end
