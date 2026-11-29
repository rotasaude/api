require "rails_helper"

RSpec.describe Supplies::Search, type: :model do
  before do
    stub_supply_catmat!
    Supplies::CatalogImport.call(by: "rspec", client_for: ->(code) { Medications::Catmat::Client.new(class_code: code, sleeper: ->(_) {}) })
  end

  it "lanceta 28g acha a lanceta" do
    expect(described_class.call(q: "lanceta 28g").map(&:catmat_code)).to eq([ 460_002 ])
  end

  it "item removed fica fora; escondido também" do
    supply_item(460_002).update!(status: "removed")
    expect(described_class.call(q: "lanceta")).to be_empty
    supply_item(450_005).update!(hidden: true)
    expect(described_class.call(q: "agulha caneta")).to be_empty
  end

  it "grupos de programa antes de other; consulta curta devolve vazio" do
    expect(described_class.call(q: "insulina").map(&:group)).to match_array(%w[insulin_syringe pen_needle])
    supply_item(450_001).update!(search_text: "FRALDA INSULINA")
    groups = described_class.call(q: "insulina").map(&:group)
    expect(groups.last).to eq("other")
    expect(groups.first(2)).to match_array(%w[insulin_syringe pen_needle])
    expect(described_class.call(q: "a")).to eq([])
  end
end
