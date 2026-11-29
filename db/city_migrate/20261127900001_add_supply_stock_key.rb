# Módulo 27 insumos (plano, Task 3; pré-voo B1, A4, A5): o material do
# catálogo da plataforma (SupplyCatalogItem) é a quarta chave de item do
# estoque, depois do medicamento (27a), do imunobiológico (29) e do produto da
# vigilância ambiental (35a).
#   - stock_lots: `supply_catalog_item_id` (sem FK: é da plataforma, como
#     `catalog_item_id`); o lote `supply` tem o material e o CATMAT, sem
#     catálogo de medicamento, imunobiológico, produto nem fabricante; número
#     único por material; o AMPP do 27b nunca em insumo;
#   - stock_minimums, stock_openings, stock_movements: a quarta chave (uma só
#     por linha); mínimo e abertura ativa únicos por (local, material);
#   - opening_import_rows (B1): a linha da planilha do saldo inicial já aceita
#     o insumo (o comportamento é da Task 6).
# O movimento copia a chave do lote (rota_stock_balance_guard, A5). Irreversível.
class AddSupplyStockKey < ActiveRecord::Migration[8.1]
  # Espelho dos tipos de item do estoque no dia desta migração (a migração não
  # lê código da aplicação: a lista do banco fica fixa no que foi migrado).
  ITEM_KINDS = %w[medication immunobiological vector_control supply].freeze
  MEDICATION_ITEM_KINDS = %w[medication supply].freeze
  NO_AMPP_ITEM_KINDS = %w[vector_control supply].freeze
  ITEM_KEYS = "catalog_item_id, immunobiological_code, vector_product_id, supply_catalog_item_id".freeze

  def up
    change_lots
    change_minimums_and_openings
    change_movements
    change_opening_import_rows

    execute File.read(Rails.root.join("db/city_triggers.sql"))
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end

  private

  def change_lots
    add_column :stock_lots, :supply_catalog_item_id, :uuid
    replace_check :stock_lots, "ck_stock_lots_item",
                  "item_kind::text = ANY (ARRAY[#{quoted(ITEM_KINDS)}]) AND " \
                  "(item_kind::text = 'immunobiological'::text) = (immunobiological_code IS NOT NULL) AND " \
                  "(item_kind::text = 'vector_control'::text) = (vector_product_id IS NOT NULL) AND " \
                  "(item_kind::text = 'medication'::text) = (catalog_item_id IS NOT NULL) AND " \
                  "(item_kind::text = 'supply'::text) = (supply_catalog_item_id IS NOT NULL) AND " \
                  "(item_kind::text = ANY (ARRAY[#{quoted(MEDICATION_ITEM_KINDS)}])) = (catmat_code IS NOT NULL) AND " \
                  "(item_kind::text = 'immunobiological'::text OR manufacturer_key IS NULL) AND " \
                  "(item_kind::text <> 'immunobiological'::text OR dispensing_unit::text = 'dose'::text)"
    replace_check :stock_lots, "ck_stock_lots_ampp_vector",
                  "ampp_code IS NULL OR item_kind::text <> ALL (ARRAY[#{quoted(NO_AMPP_ITEM_KINDS)}])"
    add_index :stock_lots, %i[supply_catalog_item_id lot_number], unique: true, where: "supply_catalog_item_id IS NOT NULL",
                                                                  name: "idx_stock_lots_supply_number"
  end

  # A4: a abertura desfeita (27b, `reverted_at`) libera o (local, material),
  # como os outros idx_stock_openings_*_once.
  def change_minimums_and_openings
    %i[stock_minimums stock_openings].each do |table|
      add_column table, :supply_catalog_item_id, :uuid
      replace_check table, "ck_#{table}_item", "num_nonnulls(#{ITEM_KEYS}) = 1"
    end
    add_index :stock_minimums, %i[stock_location_id supply_catalog_item_id], unique: true, where: "supply_catalog_item_id IS NOT NULL",
                                                                             name: "idx_stock_minimums_supply"
    add_index :stock_openings, %i[stock_location_id supply_catalog_item_id], unique: true,
                                                                             where: "reverted_at IS NULL AND supply_catalog_item_id IS NOT NULL",
                                                                             name: "idx_stock_openings_supply_once"
  end

  def change_movements
    add_column :stock_movements, :supply_catalog_item_id, :uuid
    replace_check :stock_movements, "ck_stock_movements_item", "num_nonnulls(#{ITEM_KEYS}) = 1"
  end

  # B1: o resto do CHECK atual (20261125900004) fica como está.
  def change_opening_import_rows
    add_column :opening_import_rows, :supply_catalog_item_id, :uuid
    replace_check :opening_import_rows, "ck_opening_import_rows_item",
                  "(item_kind IS NULL OR item_kind::text = ANY (ARRAY[#{quoted(ITEM_KINDS)}])) AND " \
                  "num_nonnulls(#{ITEM_KEYS}) <= 1 AND " \
                  "(status::text = 'error'::text OR (stock_location_id IS NOT NULL AND item_kind IS NOT NULL AND " \
                  "(catalog_item_id IS NOT NULL) = (item_kind::text = 'medication'::text) AND " \
                  "(immunobiological_code IS NOT NULL) = (item_kind::text = 'immunobiological'::text) AND " \
                  "(vector_product_id IS NOT NULL) = (item_kind::text = 'vector_control'::text) AND " \
                  "(supply_catalog_item_id IS NOT NULL) = (item_kind::text = 'supply'::text) AND " \
                  "(manufacturer_key IS NOT NULL) = (item_kind::text = 'immunobiological'::text)))"
  end

  def quoted(list) = list.map { |value| "'#{value}'::text" }.join(", ")

  def replace_check(table, name, expression)
    remove_check_constraint table, name: name
    add_check_constraint table, expression, name: name
  end
end
