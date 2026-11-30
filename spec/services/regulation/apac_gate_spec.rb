require "rails_helper"

# Módulo 26b (Valor 1): o interruptor da regulação por laudo (molde Regulation::RndsGate).
RSpec.describe Regulation::ApacGate, type: :model do
  let(:city) { clinical_city! }

  def enable!
    Platform::Features.set!(city: city, key: "care_regulation", enabled: true, maintainer: ledi_maintainer!)
    Platform::Features.set!(city: city, key: "care_regulation_apac", enabled: true, maintainer: ledi_maintainer!)
  end

  def stub_state
    allow(Platform::Features).to receive(:city_state).with(city)
      .and_return({ credentials: {}, ibge_code: "4106902", uf: "PR", pec_origin: false, pec_hmac_key: false })
  end

  it "KEY é care_regulation_apac" do
    expect(described_class::KEY).to eq("care_regulation_apac")
  end

  it "usable? é verdadeiro com SIGTAP de faturamento e care_regulation utilizável" do
    enable!
    stub_state
    allow(Platform::Features).to receive(:usable?).and_call_original
    allow(Platform::Features).to receive(:usable?).with(city, "care_regulation", anything).and_return(true)
    allow(Terminology::SigtapBilling).to receive(:loaded?).and_return(false)
    expect(described_class.usable?(city)).to be(false)
    allow(Terminology::SigtapBilling).to receive(:loaded?).and_return(true)
    expect(described_class.usable?(city)).to be(true)
    allow(Platform::Features).to receive(:usable?).with(city, "care_regulation", anything).and_return(false)
    expect(described_class.usable?(city)).to be(false)
  end

  it "enabled? só lê o interruptor" do
    expect(described_class.enabled?(city)).to be(false)
    enable!
    stub_state
    allow(Terminology::SigtapBilling).to receive(:loaded?).and_return(false)
    expect(described_class.enabled?(city)).to be(true)
    expect(described_class.usable?(city)).to be(false)
  end

  it "enabled? e usable? são falsos sem cidade" do
    expect(described_class.enabled?(nil)).to be(false)
    expect(described_class.usable?(nil)).to be(false)
  end
end
