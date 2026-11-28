require "tmpdir"
require "json"

# Spec puro: spec_helper carrega o gravador; sem Rails.
RSpec.describe CoverageMap do
  describe ".enabled?" do
    it "é true só para RS_COVERAGE_MAP=1" do
      expect(described_class.enabled?({ "RS_COVERAGE_MAP" => "1" })).to be(true)
      expect(described_class.enabled?({})).to be(false)
      expect(described_class.enabled?({ "RS_COVERAGE_MAP" => "" })).to be(false)
      expect(described_class.enabled?({ "RS_COVERAGE_MAP" => "0" })).to be(false)
    end
  end

  describe ".touched" do
    it "lista só app/ e lib/ com contagem maior que antes" do
      before = { "/r/app/models/a.rb" => [1, 0, nil], "/r/app/models/b.rb" => [0, 0] }
      after = {
        "/r/app/models/a.rb" => [1, 2, nil],
        "/r/app/models/b.rb" => [0, 0],
        "/r/spec/support/x.rb" => [5],
        "/r/lib/c.rb" => { lines: [1] }
      }

      expect(described_class.touched(before, after, root: "/r")).to eq(%w[app/models/a.rb lib/c.rb])
    end

    it "conta arquivo que só aparece depois, com contagem > 0" do
      after = { "/r/app/models/n.rb" => [0, 3], "/r/app/models/z.rb" => [0, 0] }

      expect(described_class.touched({}, after, root: "/r")).to eq(%w[app/models/n.rb])
    end
  end

  describe CoverageMap::Recorder do
    subject(:recorder) { described_class.new(root: "/r") }

    before do
      recorder.record("./spec/requests/a_spec.rb", %w[app/models/a.rb])
      recorder.record("spec/models/a_spec.rb", %w[app/models/a.rb])
      recorder.record("./spec/models/a_spec.rb", %w[app/models/a.rb])
    end

    it "agrega por arquivo de app, normalizado, ordenado e sem repetição" do
      map = recorder.to_h(sha: "abc", generated_at: "2026-11-28T00:00:00Z")

      expect(map).to eq(
        "sha" => "abc",
        "generated_at" => "2026-11-28T00:00:00Z",
        "files" => { "app/models/a.rb" => %w[spec/models/a_spec.rb spec/requests/a_spec.rb] }
      )
    end

    it "grava JSON legível com mkdir_p" do
      Dir.mktmpdir do |dir|
        path = File.join(dir, "log/test-map/api.json")
        recorder.write(path, sha: "abc")

        json = JSON.parse(File.read(path))
        expect(json.keys).to match_array(%w[sha generated_at files])
        expect(json["sha"]).to eq("abc")
        expect(json["files"]["app/models/a.rb"]).to eq(%w[spec/models/a_spec.rb spec/requests/a_spec.rb])
      end
    end
  end
end
