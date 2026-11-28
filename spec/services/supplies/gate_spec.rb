require "rails_helper"

# Módulo 27 (insumos): os gates de pharmacy_supplies e supply_programs.
RSpec.describe Supplies::Gate do
  it "usa a chave pharmacy_supplies" do
    expect(described_class::KEY).to eq("pharmacy_supplies")
    expect(SupplyPrograms::Gate::KEY).to eq("supply_programs")
  end

  it "usable? falso com cidade nula ou sem id" do
    expect(described_class.usable?(nil)).to be(false)
    expect(described_class.usable?(City.new)).to be(false)
    expect(SupplyPrograms::Gate.usable?(nil)).to be(false)
    expect(SupplyPrograms::Gate.usable?(City.new)).to be(false)
  end

  it "verdadeiro com a cadeia ligada; falso sem ela" do
    city = clinical_city!
    maintainer = ledi_maintainer!
    expect(described_class.usable?(city)).to be(false)
    expect(SupplyPrograms::Gate.usable?(city)).to be(false)
    Platform::Features.set!(city: city, key: "pharmacy", enabled: true, maintainer: maintainer)
    Platform::Features.set!(city: city, key: "pharmacy_supplies", enabled: true, maintainer: maintainer)
    expect(described_class.usable?(city)).to be(true)
    expect(SupplyPrograms::Gate.usable?(city)).to be(false)
    Platform::Features.set!(city: city, key: "supply_programs", enabled: true, maintainer: maintainer)
    expect(SupplyPrograms::Gate.usable?(city)).to be(true)
  end
end
