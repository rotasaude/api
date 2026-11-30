require "rails_helper"

# Módulo 26b, Task 5 (contrato §3; Q6, Q7, Q12, Q20, Q24, Q26, Q32): as regras
# do laudo e dos procedimentos do pedido por laudo, na ordem do brief e com o
# `path` exato de cada recusa. A OCI confere o grupo 09, os dois secundários e a
# consulta (Q20) ANTES da compatibilidade de cada secundário: a consulta que não
# é da OCI cai em oci_needs_consultation, não em incompatible_secondary.
RSpec.describe Regulation::LaudoRules, type: :model do
  before do
    apac_sigtap!
    cid10_release!
  end

  let(:release) { Terminology::Sigtap.release_for(Time.zone.today.strftime("%Y%m")) }
  let(:laudo) { { "clinical_summary" => "Paciente renal crônico em diálise três vezes por semana", "cid_secondary" => "E119",
                  "findings" => "Creatinina 8,2 mg/dL" } }

  def principal(code, quantity: 1) = { "sigtap_code" => code, "role" => "principal", "quantity" => quantity }
  def secondary(code, quantity: 1) = { "sigtap_code" => code, "role" => "secondary", "quantity" => quantity }

  def check(kind: "apac", target_code: "0305010107", cid10: "I10", laudo: self.laudo, procedures: [ principal("0305010107") ],
            release: self.release)
    described_class.check(kind: kind, target_code: target_code, cid10: cid10, laudo: laudo, procedures: procedures, release: release)
  end

  def refusal(result) = [ result.reason, result.details ]

  let(:oci) { [ principal("0901010014"), secondary("0204030030"), secondary("0301010072") ] }

  it "APAC válida: laudo normalizado (strip, CID maiúsculo sem ponto) e os procedimentos na ordem enviada" do
    result = check(laudo: laudo.merge("clinical_summary" => "  #{laudo['clinical_summary']}  ", "cid_secondary" => "e11.9"),
                   procedures: [ principal("0305010107", quantity: 12), secondary("0202010503") ])
    expect(result).to be_ok
    expect(result.payload[:laudo]).to eq(clinical_summary: laudo["clinical_summary"], cid_secondary: "E119",
                                         findings: "Creatinina 8,2 mg/dL", character: nil, clinic: nil)
    expect(result.payload[:procedures]).to eq([ { sigtap_code: "0305010107", role: "principal", quantity: 12 },
                                                { sigtap_code: "0202010503", role: "secondary", quantity: 1 } ])
  end

  it "achados e CID secundário opcionais (ausente, nulo ou em branco viram nulo)" do
    result = check(laudo: { "clinical_summary" => laudo["clinical_summary"], "cid_secondary" => " ", "findings" => nil })
    expect(result.payload[:laudo]).to include(cid_secondary: nil, findings: nil)
  end

  describe "recusas, na ordem" do
    it "cid10 ausente → invalid_request path cid10 (antes do laudo)" do
      expect(refusal(check(cid10: nil, laudo: nil))).to eq([ :invalid_request, { path: "cid10" } ])
    end

    it "laudo que não é objeto → path laudo; chave desconhecida → path laudo.<chave>" do
      expect(refusal(check(laudo: nil))).to eq([ :invalid_request, { path: "laudo" } ])
      expect(refusal(check(laudo: [ laudo ]))).to eq([ :invalid_request, { path: "laudo" } ])
      expect(refusal(check(laudo: laudo.merge("cid_principal" => "I10")))).to eq([ :invalid_request, { path: "laudo.cid_principal" } ])
    end

    it "clinical_summary fora de 20..4000 depois do strip → path laudo.clinical_summary" do
      [ "  #{'a' * 19}  ", "a" * 4001, nil, 123 ].each do |text|
        expect(refusal(check(laudo: laudo.merge("clinical_summary" => text)))).to eq([ :invalid_request, { path: "laudo.clinical_summary" } ])
      end
      expect(check(laudo: laudo.merge("clinical_summary" => "a" * 4000))).to be_ok
    end

    it "cid_secondary fora da release → invalid_cid10 path laudo.cid_secondary" do
      expect(refusal(check(laudo: laudo.merge("cid_secondary" => "Z999")))).to eq([ :invalid_cid10, { path: "laudo.cid_secondary" } ])
    end

    it "findings acima de 4000 → path laudo.findings" do
      expect(refusal(check(laudo: laudo.merge("findings" => "a" * 4001)))).to eq([ :invalid_request, { path: "laudo.findings" } ])
    end

    it "AIH: character em elective|urgent (path laudo.character) e clinic do sih_clinics.yml (path laudo.clinic)" do
      aih = laudo.merge("character" => "urgent", "clinic" => "03")
      args = { kind: "aih", target_code: "0407030026", procedures: [ principal("0407030026") ] }
      expect(check(**args, laudo: aih).payload[:laudo]).to include(character: "urgent", clinic: "03")
      expect(refusal(check(**args, laudo: aih.merge("character" => "emergency")))).to eq([ :invalid_request, { path: "laudo.character" } ])
      expect(refusal(check(**args, laudo: aih.except("character")))).to eq([ :invalid_request, { path: "laudo.character" } ])
      expect(refusal(check(**args, laudo: aih.merge("clinic" => "99")))).to eq([ :invalid_request, { path: "laudo.clinic" } ])
      expect(refusal(check(**args, laudo: aih.merge("clinic" => 3)))).to eq([ :invalid_request, { path: "laudo.clinic" } ])
    end

    it "`character` ou `clinic` numa APAC → path laudo.character / laudo.clinic; nulo vale como ausente" do
      expect(refusal(check(laudo: laudo.merge("character" => "elective")))).to eq([ :invalid_request, { path: "laudo.character" } ])
      expect(refusal(check(laudo: laudo.merge("clinic" => "03")))).to eq([ :invalid_request, { path: "laudo.clinic" } ])
      expect(check(laudo: laudo.merge("character" => nil, "clinic" => nil))).to be_ok
    end

    it "procedures: lista de 1..30 (path procedures)" do
      [ nil, [], { "0" => principal("0305010107") }, Array.new(31) { |i| secondary(format("02020%05d", i)) } ].each do |list|
        expect(refusal(check(procedures: list))).to eq([ :invalid_request, { path: "procedures" } ])
      end
    end

    it "item malformado → path procedures[i]; quantidade fora de 1..999 → path procedures[i].quantity" do
      expect(refusal(check(procedures: [ principal("0305010107"), "0202010503" ]))).to eq([ :invalid_request, { path: "procedures[1]" } ])
      expect(refusal(check(procedures: [ principal("0305010107"), secondary("20201050") ]))).to eq([ :invalid_request, { path: "procedures[1]" } ])
      expect(refusal(check(procedures: [ principal("0305010107"), secondary("0202010503").merge("role" => "main") ])))
        .to eq([ :invalid_request, { path: "procedures[1]" } ])
      expect(refusal(check(procedures: [ principal("0305010107"), secondary("0202010503").merge("cid" => "I10") ])))
        .to eq([ :invalid_request, { path: "procedures[1]" } ])
      [ 0, 1000, "1", 1.5 ].each do |quantity|
        expect(refusal(check(procedures: [ principal("0305010107", quantity: quantity) ])))
          .to eq([ :invalid_request, { path: "procedures[0].quantity" } ])
      end
    end

    it "código repetido → path procedures[i] (a repetição)" do
      expect(refusal(check(procedures: [ principal("0305010107"), secondary("0202010503"), secondary("0202010503") ])))
        .to eq([ :invalid_request, { path: "procedures[2]" } ])
    end

    it "exatamente um principal, igual ao alvo (path procedures)" do
      [ [ secondary("0202010503") ], [ principal("0305010107"), principal("0202010503") ], [ principal("0409050083") ] ].each do |list|
        expect(refusal(check(procedures: list))).to eq([ :invalid_request, { path: "procedures" } ])
      end
    end

    it "secundário sem compatibilidade com o principal na release → incompatible_secondary path procedures[1]" do
      expect(refusal(check(procedures: [ principal("0305010107"), secondary("0204030030") ])))
        .to eq([ :incompatible_secondary, { path: "procedures[1]" } ])
    end
  end

  describe "secundários em todo laudo (Q32) e o tipo de compatibilidade (Q24)" do
    it "APAC com um secundário compatível passa; AIH sem secundário passa" do
      expect(check(procedures: [ principal("0305010107"), secondary("0202010503") ])).to be_ok
      expect(check(kind: "aih", target_code: "0407030026", laudo: laudo.merge("character" => "elective", "clinic" => "01"),
                   procedures: [ principal("0407030026") ])).to be_ok
    end

    it "tipo 5 só conta com principal do grupo 09; tipo 2 nunca" do
      other = apac_release!("209803", procedures: {
        "0901010014" => [ "OCI DE TESTE", %w[06] ], "0409050083" => [ "POSTECTOMIA", %w[03 06] ],
        "0204030030" => [ "MAMOGRAFIA", %w[02 07] ], "0205020097" => [ "ULTRASSONOGRAFIA", %w[02 07] ],
        "0301010072" => [ "CONSULTA", %w[01 02 07] ]
      }, compatibilities: [
        %w[0901010014 06 0204030030 07 5], %w[0901010014 06 0301010072 07 1], %w[0901010014 06 0205020097 07 2],
        %w[0409050083 06 0204030030 07 5]
      ])
      expect(check(kind: "oci", target_code: "0901010014", procedures: oci, release: other)).to be_ok
      expect(refusal(check(kind: "oci", target_code: "0901010014", release: other,
                           procedures: oci + [ secondary("0205020097") ]))).to eq([ :incompatible_secondary, { path: "procedures[3]" } ])
      expect(refusal(check(target_code: "0409050083", release: other,
                           procedures: [ principal("0409050083"), secondary("0204030030") ]))).to eq([ :incompatible_secondary, { path: "procedures[1]" } ])
    end
  end

  describe "OCI (Q7, Q20)" do
    it "dois secundários compatíveis e a consulta passa" do
      expect(check(kind: "oci", target_code: "0901010014", procedures: oci)).to be_ok
    end

    it "sem a consulta → oci_needs_consultation; com um secundário → oci_needs_two_secondaries (path procedures)" do
      no_consultation = [ principal("0901010014"), secondary("0204030030"), secondary("0205020097") ]
      expect(refusal(check(kind: "oci", target_code: "0901010014", procedures: no_consultation)))
        .to eq([ :oci_needs_consultation, { path: "procedures" } ])
      expect(refusal(check(kind: "oci", target_code: "0901010014", procedures: [ principal("0901010014"), secondary("0301010072") ])))
        .to eq([ :oci_needs_two_secondaries, { path: "procedures" } ])
    end

    it "principal fora do grupo 09 → oci_principal_not_group_09 (path procedures)" do
      expect(refusal(check(kind: "oci", target_code: "0305010107", procedures: [ principal("0305010107"), secondary("0202010503") ])))
        .to eq([ :oci_principal_not_group_09, { path: "procedures" } ])
    end

    it "Q20: OCI de saúde bucal com a 0301010048 passa; com a 0301010072 (não é dela) → oci_needs_consultation" do
      expect(check(kind: "oci", target_code: "0907010016",
                   procedures: [ principal("0907010016"), secondary("0204010039"), secondary("0301010048") ])).to be_ok
      expect(refusal(check(kind: "oci", target_code: "0907010016",
                           procedures: [ principal("0907010016"), secondary("0204010039"), secondary("0301010072") ])))
        .to eq([ :oci_needs_consultation, { path: "procedures" } ])
    end

    it "OCI com a consulta e um secundário que não é dela → incompatible_secondary com o índice" do
      expect(refusal(check(kind: "oci", target_code: "0901010014", procedures: oci + [ secondary("0204010039") ])))
        .to eq([ :incompatible_secondary, { path: "procedures[3]" } ])
    end
  end

  it "nenhuma recusa leva o texto do laudo nem o CID nos detalhes" do
    result = check(laudo: laudo.merge("cid_secondary" => "Z999"))
    expect(result.details.to_s).not_to include("Z999")
    expect(result.inspect).not_to include(laudo["clinical_summary"])
  end
end
