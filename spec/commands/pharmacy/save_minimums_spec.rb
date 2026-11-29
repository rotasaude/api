require "rails_helper"

# Módulo 27 insumos, Task 5 (A9): SaveMinimums com as duas chaves. A chave da
# linha é [tipo, id]; a lista substituída inclui as duas (o que sobrou vai a 0).
RSpec.describe Pharmacy::SaveMinimums, type: :model do
  let!(:city) { supplies_city! }
  let!(:central) { central_location! }
  let(:keeper) { pharmacy_staff!(central, "stock_keeper") }
  let(:losartana) { catalog_item(268_856) }
  let(:lancet) { supply_item!(group: "lancet") }

  def save(rows, supplies: true) = described_class.call(location: central, rows: rows, by: keeper, supplies: supplies)
  def minimum_of(**key) = StockMinimum.find_by(stock_location_id: central.id, **key)&.minimum

  it "linha de insumo grava no índice do insumo; a de medicamento segue igual" do
    result = save([ { "supply_catalog_item_id" => lancet.id, "minimum" => "40" }, { "catalog_item_id" => losartana.id, "minimum" => "10" } ])
    expect(result.failure?).to be(false)
    expect(minimum_of(supply_catalog_item_id: lancet.id)).to eq(40)
    expect(minimum_of(catalog_item_id: losartana.id)).to eq(10)
    expect(save([ { "supply_catalog_item_id" => lancet.id, "minimum" => "45" }, { "catalog_item_id" => losartana.id, "minimum" => "10" } ]).payload[:changed]).to be(true)
    expect(minimum_of(supply_catalog_item_id: lancet.id)).to eq(45)
  end

  it "PUT só com losartana zera o mínimo da lanceta gravado antes" do
    save([ { "supply_catalog_item_id" => lancet.id, "minimum" => "40" }, { "catalog_item_id" => losartana.id, "minimum" => "10" } ])
    expect(save([ { "catalog_item_id" => losartana.id, "minimum" => "10" } ]).failure?).to be(false)
    expect(minimum_of(supply_catalog_item_id: lancet.id)).to eq(0)
    expect(minimum_of(catalog_item_id: losartana.id)).to eq(10)
  end

  it "as duas chaves na mesma linha → invalid_request minimums[i]; sem chave também" do
    result = save([ { "catalog_item_id" => losartana.id, "supply_catalog_item_id" => lancet.id, "minimum" => "1" } ])
    expect([ result.reason, result.details[:path] ]).to eq([ :invalid_request, "minimums[0]" ])
    result = save([ { "minimum" => "1" } ])
    expect([ result.reason, result.details[:path] ]).to eq([ :invalid_item, "minimums[0].catalog_item_id" ])
    expect(StockMinimum.count).to eq(0)
  end

  it "material inativo ou inexistente → invalid_item; insumo repetido → invalid_request" do
    lancet.update!(status: "removed")
    result = save([ { "supply_catalog_item_id" => lancet.id, "minimum" => "1" } ])
    expect([ result.reason, result.details[:path] ]).to eq([ :invalid_item, "minimums[0].supply_catalog_item_id" ])
    other = supply_item!(group: "glucose_strip")
    result = save([ { "supply_catalog_item_id" => other.id, "minimum" => "1" }, { "supply_catalog_item_id" => other.id, "minimum" => "2" } ])
    expect([ result.reason, result.details[:path] ]).to eq([ :invalid_request, "minimums[1].supply_catalog_item_id" ])
  end

  context "com pharmacy_supplies fora de uso (Q19)" do
    before { save([ { "supply_catalog_item_id" => lancet.id, "minimum" => "40" }, { "catalog_item_id" => losartana.id, "minimum" => "10" } ]) }

    it "PUT só com medicamento mantém o mínimo do insumo e troca o do medicamento" do
      expect(save([ { "catalog_item_id" => losartana.id, "minimum" => "12" } ], supplies: false).failure?).to be(false)
      expect(minimum_of(supply_catalog_item_id: lancet.id)).to eq(40)
      expect(minimum_of(catalog_item_id: losartana.id)).to eq(12)
      expect(save([], supplies: false).failure?).to be(false)
      expect(minimum_of(supply_catalog_item_id: lancet.id)).to eq(40)
      expect(minimum_of(catalog_item_id: losartana.id)).to eq(0)
    end

    it "linha de insumo → feature_disabled com a chave, sem gravar nada" do
      result = save([ { "supply_catalog_item_id" => lancet.id, "minimum" => "1" }, { "catalog_item_id" => losartana.id, "minimum" => "99" } ], supplies: false)
      expect([ result.reason, result.details[:feature] ]).to eq([ :feature_disabled, "pharmacy_supplies" ])
      expect(minimum_of(supply_catalog_item_id: lancet.id)).to eq(40)
      expect(minimum_of(catalog_item_id: losartana.id)).to eq(10)
    end
  end
end
