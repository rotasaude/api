require "rails_helper"
require Rails.root.join("db/city_migrate/20261127900001_add_supply_stock_key.rb").to_s

# Módulo 27 insumos (plano, Task 3; pré-voo B1, A4, A5): o material do
# catálogo da plataforma é a quarta chave de item do estoque. O lote `supply`
# tem o material e o CATMAT (sem catálogo de medicamento, imunobiológico nem
# produto vetorial e sem AMPP); mínimo, abertura, movimento e a linha da
# planilha do saldo inicial têm no máximo uma chave; o movimento copia a chave
# do lote (trigger).
RSpec.describe "Esquema da chave de insumo do estoque (módulo 27)", type: :model do
  before { supplies_city! }
  let(:keeper) { pharmacy_admin! }
  let(:lancet) { supply_item!(group: "lancet") }
  let(:central) { central_location! }

  def lot!(**over)
    StockLot.create!({ item_kind: "supply", supply_catalog_item_id: lancet.id, catmat_code: lancet.catmat_code,
                       lot_number: "S#{SecureRandom.hex(3).upcase}", expires_on: Date.current + 200, dispensing_unit: "unidade",
                       created_by_user: keeper }.merge(over))
  end

  def entry!(kind: "opening")
    StockEntry.create!(stock_location: central, kind: kind, recorded_by_user: keeper,
                       **(kind == "opening" ? {} : { document_number: "NF-1", supplier: "Distribuidora" }))
  end

  def opening!(**keys) = StockOpening.create!(stock_location: central, stock_entry: entry!, **keys)

  # Escrita que o banco recusa, sem abortar a transação do exemplo.
  def refused(error = ActiveRecord::StatementInvalid, pattern = nil, &block)
    expect { ApplicationRecord.transaction(requires_new: true, &block) }.to raise_error(error, pattern)
  end

  it "a migração é irreversível e espelha a lista de tipos de item com o insumo" do
    expect(AddSupplyStockKey::ITEM_KINDS).to eq(%w[medication immunobiological vector_control supply])
    expect { AddSupplyStockKey.new.down }.to raise_error(ActiveRecord::IrreversibleMigration)
  end

  describe "stock_lots" do
    it "lote `supply` com material e CATMAT passa" do
      lot = lot!
      expect(lot.reload).to have_attributes(item_kind: "supply", supply_catalog_item_id: lancet.id, catmat_code: lancet.catmat_code)
      expect([ lot.supply?, lot.item_id ]).to eq([ true, lancet.id ])
    end

    it "lote `supply` com `catalog_item_id` → CHECK" do
      refused(ActiveRecord::StatementInvalid, /ck_stock_lots_item/) { lot!(catalog_item_id: losartana.id) }
    end

    it "lote `supply` sem material → CHECK" do
      refused(ActiveRecord::StatementInvalid, /ck_stock_lots_item/) { lot!(supply_catalog_item_id: nil) }
    end

    it "lote `supply` sem CATMAT → CHECK" do
      refused(ActiveRecord::StatementInvalid, /ck_stock_lots_item/) { lot!(catmat_code: nil) }
    end

    it "lote `medication` sem CATMAT → CHECK (como antes); com material → CHECK" do
      medication = { item_kind: "medication", catalog_item_id: losartana.id, supply_catalog_item_id: nil, dispensing_unit: "comprimido" }
      expect(lot!(**medication, catmat_code: 268_856).item_id).to eq(losartana.id)
      refused(ActiveRecord::StatementInvalid, /ck_stock_lots_item/) { lot!(**medication, catmat_code: nil) }
      refused(ActiveRecord::StatementInvalid, /ck_stock_lots_item/) { lot!(**medication, catmat_code: 268_856, supply_catalog_item_id: lancet.id) }
    end

    it "dois lotes do mesmo material com o mesmo número → único" do
      lot!(lot_number: "S-1")
      refused(ActiveRecord::RecordNotUnique, /idx_stock_lots_supply_number/) { lot!(lot_number: "S-1") }
      expect(lot!(lot_number: "S-1", supply_catalog_item_id: supply_item!(group: "glucose_strip").id).lot_number).to eq("S-1")
    end

    it "AMPP em lote de insumo → CHECK" do
      refused(ActiveRecord::StatementInvalid, /ck_stock_lots_ampp_vector/) { lot!(ampp_code: "AMPP-1") }
    end
  end

  describe "stock_minimums e stock_openings" do
    it "mínimo e abertura do material passam; com duas chaves → CHECK" do
      minimum = StockMinimum.create!(stock_location: central, supply_catalog_item_id: lancet.id, minimum: 10, updated_by_user: keeper)
      expect(minimum.reload.supply_catalog_item_id).to eq(lancet.id)
      expect(opening!(supply_catalog_item_id: lancet.id).reload.supply_catalog_item_id).to eq(lancet.id)

      refused(ActiveRecord::StatementInvalid, /ck_stock_minimums_item/) do
        StockMinimum.create!(stock_location: central, supply_catalog_item_id: lancet.id, catalog_item_id: losartana.id, minimum: 1,
                             updated_by_user: keeper)
      end
      refused(ActiveRecord::StatementInvalid, /ck_stock_openings_item/) { opening!(supply_catalog_item_id: lancet.id, catalog_item_id: losartana.id) }
    end

    it "mínimo do mesmo material duas vezes no local → único" do
      StockMinimum.create!(stock_location: central, supply_catalog_item_id: lancet.id, minimum: 10, updated_by_user: keeper)
      refused(ActiveRecord::RecordNotUnique, /idx_stock_minimums_supply/) do
        StockMinimum.create!(stock_location: central, supply_catalog_item_id: lancet.id, minimum: 5, updated_by_user: keeper)
      end
    end

    it "abertura do mesmo material duas vezes no local → único" do
      opening!(supply_catalog_item_id: lancet.id)
      refused(ActiveRecord::RecordNotUnique, /idx_stock_openings_supply_once/) { opening!(supply_catalog_item_id: lancet.id) }
    end

    it "abertura desfeita permite nova abertura do mesmo material" do
      opening!(supply_catalog_item_id: lancet.id).update_columns(reverted_at: Time.current)
      expect(opening!(supply_catalog_item_id: lancet.id)).to be_persisted
      expect(StockOpening.active.where(supply_catalog_item_id: lancet.id).count).to eq(1)
    end
  end

  describe "stock_movements" do
    it "movimento de lote `supply` grava a chave" do
      lot = supply_lot!(central, item: lancet, quantity: "50")
      movement = StockMovement.find_by!(stock_lot_id: lot.id)
      expect(movement).to have_attributes(supply_catalog_item_id: lancet.id, catalog_item_id: nil, kind: "receipt", quantity: 50)
      expect(movement.item_id).to eq(lancet.id)
      expect(balance_of(central, lot)).to eq(50)
    end

    it "movimento com `supply_catalog_item_id` divergente do lote → recusado" do
      lot = lot!
      other = supply_item!(group: "glucose_strip")
      refused(ActiveRecord::StatementInvalid, /supply_catalog_item_id differs from the lot/) do
        StockMovement.create!(stock_location: central, stock_lot: lot, supply_catalog_item_id: other.id, kind: "receipt", quantity: 1,
                              stock_entry: entry!(kind: "invoice"), recorded_by_user: keeper, recorded_at: Time.current)
      end
    end

    it "movimento com duas chaves → CHECK" do
      lot = lot!
      refused(ActiveRecord::StatementInvalid, /ck_stock_movements_item/) do
        StockMovement.create!(stock_location: central, stock_lot: lot, supply_catalog_item_id: lancet.id, catalog_item_id: losartana.id,
                              kind: "receipt", quantity: 1, stock_entry: entry!(kind: "invoice"), recorded_by_user: keeper,
                              recorded_at: Time.current)
      end
    end
  end

  # B1: a linha da planilha do saldo inicial já aceita o insumo (o
  # comportamento da conferência e do apply é da Task 6).
  describe "opening_import_rows" do
    let(:import) { OpeningImport.create!(file_sha256: "a" * 64, file_data: "cnes;tipo_produto\n", uploaded_by_user: keeper) }

    def row!(**over)
      OpeningImportRow.create!({ opening_import: import, line: 2 + OpeningImportRow.count, cnes: "2384299", lote: "L-1", status: "valid",
                                 error_codes: [], stock_location_id: central.id, item_kind: "supply",
                                 supply_catalog_item_id: lancet.id }.merge(over))
    end

    it "linha válida de insumo passa; sem o material, com outra chave ou o material noutro tipo → CHECK" do
      expect(row!.reload).to have_attributes(item_kind: "supply", supply_catalog_item_id: lancet.id)
      refused(ActiveRecord::StatementInvalid, /ck_opening_import_rows_item/) { row!(supply_catalog_item_id: nil) }
      refused(ActiveRecord::StatementInvalid, /ck_opening_import_rows_item/) { row!(catalog_item_id: losartana.id) }
      refused(ActiveRecord::StatementInvalid, /ck_opening_import_rows_item/) { row!(item_kind: "medication") }
    end

    it "linha com erro aceita o material resolvido, mas nunca duas chaves" do
      expect(row!(status: "error", error_codes: [ "invalid_item" ], item_kind: nil, stock_location_id: nil)).to be_persisted
      refused(ActiveRecord::StatementInvalid, /ck_opening_import_rows_item/) do
        row!(status: "error", error_codes: [ "invalid_item" ], catalog_item_id: losartana.id)
      end
    end
  end
end
