require "rails_helper"

# Módulo 26b, Task 6 (Q8, Q19; pré-voo A-n13): o dígito verificador (13ª
# posição) do número de APAC/AIH. Não há fórmula oficial: a regra é a da Q19
# (12 primeiros dígitos mod 11; resto 10 vira 0), gate de go-live. O arquivo de
# vetores da Task 0 tem um vetor só, não oficial (ramo 10 → 0); os restos 0–9
# vão calculados à mão abaixo (412610000000 é múltiplo de 11).
RSpec.describe Regulation::CheckDigit, type: :model do
  let(:vectors_file) { Rails.root.join("vendor/regulation/2026-11-30/check_digit_vectors.txt") }

  def vectors
    File.readlines(vectors_file, chomp: true).reject { |line| line.strip.empty? || line.start_with?("#") }
        .map { |line| line.split("\t").first }
  end

  it "cada número de vendor/regulation/<data>/check_digit_vectors.txt tem o DV calculado" do
    expect(vectors).not_to be_empty
    vectors.each do |number|
      expect(number).to match(/\A\d{13}\z/)
      expect(described_class.for(number[0, 12])).to eq(number[12])
    end
  end

  it "o vetor do arquivo exercita o resto 10, que vira 0" do
    expect(vectors).to include("3508100000010")
    expect(350_810_000_001 % 11).to eq(10)
    expect(described_class.for("350810000001")).to eq("0")
  end

  {
    "412610000000" => "0", "412610000001" => "1", "412610000002" => "2", "412610000003" => "3",
    "412610000004" => "4", "412610000005" => "5", "412610000006" => "6", "412610000007" => "7",
    "412610000008" => "8", "412610000009" => "9", "412610000010" => "0"
  }.each do |twelve, digit|
    it "#{twelve} (resto #{twelve.to_i % 11}) → DV #{digit}" do
      expect(described_class.for(twelve)).to eq(digit)
    end
  end

  it "os casos à mão cobrem os restos 0 a 10" do
    expect((412_610_000_000..412_610_000_010).map { |n| n % 11 }).to eq((0..10).to_a)
  end

  it "12 dígitos só: menos, mais, não-dígito ou não-texto → ArgumentError" do
    [ "41267000000", "4126700000011", "41267000000a", " 412670000001", 412_670_000_001, nil ].each do |bad|
      expect { described_class.for(bad) }.to raise_error(ArgumentError)
    end
  end
end
