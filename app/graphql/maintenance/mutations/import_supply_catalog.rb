module Maintenance
  module Mutations
    # Módulo 27 (Q6, Q16): importa o CATMAT 6515/6550 (materiais) da API aberta,
    # síncrono, sem TOTP (como importMedicationCatalog). Escreve só na
    # plataforma; auditado pela base.
    class ImportSupplyCatalog < BaseMutation
      description "Importa o catálogo de materiais (CATMAT classes 6515 e 6550) e mostra a diferença."

      field :ok, Boolean, null: false
      field :errors, [ Types::UserErrorType ], null: false
      field :release_id, ID, null: true
      field :added, Integer, null: true
      field :changed, Integer, null: true
      field :removed, Integer, null: true

      def resolve
        outcome = nil
        result = audited(event: "maintenance.supply_catalog.imported", module_name: "supplies") do
          outcome = Supplies::CatalogImport.call(by: "maintenance:#{credential.maintainer.id}")
          raise Rejected.new(outcome.reason.to_s, path: "catalog") if outcome.failure?
        end
        return result.merge(release_id: nil, added: nil, changed: nil, removed: nil) unless outcome&.ok?

        result.merge(release_id: outcome.payload[:release].id, **outcome.payload.slice(:added, :changed, :removed))
      end
    end
  end
end
