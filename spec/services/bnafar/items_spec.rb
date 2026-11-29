require "rails_helper"

# Módulo 27b (Q15, Q16, Q21) e módulo 27 insumos (Task 6): o item de um lote no
# envio à BNAFAR. O material do catálogo da plataforma tem chave própria
# (`supply:<id>`), o rótulo é a descrição do CATMAT, não tem VMP e nunca falta
# código (sempre há CATMAT).
RSpec.describe Bnafar::Items, type: :model do
  before { pharmacy_city! }
  let(:central) { central_location! }
  let(:lancet) { supply_item!(group: "lancet", catmat_code: 470_201) }
  let(:strip) { supply_item!(group: "glucose_strip", catmat_code: 470_202) }

  it "insumo: chave supply:<id> por material, rótulo = descrição, CATMAT do lote, sem VMP e sem código faltando" do
    first = supply_lot!(central, item: lancet)
    second = supply_lot!(central, item: strip)
    items = described_class.new([ first, second ])

    expect([ items.key(first), items.key(second) ]).to eq([ "supply:#{lancet.id}", "supply:#{strip.id}" ])
    expect([ items.label(first), items.label(second) ]).to eq([ lancet.description, strip.description ])
    expect([ items.catmat(first), items.catmat(second) ]).to eq([ 470_201, 470_202 ])
    expect([ items.vmp(first), items.missing_code(first) ]).to eq([ nil, nil ])
  end

  it "medicamento e insumo no mesmo lote de leitura: cada um com a sua chave" do
    losartana.update_columns(vmp_code: "@brasil1000")
    drug = stocked_lot!(central, item: losartana, quantity: "5")
    supply = supply_lot!(central, item: lancet)
    items = described_class.new([ drug, supply ])

    expect([ items.key(drug), items.key(supply) ]).to eq([ "medication:#{losartana.id}", "supply:#{lancet.id}" ])
    expect([ items.label(drug), items.vmp(drug) ]).to eq([ losartana.label, "@brasil1000" ])
  end

  it "o rótulo do registro guardado (Bnafar::Json.labels) lê o material pela chave" do
    record = Struct.new(:item_key).new("supply:#{lancet.id}")
    expect(Bnafar::Json.labels([ record ])).to eq("supply:#{lancet.id}" => lancet.description)
  end
end
