require "rails_helper"

# Módulo 27 insumos, Task 4 (contrato Q9; plano D9; pré-voo A6, A7, N10): o
# material do catálogo da plataforma passa pelas rotas de estoque do 27a. A
# busca com `item_kind: "supply"` (interruptor `pharmacy_supplies`), a nota e a
# abertura com `supply_catalog_item_id`, transferência, ajuste, extrato e saída
# externa do lote de insumo respondem o <lot> com o <item> do insumo; a
# resposta de medicamento não muda.
RSpec.describe "Farmácia — insumos no estoque", type: :request do
  let!(:city) { supplies_city! }
  let!(:central) { central_location! }
  let(:keeper) { pharmacy_staff!(central, "stock_keeper") }
  let(:strip) { supply_item!(group: "glucose_strip") }
  let(:lancet) { supply_item!(group: "lancet") }
  let(:today) { Time.use_zone(city.time_zone) { Time.zone.today } }
  let(:document) { { kind: "invoice", number: "NF-1234", supplier: "Distribuidora Sul" } }

  let(:medication_item_keys) { %w[catalog_item_id catmat_code name unit dispensing_unit controlled controlled_list vmp_code] }
  let(:lot_keys) { %w[id item lot_number expires_on manufacturer] }

  def supply_item_json(item, dispensing_unit: item.supply_unit)
    { "catalog_item_id" => nil, "catmat_code" => item.catmat_code, "supply_catalog_item_id" => item.id, "item_kind" => "supply",
      "name" => item.description, "unit" => item.supply_unit, "dispensing_unit" => dispensing_unit, "group" => item.group,
      "controlled" => false, "controlled_list" => nil, "vmp_code" => nil }
  end

  def supply_line(item = lancet, **over)
    { supply_catalog_item_id: item.id, lot_number: "LAN-1", expires_on: (today + 300).iso8601, quantity: "200" }.merge(over)
  end

  def receipt(items = [ supply_line ], location: central)
    json_post "/pharmacy/receipts", location_id: location.id, document: document, items: items
  end

  def disable_supplies!
    Platform::Features.set!(city: city, key: Supplies::Gate::KEY, enabled: false, maintainer: ledi_maintainer!)
    CityCatalog.reset_cache!
  end

  describe "POST /pharmacy/items/search com item_kind: supply (D9)" do
    before { sign_in_as(keeper) }

    it "busca `item_kind: supply` acha a tira; sem `pharmacy_supplies` → 403 com a chave" do
      strip
      lancet
      json_post "/pharmacy/items/search", q: "tira reagente", item_kind: "supply"
      expect(response).to have_http_status(:ok)
      expect(json_body["items"]).to eq([ supply_item_json(strip) ])

      disable_supplies!
      json_post "/pharmacy/items/search", q: "tira reagente", item_kind: "supply"
      expect([ response.status, json_body ]).to eq([ 403, { "error" => "feature_disabled", "feature" => "pharmacy_supplies" } ])
    end

    it "`item_kind` diferente de supply, ou junto com `domain` → 422 path item_kind; sem item_kind, a busca de medicamento não traz insumo" do
      json_post "/pharmacy/items/search", q: "tira", item_kind: "medication"
      expect([ response.status, json_body["error"], json_body["path"] ]).to eq([ 422, "invalid_request", "item_kind" ])
      json_post "/pharmacy/items/search", q: "tira", item_kind: "supply", domain: "vector_control"
      expect([ response.status, json_body["path"] ]).to eq([ 422, "item_kind" ])

      strip
      json_post "/pharmacy/items/search", q: "losartana"
      expect(response).to have_http_status(:ok)
      expect(json_body["items"]).not_to be_empty
      expect(json_body["items"].map(&:keys).uniq).to eq([ medication_item_keys ])
    end
  end

  describe "entrada e abertura" do
    before { sign_in_as(keeper) }

    it "nota com insumo responde o `<lot>` com `item_kind: supply`; sem `pharmacy_supplies` → item_not_allowed_here" do
      receipt([ supply_line(manufacturer: "Accu") ])
      expect(response).to have_http_status(:created)
      lot = StockLot.find_by!(supply_catalog_item_id: lancet.id)
      expect(json_body["items"].sole).to eq(
        "lot" => { "id" => lot.id, "item" => supply_item_json(lancet), "lot_number" => "LAN-1", "expires_on" => (today + 300).iso8601,
                   "manufacturer" => "Accu" },
        "quantity" => "200.00"
      )

      disable_supplies!
      receipt([ supply_line(lot_number: "LAN-2") ])
      expect([ response.status, json_body["problems"] ]).to eq([ 422, [ { "path" => "items[0]", "error" => "item_not_allowed_here" } ] ])
    end

    it "abertura de insumo responde o `<lot>` com `item_kind: supply` e aparece em GET /pharmacy/openings (A6)" do
      json_post "/pharmacy/openings", location_id: central.id, items: [ supply_line(quantity: "40") ]
      expect(response).to have_http_status(:created)
      expect(json_body["items"].sole["lot"]["item"]).to eq(supply_item_json(lancet))

      json_post "/pharmacy/openings", location_id: central.id, items: [ supply_line(lot_number: "LAN-9", quantity: "1") ]
      expect([ response.status, json_body["problems"] ]).to eq([ 409, [ { "path" => "items[0].supply_catalog_item_id", "error" => "opening_exists" } ] ])

      get "/pharmacy/openings", params: { location_id: central.id }
      expect(response).to have_http_status(:ok)
      row = json_body["items"].sole["lots"].sole
      expect(row).to include("item_label" => lancet.description, "lot_number" => "LAN-1", "quantity" => "40.00")
      expect(row.dig("bnafar", "missing")).to eq(%w[unit_price_cents manufacturer_cnpj anvisa_registration health_program])
    end

    it "AMPP num insumo → 422 na entrada e no complemento, nunca o CHECK (A7)" do
      ObmPresentation.create!(ampp_code: "@brasil20038375080", vmp_code: "@brasil1000", anvisa_registration: "1234567890123",
                              description: "Paracetamol 500 mg", imported_at: Time.current)
      receipt([ supply_line(ampp_code: "@brasil20038375080") ])
      expect([ response.status, json_body["problems"] ]).to eq([ 422, [ { "path" => "items[0].ampp_code", "error" => "invalid_request" } ] ])

      lot = supply_lot!(central, item: lancet)
      patch "/pharmacy/lots/#{lot.id}/bnafar", params: { location_id: central.id, expected_version: lot.bnafar_version,
                                                         ampp_code: "@brasil20038375080" }.to_json,
                                               headers: { "CONTENT_TYPE" => "application/json" }
      expect([ response.status, json_body["error"], json_body["path"] ]).to eq([ 422, "invalid_request", "ampp_code" ])
      expect(lot.reload).to have_attributes(ampp_code: nil, bnafar_version: 0)
    end
  end

  describe "movimentos do lote de insumo" do
    let(:unit) { create_unit("UBS Jardim das Flores") }
    let(:farmacia) { unit_location!(unit) }
    let!(:lot) { supply_lot!(central, item: lancet, quantity: "100") }

    it "transferência do central para a unidade leva o lote de insumo e o recebimento soma" do
      sign_in_as(keeper)
      json_post "/pharmacy/transfers", from_location_id: central.id, to_location_id: farmacia.id, items: [ { lot_id: lot.id, quantity: "30" } ]
      expect(response).to have_http_status(:created)
      expect(json_body["items"].sole["lot"]).to include("id" => lot.id, "item" => supply_item_json(lancet))
      transfer_id = json_body["id"]

      sign_in_as(pharmacy_staff!(farmacia, "pharmacist"))
      json_post "/pharmacy/transfers/#{transfer_id}/receive", { items: [ { lot_id: lot.id, quantity_received: "30" } ] }
      expect(response).to have_http_status(:ok)
      expect(json_body["items"].sole).to include("quantity_received" => "30.00", "difference" => "0.00")
      expect(json_body["items"].sole["lot"]["item"]["item_kind"]).to eq("supply")
      expect(balance_of(farmacia, lot)).to eq(30)
      expect(balance_of(central, lot)).to eq(70)
      expect(StockMovement.where(stock_lot_id: lot.id).pluck(:supply_catalog_item_id).uniq).to eq([ lancet.id ])
    end

    it "ajuste de inventário de um lote de insumo responde o item" do
      stepped_up!(keeper)
      json_post "/pharmacy/adjustments", location_id: central.id, lot_id: lot.id, kind: "adjustment", counted_quantity: "95",
                                         reason: "Contagem do inventário de outubro"
      expect(response).to have_http_status(:created)
      expect(json_body).to include("kind" => "adjustment", "quantity" => "-5.00", "counted_quantity" => "95.00", "balance_at_request" => "100.00")
      expect(json_body["lot"]).to include("id" => lot.id, "item" => supply_item_json(lancet))
      expect(json_body).not_to have_key("loss_code")
    end

    it "extrato do lote de insumo" do
      sign_in_as(keeper)
      get "/pharmacy/lots/#{lot.id}/movements", params: { location_id: central.id }
      expect(response).to have_http_status(:ok)
      expect(json_body["lot"].except("bnafar")).to eq(
        "id" => lot.id, "item" => supply_item_json(lancet), "lot_number" => lot.lot_number, "expires_on" => lot.expires_on.iso8601,
        "manufacturer" => nil
      )
      expect(json_body["lot"]["bnafar"]).to eq("version" => 0, "missing" => %w[unit_price_cents manufacturer_cnpj anvisa_registration health_program])
      expect(json_body["balance"]).to eq("100.00")
      expect(json_body["movements"].map { |row| [ row["kind"], row["quantity"] ] }).to eq([ [ "receipt", "100.00" ] ])
    end

    it "saída externa de lote de insumo responde o `<lot>` com `item_kind: supply` (A6)" do
      stepped_up!(keeper)
      json_post "/pharmacy/external_exits", location_id: central.id, exit_type: "S-D", destination_kind: "cnpj", destination_code: "12ABC34501DE35",
                                            reason: "Doação de excedente à entidade filantrópica", items: [ { lot_id: lot.id, quantity: 10 } ]
      expect(response).to have_http_status(:created)
      expect(json_body["items"].sole["lot"]).to include("id" => lot.id, "item" => supply_item_json(lancet))
      expect(balance_of(central, lot)).to eq(90)

      get "/pharmacy/external_exits", params: { location_id: central.id }
      expect(response).to have_http_status(:ok)
      expect(json_body["external_exits"].sole["items"].sole["lot"]["item"]["item_kind"]).to eq("supply")
    end
  end

  it "a resposta de medicamento não muda (mesmas chaves); o `<item>` de insumo tem as chaves do de medicamento" do
    sign_in_as(keeper)
    receipt([ { catalog_item_id: losartana.id, lot_number: "LOS-1", expires_on: (today + 300).iso8601, quantity: "30" }, supply_line ])
    expect(response).to have_http_status(:created)
    medication, supply = json_body["items"]
    expect(medication.keys).to eq(%w[lot quantity])
    expect(medication["lot"].keys).to eq(lot_keys)
    expect(medication["lot"]["item"]).to eq(
      "catalog_item_id" => losartana.id, "catmat_code" => losartana.catmat_code, "name" => losartana.label, "unit" => losartana.unit,
      "dispensing_unit" => Pharmacy::DispensingUnit.for(losartana), "controlled" => false, "controlled_list" => nil, "vmp_code" => nil
    )
    expect(supply["lot"].keys).to eq(lot_keys)
    expect(supply["lot"]["item"].keys).to include(*medication_item_keys)
    expect(supply["lot"]["item"].keys - medication_item_keys).to contain_exactly("supply_catalog_item_id", "item_kind", "group")
  end

  # `Json.catalog_for` devolve os dois catálogos: a receita externa (só
  # medicamento) não aceita o id de um material em `catalog_item_id`.
  it "receita externa com o id de um material em `catalog_item_id` → invalid_item" do
    farmacia = unit_location!(create_unit("UBS Centro"))
    sign_in_as(pharmacy_staff!(farmacia, "pharmacist"))
    json_post "/pharmacy/external_prescriptions",
              location_id: farmacia.id, patient_id: registry_patient!.id, issued_on: today.iso8601,
              prescriber: { name: "Dra. Beltrana Souza", council: "CRM", council_state: "PR", council_number: "54321" },
              items: [ { catalog_item_id: lancet.id, quantity: "30", quantity_unit: "unidade", dosage_instructions: "uso diário", continuous: false } ]
    expect(response).to have_http_status(:unprocessable_entity)
    expect(json_body["problems"]).to include("path" => "items[0].catalog_item_id", "error" => "invalid_item")
    expect(ExternalPrescription.count).to eq(0)
  end
end
