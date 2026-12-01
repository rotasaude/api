require "rails_helper"

# O vetor de canonicalização do contracts (clinical/examples/canonical/, tag
# clinical-v1.0.0, commit ff7df1d): o gerador RFC 8785 do api reproduz os bytes
# e o SHA-256 publicados, e os exemplos de origem passam nos esquemas copiados.
# Os manifestos dos exemplos (válidos e invalid-*) rodam contra as cópias de
# config/clinical/: detector de deriva entre a cópia e a tag.
RSpec.describe "Vetor RFC 8785 do contracts (clinical-v1.0.0)" do
  dir = Rails.root.join("spec/fixtures/clinical")
  let(:sums) do
    File.read(dir.join("canonical/SHA256SUMS")).lines.to_h { |line| line.split.then { |sha, name| [ name, sha ] } }
  end

  it "os SHA-256 publicados são os fixados no contrato" do
    # A tag clinical-v1.1.0 acrescentou os vetores do documento clínico (19c).
    expect(sums).to include("consultation-full.jcs" => "4caa5160378b1ed8a3a29a6338af1709dd6adbf7744a79e2996e5019d91f4e70",
                            "addendum-structured.jcs" => "6ba35a6bd3dab76bdbe515769608fe30473dd3acc15e280672b8b41e54259279")
  end

  # Módulo 26b, Task 15: o laudo de regulação (clinical-v1.3.0, ainda sem tag;
  # contracts feat/mod-26b-apac, commit cd7cead). Esquema e vetores presos ao SHA-256.
  it "os SHA-256 dos dois vetores do laudo e do esquema copiado são os do contracts" do
    expect(sums).to include("laudo-oci.jcs" => "0c79a781292879577305bedc8ce8daa7ffc016d8c1879035d0f6576a83519d2a",
                            "laudo-aih.jcs" => "828a00280d595c296be4c29ca4cb385f09c38baa8ed832238e438c1bda0821a6")
    expect(Digest::SHA256.file(Signatures::Canonical::SCHEMA_FILES.fetch(Signatures::Canonical::LAUDO_SCHEMA)).hexdigest)
      .to eq("37e60fd44bd1299918b02e09420d873c0104ff66caf96ccaedd9651d6b802a1e")
    expect(Digest::SHA256.file(dir.join("regulation-laudo/manifest.json")).hexdigest)
      .to eq("45662e5354f9aa001898170b5f54685d05e3de3884fddd42b9fc4ea09c036b70")
  end

  {
    "consultation-full" => [ "consultation/consultation-full.json", Signatures::Canonical::CONSULTATION_SCHEMA ],
    "addendum-structured" => [ "consultation-addendum/addendum-structured.json", Signatures::Canonical::ADDENDUM_SCHEMA ],
    "laudo-oci" => [ "regulation-laudo/laudo-oci.json", Signatures::Canonical::LAUDO_SCHEMA ],
    "laudo-aih" => [ "regulation-laudo/laudo-aih.json", Signatures::Canonical::LAUDO_SCHEMA ]
  }.each do |name, (source, schema)|
    it "#{name}: mesmos bytes e mesmo SHA-256; o exemplo é válido no esquema" do
      document = JSON.parse(File.read(dir.join(source)))
      expect { Signatures::Canonical.validate!(schema, document) }.not_to raise_error
      out = Signatures::Jcs.dump(document)
      expect(out.b).to eq(File.binread(dir.join("canonical/#{name}.jcs")))
      expect(Digest::SHA256.hexdigest(out)).to eq(sums.fetch("#{name}.jcs"))
    end
  end

  {
    "consultation" => Signatures::Canonical::CONSULTATION_SCHEMA,
    "consultation-addendum" => Signatures::Canonical::ADDENDUM_SCHEMA,
    "regulation-laudo" => Signatures::Canonical::LAUDO_SCHEMA
  }.each do |folder, schema|
    JSON.parse(File.read(dir.join(folder, "manifest.json"))).fetch("cases").each do |c|
      it "#{folder}/#{c['file']}: #{c['expect']}" do
        document = JSON.parse(File.read(dir.join(folder, c["file"])))
        if c["expect"] == "valid"
          expect { Signatures::Canonical.validate!(schema, document) }.not_to raise_error
        else
          expect { Signatures::Canonical.validate!(schema, document) }.to raise_error(Signatures::Canonical::Invalid, /#{Regexp.escape(c["expect"])}/)
        end
      end
    end
  end
end
