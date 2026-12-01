require "rails_helper"

# Módulo 26b, Task 8 (contrato §4; Q13; Valor 11): a prévia da autorização —
# linha da FPO, saldo, reserva e número — pelas regras do Authorize, sem gravar
# nada e sem dado do laudo. Só o care_regulator; rota só do laudo.
RSpec.describe "Regulação — prévia da autorização", type: :request do
  include ActiveSupport::Testing::TimeHelpers

  let(:now) { Time.zone.local(2026, 11, 10, 10, 0) }

  before { travel_to now }

  let!(:city) { apac_city! }
  let(:regulator) { apac_regulator! }
  let(:provider) { external_provider! }
  let(:request_row) { laudo_request!(kind: "apac", code: "0305010107") }
  let(:offer) { offer!(provider: provider, target_type: "procedure", target_code: "0305010107") }
  let!(:faec_line) do
    fpo_line!(provider: provider, code: "0305010107", financing: "faec", faec_program: "040017", amount_cents: 1_000_000,
              complement_cents_per_unit: 1_000)
  end
  let!(:credits_line) { fpo_line!(provider: provider, code: "03", level: "group", financing: "credits", amount_cents: 200_000) }
  let(:keys) { %w[financing financing_default faec_program fpo_line balance_cents reserved_cents ceiling_applies ceiling_ok numbered fifth_digit] }

  before do
    city_profile!.update!(ibge_code: "4106902")
    number_range!(kind: "apac", fifth_digit: "2")
  end

  def preview(query = {})
    get "/regulation/requests/#{request_row.id}/authorization_preview", params: { offer_id: offer.id }.merge(query)
  end

  it "mostra linha, saldo e reserva sem gravar; o financiamento enviado troca a linha" do
    request_row
    sign_in_as(regulator)
    before_events = DomainEvent.count
    preview
    expect(response).to have_http_status(:ok)
    expect(json_body).to eq(
      "financing" => "faec", "financing_default" => "faec", "faec_program" => "040017",
      "fpo_line" => { "id" => faec_line.id, "level" => "procedure", "code" => "0305010107", "amount_cents" => 1_000_000,
                      "complement_cents_per_unit" => 1_000 },
      "balance_cents" => 1_000_000, "reserved_cents" => 25_157 + 1_000, "ceiling_applies" => true, "ceiling_ok" => true,
      "numbered" => true, "fifth_digit" => "2"
    )

    preview(financing: "credits")
    expect(json_body).to include("financing" => "credits", "financing_default" => "faec", "faec_program" => nil,
                                 "balance_cents" => 200_000, "reserved_cents" => 25_157, "ceiling_ok" => true, "fifth_digit" => "9")
    expect(json_body["fpo_line"]).to include("id" => credits_line.id, "level" => "group", "code" => "03")

    # Q37: sem linha MAC do prestador na competência, o MAC fica fora do teto.
    preview(financing: "mac")
    expect(json_body).to include("fpo_line" => nil, "balance_cents" => nil, "reserved_cents" => nil, "ceiling_applies" => false,
                                 "ceiling_ok" => true)

    preview(financing: "other")
    expect(json_body).to include("fpo_line" => nil, "ceiling_applies" => false, "ceiling_ok" => true, "numbered" => true)

    expect([ RegulationAuthorization.count, FpoReservation.count, AuthorizationNumberRange.sole.next_number ]).to eq([ 0, 0, 1 ])
    expect(DomainEvent.count).to eq(before_events)
    expect(request_row.reload).to have_attributes(status: "pending", version: 2)
  end

  it "Q37: prestador sem linha MAC (só FAEC e créditos) → MAC com ceiling_applies false; com linha MAC sem saldo → ceiling_applies e ceiling_ok false" do
    credits_line
    sign_in_as(regulator)
    preview(financing: "mac")
    expect(json_body).to include("fpo_line" => nil, "ceiling_applies" => false, "ceiling_ok" => true)
    fpo_line!(provider: provider, code: "02", level: "group", financing: "mac", amount_cents: 1_000_000)
    preview(financing: "mac")
    expect(json_body).to include("fpo_line" => nil, "ceiling_applies" => true, "ceiling_ok" => false)
  end

  it "saldo curto: ceiling_ok false; momento after: numbered false e sem 5º dígito" do
    sign_in_as(regulator)
    RegulationApacSetting.current.update!(authorization_moment: "after", version: 2)
    faec_line.update!(amount_cents: 1_000, version: 2)
    preview
    expect(json_body).to include("balance_cents" => 1_000, "reserved_cents" => 26_157, "ceiling_ok" => false, "numbered" => false,
                                 "fifth_digit" => nil)
  end

  # Fix round 1 (Minor 4): na reautorização depois da 1ª falta, a reserva viva na
  # mesma linha passa à autorização nova sem conferir saldo; outra linha, o teto normal.
  it "reautorização: mesma linha → reserved_cents da viva e ceiling_ok mesmo sem saldo; outra linha → teto normal" do
    faec_line.update!(amount_cents: 26_157, version: 2)
    result = CareRegulation::Authorize.call(request: request_row, offer_id: offer.id, version: request_row.version, by: regulator,
                                            apac: true)
    raise "autorização recusada: #{result.reason}" if result.failure?

    at = 2.days.from_now.change(hour: 14)
    CareRegulation::ScheduleExternal.call(request: request_row.reload, at: at.iso8601, place: "Clínica Contratada", notes: nil,
                                          version: request_row.version, by: regulator)
    travel_to at
    missed = CareRegulation::RecordOutcome.call(request: request_row.reload, result: "missed", version: request_row.version, by: regulator)
    raise "falta recusada: #{missed.reason}" if missed.failure?

    sign_in_as(regulator)
    preview
    expect(json_body).to include("balance_cents" => 0, "reserved_cents" => 26_157, "ceiling_applies" => true, "ceiling_ok" => true)
    expect(json_body.dig("fpo_line", "id")).to eq(faec_line.id)

    other = external_provider!
    fpo_line!(provider: other, code: "0305010107", financing: "faec", faec_program: "040017", amount_cents: 10_000)
    get "/regulation/requests/#{request_row.id}/authorization_preview",
        params: { offer_id: offer!(provider: other, target_type: "procedure", target_code: "0305010107").id }
    expect(json_body).to include("balance_cents" => 10_000, "reserved_cents" => 25_157, "ceiling_ok" => false)
    expect(FpoReservation.live.count).to eq(1)
  end

  it "não traz laudo: só as chaves do Valor 11, sem resumo clínico, CID nem paciente" do
    sign_in_as(regulator)
    preview
    expect(json_body.keys).to match_array(keys)
    expect(response.body).not_to include(RegulationApacHelpers::LAUDO_SUMMARY)
    expect(response.body).not_to include("I10")
    expect(response.body).not_to include(request_row.patient_id)
  end

  it "recusas: financiamento e programa inválidos (path), offer_id malformado, oferta de outro alvo, chave desconhecida, fora de pending" do
    sign_in_as(regulator)
    preview(financing: "sus")
    expect([ response.status, json_body ]).to eq([ 422, { "error" => "invalid_request", "path" => "financing" } ])
    preview(faec_program: "999999")
    expect([ response.status, json_body ]).to eq([ 422, { "error" => "invalid_request", "path" => "faec_program" } ])
    get "/regulation/requests/#{request_row.id}/authorization_preview", params: { offer_id: "x" }
    expect([ response.status, json_body ]).to eq([ 422, { "error" => "invalid_request", "path" => "offer_id" } ])
    get "/regulation/requests/#{request_row.id}/authorization_preview", params: { offer_id: offer!(provider: provider).id }
    expect([ response.status, json_body ]).to eq([ 422, { "error" => "invalid_offer" } ])
    preview(cid10: "I10")
    expect([ response.status, json_body ]).to eq([ 422, { "error" => "invalid_request", "path" => "cid10" } ])
    get "/regulation/requests/#{SecureRandom.uuid}/authorization_preview", params: { offer_id: offer.id }
    expect(response).to have_http_status(:not_found)
    CareRegulation::Decide.call(request: request_row, decision: "return", reason: "Falta exame complementar", version: request_row.version,
                                by: regulator)
    preview
    expect([ response.status, json_body ]).to eq([ 409, { "error" => "invalid_transition" } ])
  end

  it "só o care_regulator; interruptor desligado → 403 feature_disabled" do
    sign_in_as(regulation_admin!)
    preview
    expect([ response.status, json_body ]).to eq([ 403, { "error" => "missing_role" } ])
    sign_in_as(regulator)
    Platform::Features.set!(city: city, key: Regulation::ApacGate::KEY, enabled: false, maintainer: ledi_maintainer!)
    preview
    expect([ response.status, json_body ]).to eq([ 403, { "error" => "feature_disabled", "feature" => "care_regulation_apac" } ])
  end
end
