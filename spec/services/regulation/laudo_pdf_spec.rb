require "rails_helper"
require "pdf/reader"

# Módulo 26b, Task 13 (contrato §3): o laudo em PDF na folha do
# Consultations::Print. Texto extraído com PDF::Reader; o bloco do autorizador
# traz o número só quando a autorização foi emitida; o rodapé (assinatura
# digital, Task 15) substitui as linhas de assinatura à mão.
RSpec.describe Regulation::LaudoPdf, type: :model do
  include ActiveSupport::Testing::TimeHelpers

  before { travel_to Time.zone.local(2026, 11, 10, 10, 0) }

  let!(:city) { apac_city! }
  let!(:profile) { city_profile! }
  let(:footer) { Data.define(:text).new("Rodapé de assinatura digital do teste") }

  def flat(laudo, **opts) = PDF::Reader.new(StringIO.new(described_class.call(laudo, **opts))).pages.map(&:text).join(" ").gsub(/\s+/, " ")

  def issue!(request, number: "2611000000012")
    offer = offer!(provider: external_provider!, target_type: "procedure", target_code: request.target_code)
    RegulationAuthorization.create!(regulation_request: request, care_offer: offer, authorized_by_user: apac_regulator!, month: Date.new(2026, 11, 1),
                                    authorization_kind: request.authorization_kind, number: number, stage: "issued",
                                    valid_from_competence: "202611", valid_until_competence: "202612")
    offer
  end

  it "OCI traz os secundários e a justificativa" do
    request = laudo_request!(kind: "oci", code: "0901010014")
    request.laudo.update!(cid_secondary: "E11", findings: "Achado-sigiloso-do-laudo")
    text = flat(request.laudo)
    expect(text).to include("Laudo para solicitação de OCI", request.requester_unit.name, "0901010014", "0204030030", "0301010072")
    expect(text).to include("Principal", "Secundário", "quantidade 1")
    expect(text).to include("CID principal: I10", "CID secundário: E11", RegulationApacHelpers::LAUDO_SUMMARY, "Achado-sigiloso-do-laudo")
    expect(text).to include("Solicitante", "CBO", "225125")
    expect(text).not_to include("Caráter")
  end

  it "APAC tem título próprio" do
    request = laudo_request!(kind: "apac", code: "0305010107")
    reader = PDF::Reader.new(StringIO.new(described_class.call(request.laudo)))
    expect(reader.info[:Title]).to eq("Laudo para solicitação de APAC")
  end

  it "AIH traz caráter e clínica" do
    request = laudo_request!(kind: "aih", code: "0407030026")
    text = flat(request.laudo)
    expect(text).to include("Laudo para solicitação de AIH", "Caráter: Eletivo", "Clínica: 01 — Cirúrgico")
  end

  it "emitida traz o número, a validade e o executante; sem número, o bloco vazio" do
    request = laudo_request!(kind: "apac", code: "0305010107")
    expect(flat(request.laudo)).to include("Autorizador", "Número da autorização: —")
    expect(flat(request.laudo)).not_to include("2611000000012")

    offer = issue!(request.reload)
    text = flat(request.reload.laudo)
    expect(text).to include("Número da autorização: 2611000000012", "Validade: 11/2026 a 12/2026", "Executante: #{offer.care_provider.name}")
  end

  # Onda final (item 8; Q53): o PDF que vai à assinatura (com rodapé) sai com o
  # bloco do autorizador em branco, mesmo com a autorização emitida — o número
  # chega ao executante pela guia e pela tela.
  it "com rodapé (o PDF assinado), o bloco do autorizador vem vazio mesmo emitida; sem rodapé, igual" do
    request = laudo_request!(kind: "apac", code: "0305010107")
    offer = issue!(request.reload)
    signed = flat(request.reload.laudo, footer: footer)
    expect(signed).to include("Autorizador", "Número da autorização: —", "Validade: —", "Executante: —")
    expect(signed).not_to include("2611000000012", offer.care_provider.name)
    expect(flat(request.laudo)).to include("Número da autorização: 2611000000012")
  end

  it "sem rodapé, as linhas de assinatura; com rodapé, o rodapé em toda página e sem linhas" do
    request = laudo_request!(kind: "apac", code: "0305010107")
    expect(flat(request.laudo)).to include("Assinatura e carimbo do solicitante", "Assinatura e carimbo do autorizador")
    signed = flat(request.laudo, footer: footer)
    expect(signed).to include("Rodapé de assinatura digital do teste")
    expect(signed).not_to include("Assinatura e carimbo")
  end

  it "nome e competência do procedimento saem do canônico (SIGTAP do ato), nunca da release ativa mais nova (Q51)" do
    request = laudo_request!(kind: "apac", code: "0305010107")
    apac_release!("202612", procedures: { "0305010107" => [ "HEMODIALISE NOME NOVO DE DEZEMBRO", %w[06] ] })
    travel_to Time.zone.local(2026, 12, 3, 10, 0)
    text = flat(RegulationLaudo.find(request.laudo.id))
    expect(text).to include("0305010107 — HEMODIALISE (MAXIMO 3 SESSOES POR SEMANA)", "competência 11/2026")
    expect(text).not_to include("NOME NOVO DE DEZEMBRO")
  end

  it "nascimento malformado não levanta nem mostra o valor" do
    request = laudo_request!(kind: "apac", code: "0305010107")
    laudo = request.laudo
    allow(laudo.regulation_request.patient).to receive(:birth_date).and_return("1961-02-31")
    text = flat(laudo)
    expect(text).to include("Nascimento: não informado")
    expect(text).not_to include("1961-02-31")
  end

  it "o PDF não vai ao inspect do laudo" do
    request = laudo_request!(kind: "apac", code: "0305010107")
    expect(request.laudo.inspect).not_to include(RegulationApacHelpers::LAUDO_SUMMARY)
  end
end
