# Dispensação de medicamentos (ADR 0045; contrato H7): uma entrada por
# dispensação (dispensations.dispensed_at), SÓ para o profissional (o cidadão
# nunca a vê: Query::PROFESSIONAL_ONLY_KINDS). Mostra data, unidade e os
# medicamentos pelo rótulo do catálogo; nunca lote nem quantidade. Sem detalhe
# (`detail_ref: null`): a tela de retiradas é da farmácia, com as regras dela.
#
# NÃO consulta o interruptor `pharmacy` (Desvio 14): a dispensação é registro
# clínico retido e continua na linha do tempo com a farmácia desligada. Vazia
# sem paciente. Devolução não apaga a entrada: a retirada aconteceu. A trilha
# é do controlador (uma por leitura); nada daqui vai a log nem a evento.
# Módulo 31 (ruling da dispensação): a dispensação da receita do CAPS
# (`clinical_documents.psychosocial_action_id`) nunca entra — o psicotrópico
# do CAPS não aparece na linha do tempo geral (a farmácia segue vendo a receita).
# Módulo 27 insumos (D18): a retirada pela inscrição (`supply_enrollment_id`)
# entra com o título "Retirada de insumos" e os materiais pelo rótulo do
# catálogo da plataforma (`SupplyCatalogItem#description`), também só do
# profissional; o `outside_caps` segue só de medicamento e não é tocado.
module Timeline
  module Sources
    module DispensationSource
      KIND = "dispensation".freeze
      STATUS = "dispensed".freeze

      module_function

      def entries(person:, before:, limit:, from:, to:)
        return [] unless person.patient_id

        scope = ::Dispensation.where(patient_id: person.patient_id)
                              .merge(::Pharmacy::Dispensed.outside_caps.or(::Dispensation.where.not(supply_enrollment_id: nil)))
                              .includes(:items, stock_location: :health_unit, dispensed_by_user: :professional)
        rows = Window.apply(scope, kind: KIND, column: "dispensations.dispensed_at", id_column: "dispensations.id",
                                   before: before, from: from, to: to).limit(limit).to_a
        # O catálogo da plataforma, de uma vez para a página.
        items = rows.flat_map(&:items)
        catalog = ::MedicationCatalogItem.where(id: items.filter_map(&:catalog_item_id).uniq).index_by(&:id)
        supplies = supply_catalog(items)
        rows.map { |dispensation| entry(dispensation, catalog, supplies) }
      end

      # Os materiais (plataforma) de uma vez; vazio sem linha de insumo.
      def supply_catalog(items)
        ids = items.filter_map(&:supply_catalog_item_id).uniq
        ids.empty? ? {} : ::SupplyCatalogItem.where(id: ids).index_by(&:id)
      end
      private_class_method :supply_catalog

      def entry(dispensation, catalog, supplies)
        supply = dispensation.supply_enrollment_id.present?
        Entry.new(kind: KIND, source_id: dispensation.id, occurred_at: dispensation.dispensed_at, unit: unit(dispensation.stock_location),
                  professional: { name: Labels.professional_name(dispensation.dispensed_by_user), cbo_code: nil },
                  title: supply ? Labels::SUPPLY_DISPENSATION_TITLE : Labels::DISPENSATION_TITLE,
                  summary: summary(dispensation, catalog, supplies), status: STATUS, detail_ref: nil, citizen: nil, document: nil)
      end
      private_class_method :entry

      # Rótulos distintos na ordem em que os itens foram gravados.
      def summary(dispensation, catalog, supplies)
        dispensation.items.sort_by { |row| [ row.created_at, row.id ] }
                    .filter_map { |row| row.catalog_item_id ? catalog[row.catalog_item_id]&.label : supplies[row.supply_catalog_item_id]&.description }
                    .uniq.join("; ")
      end
      private_class_method :summary

      def unit(location)
        place = location.health_unit
        place ? Labels.unit(place) : { id: location.id, name: location.name }
      end
      private_class_method :unit
    end
  end
end
