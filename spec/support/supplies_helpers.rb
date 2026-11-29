# Módulo 27 (insumos na farmácia): cidade com a farmácia e o interruptor
# `pharmacy_supplies` ligados, material do catálogo da plataforma
# (SupplyCatalogItem) e lote de insumo com saldo. Os helpers das tasks
# seguintes entram neste arquivo.
module SuppliesHelpers
  SUPPLY_DESCRIPTIONS = {
    "glucose_strip" => [ "TIRA REAGENTE", "TIRA REAGENTE, TIPO GLICEMIA CAPILAR" ],
    "lancet" => [ "LANCETA", "LANCETA, USO PARA PUNÇÃO DIGITAL, DESCARTÁVEL" ],
    "insulin_syringe" => [ "SERINGA", "SERINGA, 1 ML, AGULHA ACOPLADA, PARA INSULINA" ],
    "pen_needle" => [ "AGULHA", "AGULHA, PARA CANETA APLICADORA DE INSULINA, 4 MM" ],
    "ostomy_bag" => [ "BOLSA", "BOLSA DE COLOSTOMIA, DRENÁVEL, RECORTÁVEL" ],
    "ostomy_accessory" => [ "PROTETOR CUTÂNEO", "PROTETOR CUTÂNEO, PASTA, PARA ESTOMIA" ],
    "other" => [ "GAZE", "GAZE, TIPO HIDRÓFILA, 7,5 X 7,5 CM" ]
  }.freeze

  def supplies_city!
    city = pharmacy_city!
    Platform::Features.set!(city: city, key: Supplies::Gate::KEY, enabled: true, maintainer: ledi_maintainer!)
    CityCatalog.reset_cache!
    city
  end

  # Material ativo do catálogo da plataforma, direto na linha (sem a
  # importação do CATMAT). Sem `catmat_code`, o próximo livre a partir de 470001.
  def supply_item!(group:, catmat_code: nil, sigtap_code: nil, supply_unit: "unidade")
    release = SupplyCatalogRelease.find_by(status: "active") ||
              SupplyCatalogRelease.create!(imported_by: "rspec", imported_at: Time.current, status: "active", activated_at: Time.current)
    catmat_code ||= [ SupplyCatalogItem.maximum(:catmat_code).to_i, 470_000 ].max + 1
    pdm_name, description = SUPPLY_DESCRIPTIONS.fetch(group)
    SupplyCatalogItem.create!(catmat_code: catmat_code, class_code: 6515, pdm_name: pdm_name, description: description,
                              search_text: I18n.transliterate("#{pdm_name} #{description}").upcase.squish, group: group,
                              sigtap_code: sigtap_code, supply_unit: supply_unit, first_release: release, last_release: release)
  end

  # Lote de insumo com saldo no local: o lote `supply` (CATMAT e a unidade de
  # fornecimento do material) e uma nota com o recebimento pelo razão
  # (Pharmacy::Ledger, lote travado). A entrada pelo comando chega na Task 4.
  def supply_lot!(location, item:, quantity: "100")
    by = pharmacy_admin!
    ApplicationRecord.transaction(requires_new: true) do
      lot = StockLot.create!(item_kind: "supply", supply_catalog_item_id: item.id, catmat_code: item.catmat_code,
                             lot_number: "S#{SecureRandom.hex(3).upcase}", expires_on: Time.zone.today + 180,
                             dispensing_unit: item.supply_unit, created_by_user: by)
      entry = StockEntry.create!(stock_location: location, kind: "invoice", document_number: "NF-#{SecureRandom.hex(3)}",
                                 supplier: "Distribuidora de Teste", recorded_by_user: by)
      Pharmacy::Ledger.lock_lots!([ lot.id ])
      Pharmacy::Ledger.record!(location: location, lot: lot, kind: "receipt", quantity: BigDecimal(quantity.to_s), by: by, document: entry)
      lot
    end
  end
end

RSpec.configure { |c| c.include SuppliesHelpers }
