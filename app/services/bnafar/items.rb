# O item de um lote no envio à BNAFAR (módulo 27b; Q15, Q16, Q21): a chave
# (domínio e item), o rótulo e os códigos do produto. Lê de uma vez o catálogo
# de medicamentos da plataforma dos lotes dados; vacina pelo YAML; produto
# vetorial pelo `vector_product` do lote. Sem escrita e sem pessoa.
#
# Módulo 27 insumos (Task 6): o lote `supply` é do domínio MEDICATION (vai pelo
# `bnafar_medications`), mas tem chave própria (`supply:<supply_catalog_item_id>`),
# o rótulo é a descrição do material do catálogo da plataforma, o código é o
# CATMAT do lote e não há VMP (nunca `product_without_code`, nunca AMPP).
module Bnafar
  class Items
    # Prefixo da chave do material (Pharmacy::RecordEntry::SUPPLY_KEY sem o ":").
    SUPPLY = "supply".freeze

    def initialize(lots)
      ids = lots.filter_map(&:catalog_item_id).uniq
      @catalog = ids.empty? ? {} : MedicationCatalogItem.where(id: ids).index_by(&:id)
      supply_ids = lots.filter_map(&:supply_catalog_item_id).uniq
      @supplies = supply_ids.empty? ? {} : SupplyCatalogItem.where(id: supply_ids).index_by(&:id)
    end

    # "medication:<catalog_item_id>" | "supply:<supply_catalog_item_id>" |
    # "immunobiological:<código>" | "vector_control:<vector_product_id>"
    def key(lot)
      return "#{SUPPLY}:#{lot.supply_catalog_item_id}" if lot.supply?

      case Stock::Domain.of_lot(lot)
      when Stock::Domain::IMMUNOBIOLOGICAL then "#{Stock::Domain::IMMUNOBIOLOGICAL}:#{lot.immunobiological_code}"
      when Stock::Domain::VECTOR_CONTROL then "#{Stock::Domain::VECTOR_CONTROL}:#{lot.vector_product_id}"
      else "#{Stock::Domain::MEDICATION}:#{lot.catalog_item_id}"
      end
    end

    def label(lot)
      return @supplies[lot.supply_catalog_item_id]&.description || lot.catmat_code.to_s if lot.supply?

      case Stock::Domain.of_lot(lot)
      when Stock::Domain::IMMUNOBIOLOGICAL then vaccine(lot)&.name || lot.immunobiological_code
      when Stock::Domain::VECTOR_CONTROL then lot.vector_product.name
      else @catalog[lot.catalog_item_id]&.label || lot.catmat_code.to_s
      end
    end

    # VMP do OBM: o do catálogo (medicamento), o do YAML (vacina); o vetorial e o insumo não têm.
    def vmp(lot)
      return nil if lot.supply?

      case Stock::Domain.of_lot(lot)
      when Stock::Domain::IMMUNOBIOLOGICAL then vaccine(lot)&.obm_vmp
      when Stock::Domain::VECTOR_CONTROL then nil
      else @catalog[lot.catalog_item_id]&.vmp_code
      end
    end

    # CATMAT (medicamento, insumo e vetorial) ou nil.
    def catmat(lot)
      case Stock::Domain.of_lot(lot)
      when Stock::Domain::IMMUNOBIOLOGICAL then nil
      when Stock::Domain::VECTOR_CONTROL then lot.vector_product.catmat_code
      else lot.catmat_code
      end
    end

    # O campo do código que falta ao produto (pendência `product_without_code`),
    # ou nil. O insumo sempre tem o CATMAT (CHECK do lote).
    def missing_code(lot)
      return nil if lot.supply?

      case Stock::Domain.of_lot(lot)
      when Stock::Domain::IMMUNOBIOLOGICAL then "obm_vmp" if vmp(lot).blank?
      when Stock::Domain::VECTOR_CONTROL then "catmat_code" if catmat(lot).nil?
      else "vmp_code" if vmp(lot).blank?
      end
    end

    def vaccine(lot) = Vaccination::Immunobiologicals.find(lot.immunobiological_code)
  end
end
