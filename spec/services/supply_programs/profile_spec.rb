require "rails_helper"

RSpec.describe SupplyPrograms::Profile do
  it "perfil de diabetes válido volta só com as chaves do programa" do
    raw = { "insulin_type" => "nph", "applications_per_day" => 2, "measurements_per_day" => 3 }
    expect(described_class.parse("diabetes", raw, prefix: "profile")).to eq([ raw, [] ])
  end

  it "`measurements_per_day: 11` → invalid_profile no path profile.measurements_per_day" do
    _profile, problems = described_class.parse("diabetes", { "insulin_type" => "nph", "applications_per_day" => 2, "measurements_per_day" => 11 }, prefix: "profile")
    expect(problems).to eq([ { path: "profile.measurements_per_day", error: "invalid_profile" } ])
  end

  it "ostomia sem `stoma_type` → invalid_profile; chave a mais também" do
    expect(described_class.parse("ostomy", {}, prefix: "profile").last).to eq([ { path: "profile.stoma_type", error: "invalid_profile" } ])
    expect(described_class.parse("ostomy", { "stoma_type" => "colostomy", "x" => 1 }, prefix: "enrollments[0].profile").last)
      .to eq([ { path: "enrollments[0].profile.x", error: "invalid_profile" } ])
  end

  it "valor que não é inteiro (nem booleano) é recusado" do
    _profile, problems = described_class.parse("diabetes", { "insulin_type" => "none", "applications_per_day" => true, "measurements_per_day" => "3" }, prefix: "profile")
    expect(problems.map { |p| p[:path] }).to eq(%w[profile.applications_per_day profile.measurements_per_day])
  end
end
