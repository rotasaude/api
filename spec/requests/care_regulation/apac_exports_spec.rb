require "rails_helper"

# Módulo 26b, Task 12 (contrato §7; Q10, Q23, Q31, Q36, Q41, Q43; pré-voo B8,
# A-c6, N-n9): a remessa APAC da rede própria.
#   GET  /regulation/apac_exports?health_unit_id=&competence= → { items } sem o arquivo;
#   POST /regulation/apac_exports { health_unit_id, competence } (step-up) → 201;
#   GET  /regulation/apac_exports/:id/file → o arquivo (SHA-256 gravado).
# Entram as autorizações apac/oci NUMERADAS do prestador `own` da unidade: a
# OCI encerrada `concluded` na competência; a APAC com o principal realizado
# nela. A quantidade é a contagem dos realizados na unidade, na validade, até
# a solicitada (Q41); o que foi ao BPA fica fora. municipal_admin ou
# billing_clerk; rota só do laudo.
RSpec.describe "Regulação — remessa APAC (26b)", type: :request do
  include ActiveSupport::Testing::TimeHelpers

  let(:now) { Time.zone.local(2026, 11, 10, 10, 0) }
  let(:path) { "/regulation/apac_exports" }

  before { travel_to now }

  let!(:city) { apac_city! }
  let(:admin) { regulation_admin! }
  let(:regulator) { apac_regulator! }
  let(:unit) { create_unit("Policlínica #{SecureRandom.hex(3)}", kind: "other", cnes: regulation_cnes) }
  let!(:own) { own_provider!(unit) }
  let(:performer) { doctor!(unit) }

  before do
    city_profile!.update!(ibge_code: "4106902")
    billing_settings!(by: admin)
    number_range!(kind: "apac", fifth_digit: "7")
    number_range!(kind: "apac", fifth_digit: "2")
    fpo_line!(provider: own, code: "0901010014", financing: "faec", faec_program: "040086", amount_cents: 5_000_000)
    fpo_line!(provider: own, code: "0305010107", financing: "faec", faec_program: "040017", amount_cents: 5_000_000)
  end

  def authorized!(kind:, code:, quantity: 1, procedures: nil, month: Date.new(2026, 11, 1), citizen: nil)
    request = laudo_request!(kind: kind, code: code, quantity: quantity, procedures: procedures, citizen: citizen)
    offer = CareOffer.find_by(care_provider: own, target_type: "procedure", target_code: code, month: month) ||
            offer!(provider: own, target_type: "procedure", target_code: code, month: month, quantity: 10)
    result = CareRegulation::Authorize.call(request: request, offer_id: offer.id, version: request.version, by: regulator, apac: true)
    raise "autorização recusada: #{result.reason}" if result.failure?

    patient = request.patient
    patient.update!(BillingHelpers::DEMOGRAPHICS.merge(cns: patient.cns.presence || Professionals::Cns.generate("apac-export:#{patient.id}")))
    request.reload
  end

  def record!(request, code, on: Date.new(2026, 11, 12), at: unit, quantity: 1, cbo: "225125")
    Billing::Record.insert!(patient: request.patient, establishment: Billing::Establishment.for_unit(at), professional: doctor!(at),
                            cbo_code: cbo, source: "manual", performed_on: on, sigtap_code: code, quantity: quantity,
                            cid10: nil, character: "elective", recorded_by: performer).reload
  end

  # Onda final (item 2): a OCI concluded ocupa vaga só até o encerramento, e o
  # relógio parado em 10/11 tem realizados datados de 12 a 14/11 — o
  # encerramento em novembro vai a 20/11 (depois deles; a competência não muda).
  def close!(request, outcome: "concluded", exit_reason: "1.1", at: [ Time.current, Time.zone.local(2026, 11, 20, 10, 0) ].max)
    result = Regulation::CloseOci.call(request: request.reload, outcome: outcome, exit_reason: exit_reason, version: request.version,
                                       by: regulator, now: at)
    raise "encerramento recusado: #{result.reason}" if result.failure?

    request.reload
  end

  # OCI com os dois secundários realizados na unidade e encerrada.
  def concluded_oci!(exit_reason: "1.2")
    request = authorized!(kind: "oci", code: "0901010014")
    record!(request, "0204030030")
    record!(request, "0301010072", on: Date.new(2026, 11, 14))
    close!(request, exit_reason: exit_reason)
  end

  # Hemodiálise (só APAC), quantidade 3.
  def hemodialysis!(performed: 3, quantity: 3)
    request = authorized!(kind: "apac", code: "0305010107", quantity: quantity)
    performed.times { |i| record!(request, "0305010107", on: Date.new(2026, 11, 12 + i)) }
    request
  end

  def generate(competence: "202611", by: admin, unit_id: unit.id)
    stepped_up!(by)
    json_post path, { health_unit_id: unit_id, competence: competence }
  end

  def number_of(request) = request.reload.current_authorization.number
  def rows_of(bytes) = bytes.split("\r\n")
  def records(bytes, kind, number) = rows_of(bytes).select { |row| row.start_with?(kind) && row[8, 13] == number }
  # [código, CBO, quantidade] dos registros 13 da APAC.
  def procedures_of(bytes, number) = records(bytes, "13", number).map { |row| [ row[21, 10], row[31, 6], row[37, 7].to_i ] }

  it "admin gera para a unidade própria e baixa; o SHA-256 confere; a lista não traz o arquivo" do
    oci = concluded_oci!
    apac = hemodialysis!
    log = capture_log { generate }
    expect(response).to have_http_status(:created)
    export = ApacExport.find(json_body["id"])
    expect(json_body).to eq(
      "id" => export.id, "competence" => "202611", "health_unit" => { "id" => unit.id, "name" => unit.name }, "apacs" => 2,
      "sha256" => export.sha256, "layout_version" => "2026-07-08", "version" => 1, "generated_at" => export.generated_at.utc.iso8601,
      "generated_by" => { "name" => nil }, "amount_cents" => 22_245 + (25_157 * 3), "skipped" => []
    )
    expect(DomainEvent.where(name: "apac_export.generated").map(&:payload)).to eq([ { "apac_export_id" => export.id, "user_id" => admin.id } ])

    get "#{path}/#{export.id}/file"
    expect(response).to have_http_status(:ok)
    expect(response.headers["Content-Type"]).to start_with("application/octet-stream")
    expect(response.headers["Content-Disposition"]).to include("APAC-#{unit.cnes}-202611-v1.txt")
    expect(response.headers["Cache-Control"]).to include("no-store")
    bytes = response.body.b
    expect(Digest::SHA256.hexdigest(bytes)).to eq(export.sha256)
    # Pela ordem do número: a APAC (5º dígito 2) antes da OCI (7); por APAC, 14 → 13 → 06.
    expect(rows_of(bytes).map { |row| row[0, 2] }).to eq(%w[01 14 13 06 14 13 13 13 06])
    expect(rows_of(bytes).first[0, 19]).to eq("01#APAC202611000002")

    oci_body = records(bytes, "14", number_of(oci)).sole
    expect([ oci_body[23, 7], oci_body[216, 10], oci_body[226, 2], oci_body[228, 8] ]).to eq([ unit.cnes, "0901010014", "12", "20261114" ])
    expect(oci_body[56, 1]).to eq("3")
    expect(oci_body[348, 10]).to eq("M410690001")
    expect(procedures_of(bytes, number_of(oci))).to contain_exactly([ "0901010014", "225125", 1 ], [ "0204030030", "225125", 1 ],
                                                                    [ "0301010072", "225125", 1 ])
    apac_body = records(bytes, "14", number_of(apac)).sole
    expect([ apac_body[216, 10], apac_body[226, 2] ]).to eq([ "0305010107", "12" ])
    expect(procedures_of(bytes, number_of(apac))).to eq([ [ "0305010107", "225125", 3 ] ])
    expect(records(bytes, "06", number_of(apac)).sole[21, 4]).to eq("I10 ")
    trail = DomainEvent.where(name: "clinical_record.viewed").map(&:payload).select { |p| p.key?("regulation_request_ids") }.sole
    expect(trail).to include("regulation_request_ids" => match_array([ oci.id, apac.id ]), "user_id" => admin.id)

    get path, params: { health_unit_id: unit.id, competence: "202611" }
    expect(response).to have_http_status(:ok)
    expect(json_body["items"].sole.keys).to match_array(%w[id competence health_unit apacs sha256 layout_version version generated_at
                                                          generated_by])
    expect(response.body).not_to include("file")
    expect(log).not_to include(apac.patient.full_name)
    expect(log).not_to include(apac.patient.mother_name) if apac.patient.mother_name.present?
    expect(log).not_to include("I10")
  end

  it "billing_clerk gera; a segunda geração é a versão 2; a lista vem da mais nova" do
    concluded_oci!
    clerk = billing_clerk!
    generate(by: clerk)
    expect(response).to have_http_status(:created)
    generate(by: clerk)
    expect([ response.status, json_body["version"] ]).to eq([ 201, 2 ])
    get path, params: { health_unit_id: unit.id }
    expect(json_body["items"].map { |i| i["version"] }).to eq([ 2, 1 ])
    get path
    expect(json_body["items"].size).to eq(2)
  end

  it "unidade sem prestador próprio → 422 not_own_provider; unidade sem APAC → 422 nothing_to_export; nada gravado" do
    other = create_unit("UBS #{SecureRandom.hex(3)}", cnes: regulation_cnes)
    generate(unit_id: other.id)
    expect([ response.status, json_body ]).to eq([ 422, { "error" => "not_own_provider", "path" => "health_unit_id" } ])
    generate
    expect([ response.status, json_body ]).to eq([ 422, { "error" => "nothing_to_export", "skipped" => [] } ])
    expect(ApacExport.count).to eq(0)
    expect(DomainEvent.where(name: "apac_export.generated")).to be_empty
  end

  it "autorização emitida sem procedimento realizado na competência fica fora; OCI aberta e not_concluded ficam fora" do
    hemodialysis!(performed: 0)
    open_oci = authorized!(kind: "oci", code: "0901010014")
    record!(open_oci, "0301010072")
    closed = authorized!(kind: "oci", code: "0901010014")
    close!(closed, outcome: "not_concluded", exit_reason: "1.4")
    generate
    expect([ response.status, json_body ]).to eq([ 422, { "error" => "nothing_to_export", "skipped" => [] } ])

    included = concluded_oci!
    generate
    expect(response).to have_http_status(:created)
    bytes = ApacExport.find(json_body["id"]).bytes
    expect(rows_of(bytes).select { |row| row.start_with?("14") }.map { |row| row[8, 13] }).to eq([ number_of(included) ])
  end

  # Q43 (b): a OCI concluded ainda awaiting_review (modo "depois", sem número) não entra.
  it "Q43: OCI concluded em awaiting_review fica fora; depois de emitida, entra" do
    RegulationApacSetting.current.update!(authorization_moment: "after", version: 2)
    request = concluded_oci!
    expect(request.current_authorization).to have_attributes(stage: "awaiting_review", number: nil)
    generate
    expect([ response.status, json_body ]).to eq([ 422, { "error" => "nothing_to_export", "skipped" => [] } ])

    reviewer = apac_regulator!
    reviewed = Regulation::ReviewAuthorization.call(authorization: request.current_authorization, decision: "issue", reason: nil,
                                                    version: request.reload.version, by: reviewer)
    expect(reviewed).to be_ok
    generate
    expect([ response.status, json_body["apacs"] ]).to eq([ 201, 1 ])
  end

  # Q65 (a): a APAC ou OCI emitida depois da competência de entrada (o
  # encerramento da OCI, Q23; a competência da Q44 na APAC única) entra na
  # remessa da competência seguinte gerada; o vínculo da Q52 impede a
  # duplicata — regerar a competência de entrada depois não a traz de volta.
  def review!(request)
    reviewed = Regulation::ReviewAuthorization.call(authorization: request.reload.current_authorization, decision: "issue", reason: nil,
                                                    version: request.version, by: apac_regulator!)
    raise "revisão recusada: #{reviewed.reason}" if reviewed.failure?

    request.reload
  end

  it "Q65: OCI concluída em novembro e emitida na revisão de dezembro → entra na remessa de dezembro, e só nela" do
    hemodialysis!(performed: 1, quantity: 1)
    RegulationApacSetting.current.update!(authorization_moment: "after", version: 2)
    late = concluded_oci!
    generate
    expect([ response.status, json_body["apacs"], json_body["skipped"] ]).to eq([ 201, 1, [] ])
    november = ApacExport.find(json_body["id"])

    travel_to Time.zone.local(2026, 12, 10, 10, 0)
    review!(late)
    generate(competence: "202612")
    expect([ response.status, json_body["apacs"] ]).to eq([ 201, 1 ])
    december = ApacExport.find(json_body["id"]).bytes
    expect(procedures_of(december, number_of(late)))
      .to contain_exactly([ "0901010014", "225125", 1 ], [ "0204030030", "225125", 1 ], [ "0301010072", "225125", 1 ])

    generate # 202611 v2: dezembro já leva a OCI
    expect([ response.status, json_body["version"], json_body["apacs"] ]).to eq([ 201, 2, 1 ])
    expect(records(ApacExport.find(json_body["id"]).bytes, "14", number_of(late))).to be_empty
    expect(rows_of(november.bytes).count { |row| row.start_with?("14") }).to eq(1)
    generate(competence: "202612") # a regeração de dezembro a repete
    expect(records(ApacExport.find(json_body["id"]).bytes, "14", number_of(late)).size).to eq(1)
  end

  it "Q65: APAC única emitida depois do fim da validade entra na remessa seguinte com o que foi feito; sem o principal, fica fora" do
    RegulationApacSetting.current.update!(authorization_moment: "after", version: 2)
    late = hemodialysis!(performed: 1, quantity: 2)
    idle = hemodialysis!(performed: 0, quantity: 1)
    travel_to Time.zone.local(2027, 1, 12, 10, 0)
    %w[7 2].each { |digit| number_range!(kind: "apac", fifth_digit: digit, year: 2027) }
    [ late, idle ].each { |request| review!(request) }
    expect(late.current_authorization.valid_until_competence).to eq("202612")
    generate(competence: "202701")
    expect([ response.status, json_body["apacs"], json_body["skipped"] ]).to eq([ 201, 1, [] ])
    expect(procedures_of(ApacExport.find(json_body["id"]).bytes, number_of(late))).to eq([ [ "0305010107", "225125", 1 ] ])
    generate(competence: "202702") # já levada por 202701
    expect([ response.status, json_body ]).to eq([ 422, { "error" => "nothing_to_export", "skipped" => [] } ])
  end

  # Q71: principal_not_performed sai UMA vez — na remessa da última
  # competência da validade da APAC única (aqui 202612: autorizada em
  # novembro, validade 202611–202612) e nas regerações dela; nas competências
  # seguintes não volta.
  it "Q71: principal_not_performed só na última competência da validade e nas regerações dela; ausente na seguinte" do
    idle = hemodialysis!(performed: 0, quantity: 1)
    good = hemodialysis!(performed: 0, quantity: 1)
    expect(idle.current_authorization.valid_until_competence).to eq("202612")
    travel_to Time.zone.local(2026, 12, 10, 10, 0)
    record!(good, "0305010107", on: Date.new(2026, 12, 3))
    skipped = [ { "authorization_id" => idle.reload.current_authorization.id, "reason" => "principal_not_performed" } ]
    generate(competence: "202612")
    expect([ response.status, json_body["version"], json_body["skipped"] ]).to eq([ 201, 1, skipped ])
    generate(competence: "202612") # regeração
    expect([ response.status, json_body["version"], json_body["skipped"] ]).to eq([ 201, 2, skipped ])

    travel_to Time.zone.local(2027, 1, 12, 10, 0)
    generate(competence: "202701")
    expect([ response.status, json_body ]).to eq([ 422, { "error" => "nothing_to_export", "skipped" => [] } ])
  end

  # Q41/Q44: a quantidade é a contagem dos realizados na unidade, na validade,
  # até a solicitada; a APAC só entra completa (ou na última competência).
  it "Q41: APAC com quantidade 3 e três realizados → 3; um quarto não passa da solicitada; incompleta fica pendente" do
    request = hemodialysis!
    record!(request, "0305010107", on: Date.new(2026, 11, 20))
    elsewhere = create_unit("Outra #{SecureRandom.hex(3)}", kind: "other", cnes: regulation_cnes)
    other = hemodialysis!(performed: 0, quantity: 2)
    record!(other, "0305010107", on: Date.new(2026, 11, 21))
    record!(other, "0305010107", on: Date.new(2026, 11, 22), at: elsewhere) # outra unidade não conta
    generate
    bytes = ApacExport.find(json_body["id"]).bytes
    expect(procedures_of(bytes, number_of(request))).to eq([ [ "0305010107", "225125", 3 ] ])
    expect(records(bytes, "14", number_of(other))).to be_empty # 1 de 2, validade até 202612: pendente (Q44)
    expect(json_body).to include("amount_cents" => 25_157 * 3, "skipped" => [])
  end

  # Q44: a APAC única entra numa remessa só.
  it "Q44: quantidade 3 com 2 em 202611 e 1 em 202612 → nada em 202611, as 3 em 202612" do
    request = hemodialysis!(performed: 2)
    generate
    expect([ response.status, json_body ]).to eq([ 422, { "error" => "nothing_to_export", "skipped" => [] } ])
    travel_to Time.zone.local(2026, 12, 10, 10, 0)
    record!(request, "0305010107", on: Date.new(2026, 12, 3))
    generate(competence: "202612")
    bytes = ApacExport.find(json_body["id"]).bytes
    expect(procedures_of(bytes, number_of(request))).to eq([ [ "0305010107", "225125", 3 ] ])
  end

  it "Q44: quantidade 2 com as duas em 202611 → entra em 202611; 202612 não repete o número; a regeração de 202611 repete" do
    request = hemodialysis!(performed: 2, quantity: 2)
    generate
    expect(records(ApacExport.find(json_body["id"]).bytes, "14", number_of(request)).size).to eq(1)
    travel_to Time.zone.local(2026, 12, 10, 10, 0)
    record!(request, "0305010107", on: Date.new(2026, 12, 3))
    generate(competence: "202612")
    expect([ response.status, json_body ]).to eq([ 422, { "error" => "nothing_to_export", "skipped" => [] } ])
    generate
    expect([ response.status, json_body["version"], json_body["apacs"] ]).to eq([ 201, 2, 1 ])
  end

  # Fix round 2 / Q52: um realizado conta para uma APAC só também entre
  # remessas (as ligações gravadas da outra competência).
  # X (quantidade 2) e Y (quantidade 3), mesmo código, paciente e unidade,
  # validade 202611–202612; X com os dois realizados de novembro (12 e 13/11).
  def overlapping_apacs!
    x = authorized!(kind: "apac", code: "0305010107", quantity: 2)
    travel_to(now + 1.minute)
    y = authorized!(kind: "apac", code: "0305010107", quantity: 3, citizen: Citizen.find_by!(patient_id: x.patient_id))
    expect(y.patient_id).to eq(x.patient_id)
    2.times { |i| record!(x, "0305010107", on: Date.new(2026, 11, 12 + i)) }
    [ x, y ]
  end

  it "duas APAC sobrepostas do mesmo código, paciente e unidade: X sai em 202611; Y em 202612 não reconta os de 202611" do
    x, y = overlapping_apacs!
    generate
    november = ApacExport.find(json_body["id"]).bytes
    expect(procedures_of(november, number_of(x))).to eq([ [ "0305010107", "225125", 2 ] ])
    expect(records(november, "14", number_of(y))).to be_empty # 0 de 3: pendente

    travel_to Time.zone.local(2026, 12, 10, 10, 0)
    record!(x, "0305010107", on: Date.new(2026, 12, 3))
    generate(competence: "202612")
    december = ApacExport.find(json_body["id"]).bytes
    expect(records(december, "14", number_of(x))).to be_empty
    expect(procedures_of(december, number_of(y))).to eq([ [ "0305010107", "225125", 1 ] ])
  end

  # Q49: ao gerar C, a APAC conta como exportada (e os realizados dela como
  # usados) só pela versão MAIS NOVA da remessa de competência ANTERIOR a C;
  # a competência posterior não conta. Antes, regerar 202611 refazia a
  # remessa de 202612 (Y) sem as marcas de X: Y tomava o 12/11 e X saía do v2.
  it "Q49: X exportada em 202611 v1; 202612 gerada com Y; a regeração de 202611 mantém X no v2 e 202612 segue sem X" do
    x, y = overlapping_apacs!
    generate
    expect(procedures_of(ApacExport.find(json_body["id"]).bytes, number_of(x))).to eq([ [ "0305010107", "225125", 2 ] ])

    travel_to Time.zone.local(2026, 12, 10, 10, 0)
    record!(x, "0305010107", on: Date.new(2026, 12, 3))
    generate(competence: "202612")
    expect(procedures_of(ApacExport.find(json_body["id"]).bytes, number_of(y))).to eq([ [ "0305010107", "225125", 1 ] ])

    generate # 202611 de novo
    expect([ response.status, json_body["version"] ]).to eq([ 201, 2 ])
    november = ApacExport.find(json_body["id"]).bytes
    expect(procedures_of(november, number_of(x))).to eq([ [ "0305010107", "225125", 2 ] ])
    expect(records(november, "14", number_of(y))).to be_empty

    generate(competence: "202612")
    expect([ response.status, json_body["version"] ]).to eq([ 201, 2 ])
    december = ApacExport.find(json_body["id"]).bytes
    expect(records(december, "14", number_of(x))).to be_empty
    expect(procedures_of(december, number_of(y))).to eq([ [ "0305010107", "225125", 1 ] ])
  end

  # Q52 (substitui a janela da Q48 3): sem janela — a ligação gravada vale em
  # qualquer competência. Com validade de 4 competências (202611–202702), a
  # remessa de 202702 não repete X, levada em 202611.
  it "Q52: sem janela — validade 202611–202702, X de 202611 não volta em 202702" do
    stub_const("Regulation::ApacCatalog::VALIDITY_EXTRA_MONTHS", { "apac" => 3, "oci" => 1 }.freeze)
    x = hemodialysis!(performed: 2, quantity: 2)
    expect(x.current_authorization).to have_attributes(valid_from_competence: "202611", valid_until_competence: "202702")
    generate
    expect(records(ApacExport.find(json_body["id"]).bytes, "14", number_of(x)).size).to eq(1)

    travel_to Time.zone.local(2027, 2, 10, 10, 0)
    generate(competence: "202702")
    expect([ response.status, json_body ]).to eq([ 422, { "error" => "nothing_to_export", "skipped" => [] } ])
  end

  # Q52: o já contado é a ligação gravada (remessa × autorização × realizado)
  # da versão mais nova de cada OUTRA competência da unidade. A cadeia que o
  # replay de N competências não cobria (N = 1): W (nov–dez, qtd 1), X
  # (dez–jan, qtd 2), Y (jan–fev, qtd 1); p1 em 5/12, p2 em 3/1, p3 em 4/1.
  # Dezembro: W leva p1. Janeiro: X leva p2 e p3. Fevereiro: refazer só
  # janeiro (sem as marcas de W) dava p1 e p2 a X e soltava p3 para Y.
  it "Q52: cadeia W/X/Y — o p3 só em X; Y chega à última competência sem principal" do
    %w[202612 202701].each do |competence|
      fpo_line!(provider: own, code: "0305010107", financing: "faec", faec_program: "040017", amount_cents: 5_000_000, competence: competence)
    end
    w = authorized!(kind: "apac", code: "0305010107", quantity: 1)
    citizen = Citizen.find_by!(patient_id: w.patient_id)
    x = authorized!(kind: "apac", code: "0305010107", quantity: 2, month: Date.new(2026, 12, 1), citizen: citizen)
    y = authorized!(kind: "apac", code: "0305010107", quantity: 1, month: Date.new(2027, 1, 1), citizen: citizen)
    expect([ w, x, y ].map { |r| r.current_authorization.slice(:valid_from_competence, :valid_until_competence).values })
      .to eq([ %w[202611 202612], %w[202612 202701], %w[202701 202702] ])

    travel_to Time.zone.local(2026, 12, 10, 10, 0)
    record!(w, "0305010107", on: Date.new(2026, 12, 5))
    generate(competence: "202612")
    december = ApacExport.find(json_body["id"]).bytes
    expect(procedures_of(december, number_of(w))).to eq([ [ "0305010107", "225125", 1 ] ])
    expect(records(december, "14", number_of(x))).to be_empty

    travel_to Time.zone.local(2027, 1, 10, 10, 0)
    record!(x, "0305010107", on: Date.new(2027, 1, 3))
    p3 = record!(x, "0305010107", on: Date.new(2027, 1, 4))
    generate(competence: "202701")
    january = ApacExport.find(json_body["id"]).bytes
    expect(procedures_of(january, number_of(x))).to eq([ [ "0305010107", "225125", 2 ] ])
    expect(records(january, "14", number_of(y))).to be_empty

    travel_to Time.zone.local(2027, 2, 10, 10, 0)
    generate(competence: "202702")
    expect([ response.status, json_body ]).to eq([ 422, { "error" => "nothing_to_export", "skipped" => [
      { "authorization_id" => y.current_authorization.id, "reason" => "principal_not_performed" }
    ] }])
    expect(ApacExportLink.where(performed_procedure_id: p3.id).pluck(:regulation_authorization_id)).to eq([ x.current_authorization.id ])
  end

  # Q52 (muda a Q49): regerar 202611 depois de 202612 mantém o que 202611
  # tinha e não repete o que 202612 levou — mesmo que um realizado gravado
  # depois, com data de novembro, complete X em 202611 (a Q49, só pelas
  # anteriores, aceitava X nas duas).
  it "Q52: 202611 regerada depois de 202612 mantém A e não repete X, levada por 202612" do
    a = hemodialysis!(performed: 1, quantity: 1)
    x = hemodialysis!(performed: 1, quantity: 2)
    generate
    november = ApacExport.find(json_body["id"]).bytes
    expect(records(november, "14", number_of(a)).size).to eq(1)
    expect(records(november, "14", number_of(x))).to be_empty # 1 de 2: pendente

    travel_to Time.zone.local(2026, 12, 10, 10, 0)
    record!(x, "0305010107", on: Date.new(2026, 12, 3))
    generate(competence: "202612")
    expect(procedures_of(ApacExport.find(json_body["id"]).bytes, number_of(x))).to eq([ [ "0305010107", "225125", 2 ] ])

    record!(x, "0305010107", on: Date.new(2026, 11, 20)) # gravado em dezembro com data de novembro
    generate # 202611 v2
    expect([ response.status, json_body["version"], json_body["apacs"] ]).to eq([ 201, 2, 1 ])
    november = ApacExport.find(json_body["id"]).bytes
    expect(records(november, "14", number_of(a)).size).to eq(1)
    expect(records(november, "14", number_of(x))).to be_empty
  end

  # Q52: a ligação é o retrato do que a remessa contou; o cancelamento
  # posterior do realizado não a muda, e a APAC segue fora das outras.
  it "Q52: realizado cancelado depois da remessa não muda o que ela contou (as ligações ficam)" do
    x = hemodialysis!(performed: 2, quantity: 2)
    generate
    export = ApacExport.find(json_body["id"])
    links = ApacExportLink.where(apac_export_id: export.id).pluck(:regulation_authorization_id, :performed_procedure_id, :units)
    expect(links.map { |authorization_id, _, units| [ authorization_id, units ] })
      .to eq([ [ x.current_authorization.id, 1 ], [ x.current_authorization.id, 1 ] ])
    cancelled = PerformedProcedure.find(links.first[1])
    expect(Billing::Cancel.call(procedure: cancelled, reason: "Lançado em duplicidade", by: performer)).to be_ok
    expect(cancelled.reload.status).to eq("cancelled")
    expect(ApacExportLink.where(apac_export_id: export.id).pluck(:regulation_authorization_id, :performed_procedure_id, :units))
      .to match_array(links)

    travel_to Time.zone.local(2026, 12, 10, 10, 0)
    record!(x, "0305010107", on: Date.new(2026, 12, 3))
    generate(competence: "202612")
    expect([ response.status, json_body ]).to eq([ 422, { "error" => "nothing_to_export", "skipped" => [] } ])
  end

  it "Q52: as ligações só com ids e unidades; UPDATE e DELETE recusados" do
    x = hemodialysis!(performed: 1, quantity: 1)
    generate
    link = ApacExportLink.sole
    expect(link).to have_attributes(apac_export_id: json_body["id"], regulation_authorization_id: x.current_authorization.id, units: 1)
    expect(ApacExportLink.column_names).to match_array(%w[id apac_export_id regulation_authorization_id performed_procedure_id units])
    expect { ApplicationRecord.transaction(requires_new: true) { link.update_columns(units: 2) } }
      .to raise_error(ActiveRecord::StatementInvalid, /append-only/)
    expect { ApplicationRecord.transaction(requires_new: true) { link.delete } }
      .to raise_error(ActiveRecord::StatementInvalid, /append-only/)
    expect(link.reload.units).to eq(1)
  end

  # Q48 (2): a APAC única que chega à última competência da validade sem o
  # principal realizado vai a `skipped` (principal_not_performed) nessa
  # remessa. O secundário com instrumento BPA (procedures.yml bpa_instruments)
  # nunca foi segurado (oci_secondary_active é só da OCI): faturável no BPA
  # desde a gravação, entra nas linhas do BPA da competência.
  it "Q48 (2): principal não realizado até a última competência → skipped principal_not_performed; o secundário de BPA vai ao BPA" do
    procedures = [ { "sigtap_code" => "0305010107", "role" => "principal", "quantity" => 1 },
                   { "sigtap_code" => "0202010503", "role" => "secondary", "quantity" => 1 } ]
    request = authorized!(kind: "apac", code: "0305010107", procedures: procedures)
    exam = record!(request, "0202010503", cbo: "221205")
    other = hemodialysis!(performed: 0, quantity: 1)
    expect(exam.regulation_authorization_id).to eq(request.current_authorization.id)
    expect(exam).to have_attributes(instrument: "bpa_c", billable: true, blocking_reasons: [])

    generate # 202611 não é a última: pendente, fora do arquivo e fora de skipped
    expect([ response.status, json_body ]).to eq([ 422, { "error" => "nothing_to_export", "skipped" => [] } ])

    travel_to Time.zone.local(2026, 12, 10, 10, 0)
    generate(competence: "202612")
    expect(response).to have_http_status(:unprocessable_entity)
    expect(json_body).to match("error" => "nothing_to_export", "skipped" => match_array([
      { "authorization_id" => request.current_authorization.id, "reason" => "principal_not_performed" },
      { "authorization_id" => other.reload.current_authorization.id, "reason" => "principal_not_performed" }
    ]))

    record!(other, "0305010107", on: Date.new(2026, 12, 3))
    generate(competence: "202612")
    expect([ response.status, json_body["apacs"], json_body["skipped"].map { |s| s["reason"] } ]).to eq([ 201, 1, %w[principal_not_performed] ])

    expect(exam.reload).to have_attributes(billable: true, blocking_reasons: [], billing_export_id: nil)
    built = Billing::Lines.build(period: exam.billing_period, establishment: Billing::Establishment.for_unit(unit), procedures: [ exam ],
                                 settings: BillingSetting.current)
    expect(built.lines_bpa_c).to eq(1)
    expect(built.bytes.split("\r\n").last[0, 2] + built.bytes.split("\r\n").last[26, 10]).to eq("020202010503")
  end

  # Ruling do controlador (Q41): a remessa conta pela simulação de vagas do
  # OciBlock, não pela ligação. B (dez–jan) pedida ANTES de A (nov–dez), mesmo
  # paciente, qtd 1 da consulta: a consulta de 5/12 liga a B (a mais antiga)
  # mas ocupa a vaga de A (a validade que termina antes) — vai na APAC de A.
  it "Q41: a consulta ligada à OCI B, mas na vaga da OCI A, entra na APAC de A" do
    second_request = laudo_request!(kind: "oci", code: "0901010014")
    offer = offer!(provider: own, target_type: "procedure", target_code: "0901010014", month: Date.new(2026, 12, 1), quantity: 10)
    fpo_line!(provider: own, code: "0901010014", financing: "faec", faec_program: "040086", amount_cents: 5_000_000, competence: "202612")
    expect(CareRegulation::Authorize.call(request: second_request, offer_id: offer.id, version: second_request.version, by: regulator,
                                          apac: true)).to be_ok
    travel_to(now + 1.minute)
    first_oci = authorized!(kind: "oci", code: "0901010014", citizen: Citizen.find_by!(patient_id: second_request.patient_id))
    record!(first_oci, "0204030030")
    travel_to Time.zone.local(2026, 12, 10, 10, 0)
    consultation = record!(first_oci, "0301010072", on: Date.new(2026, 12, 5))
    expect(consultation.regulation_authorization_id).to eq(second_request.reload.current_authorization.id)
    first_oci.requested_procedures.find_by!(sigtap_code: "0301010072")
             .update_columns(performed_at: Date.new(2026, 12, 5), performed_source: "manual", performed_by_user_id: regulator.id)
    close!(first_oci)

    generate(competence: "202612")
    bytes = ApacExport.find(json_body["id"]).bytes
    expect(procedures_of(bytes, number_of(first_oci)))
      .to contain_exactly([ "0901010014", "225125", 1 ], [ "0204030030", "225125", 1 ], [ "0301010072", "225125", 1 ])
  end

  # Q45: só a unidade executante ocupa vaga; o secundário feito em outra
  # unidade própria vai ao BPA-I dela e fica fora da APAC.
  it "Q45: secundário realizado em outra unidade própria → faturável no BPA-I e fora da APAC" do
    request = authorized!(kind: "oci", code: "0901010014")
    other = create_unit("Outra #{SecureRandom.hex(3)}", kind: "other", cnes: regulation_cnes)
    own_provider!(other)
    exam = record!(request, "0204030030", at: other)
    expect(exam).to have_attributes(billable: true, blocking_reasons: [])
    record!(request, "0301010072")
    request.requested_procedures.find_by!(sigtap_code: "0204030030")
           .update_columns(performed_at: Date.new(2026, 11, 12), performed_source: "manual", performed_by_user_id: regulator.id)
    close!(request)
    expect(exam.reload).to have_attributes(billable: true, blocking_reasons: [])
    generate
    bytes = ApacExport.find(json_body["id"]).bytes
    expect(procedures_of(bytes, number_of(request))).to contain_exactly([ "0901010014", "225125", 1 ], [ "0301010072", "225125", 1 ])
  end

  # Onda final (item 8): o que a APAC conta só vira `used` quando ela ENTRA no
  # arquivo. X (pedida antes, número menor) toma os dois realizados e sai por
  # missing_cid; Y, do mesmo paciente e código, conta os dois e entra.
  it "APAC recusada (skipped) não segura unidades para a APAC seguinte da mesma remessa" do
    x = authorized!(kind: "apac", code: "0305010107", quantity: 2)
    travel_to(now + 1.minute)
    y = authorized!(kind: "apac", code: "0305010107", quantity: 2, citizen: Citizen.find_by!(patient_id: x.patient_id))
    expect(number_of(x) < number_of(y)).to be(true)
    2.times { |i| record!(x, "0305010107", on: Date.new(2026, 11, 12 + i)) }
    x.laudo.update_columns(cid_principal: "I1099") # fora do formato do apa_cidpri
    generate
    expect(response).to have_http_status(:created)
    expect(json_body["skipped"]).to eq([ { "authorization_id" => x.current_authorization.id, "reason" => "missing_cid" } ])
    bytes = ApacExport.find(json_body["id"]).bytes
    expect(records(bytes, "14", number_of(x))).to be_empty
    expect(procedures_of(bytes, number_of(y))).to eq([ [ "0305010107", "225125", 2 ] ])
  end

  # Q46 (fix round 1): a APAC que não pode ser escrita sai do arquivo e vai a
  # `skipped` — nunca 500, sem dado pessoal.
  it "Q46: OCI só com secundários marcados à mão, paciente sem CEP e sem CNS → skipped; nenhuma escrita → nothing_to_export" do
    manual = authorized!(kind: "oci", code: "0901010014")
    manual.requested_procedures.secondary.each do |row|
      row.update_columns(performed_at: Date.new(2026, 11, 9), performed_source: "manual", performed_by_user_id: regulator.id)
    end
    close!(manual)
    no_zip = hemodialysis!(performed: 1, quantity: 1)
    no_zip.patient.update_columns(address_zip: nil)
    no_cns = hemodialysis!(performed: 1, quantity: 1)
    no_cns.patient.update_columns(cns: nil)
    generate
    expect(response).to have_http_status(:unprocessable_entity)
    expect(json_body).to match("error" => "nothing_to_export", "skipped" => match_array([
      { "authorization_id" => manual.current_authorization.id, "reason" => "oci_without_secondary" },
      { "authorization_id" => no_zip.reload.current_authorization.id, "reason" => "missing_demographics" },
      { "authorization_id" => no_cns.reload.current_authorization.id, "reason" => "missing_patient_cns" }
    ]))
    expect(ApacExport.count).to eq(0)

    good = hemodialysis!(performed: 1, quantity: 1)
    generate
    expect([ response.status, json_body["apacs"], json_body["skipped"].size ]).to eq([ 201, 1, 3 ])
    expect(records(ApacExport.find(json_body["id"]).bytes, "14", number_of(good)).size).to eq(1)
    expect(response.body).not_to include(no_cns.patient.full_name)
  end

  it "OCI com dois secundários: valor zerado (a remessa vale só o principal); o motivo 1.2 vira 12" do
    oci = concluded_oci!(exit_reason: "1.2")
    generate
    expect(json_body["amount_cents"]).to eq(22_245)
    bytes = ApacExport.find(json_body["id"]).bytes
    expect(records(bytes, "14", number_of(oci)).sole[226, 2]).to eq("12")
    expect(procedures_of(bytes, number_of(oci)).map(&:first)).to contain_exactly("0901010014", "0204030030", "0301010072")
  end

  # Ruling do controlador: o secundário de APAC faturado no BPA não vai à APAC (sem cobrança dupla).
  it "secundário de APAC que vai ao BPA fica fora" do
    procedures = [ { "sigtap_code" => "0305010107", "role" => "principal", "quantity" => 1 },
                   { "sigtap_code" => "0202010503", "role" => "secondary", "quantity" => 1 } ]
    request = authorized!(kind: "apac", code: "0305010107", procedures: procedures)
    record!(request, "0305010107")
    exam = record!(request, "0202010503")
    expect(exam.instrument).not_to eq("not_bpa")
    expect(exam.blocking_reasons).not_to include("oci_secondary_active")
    generate
    bytes = ApacExport.find(json_body["id"]).bytes
    expect(procedures_of(bytes, number_of(request)).map(&:first)).to eq([ "0305010107" ])
  end

  # A-c6: os valores na release da competência da remessa, com fallback para a anterior.
  it "só a release do mês anterior → usa a anterior (competência 202612 com a SIGTAP 202611)" do
    request = hemodialysis!(performed: 0)
    travel_to Time.zone.local(2026, 12, 10, 10, 0)
    record!(request, "0305010107", on: Date.new(2026, 12, 3))
    expect(TerminologyRelease.active.where(kind: "sigtap", version: "202612")).to be_empty
    generate(competence: "202612")
    expect([ response.status, json_body["amount_cents"] ]).to eq([ 201, 25_157 ])
  end

  it "cidade sem IBGE ou sem a configuração do faturamento → 409 settings_missing (Q36), nada gravado" do
    concluded_oci!
    city_profile!.update!(ibge_code: nil)
    generate
    expect([ response.status, json_body ]).to eq([ 409, { "error" => "settings_missing" } ])
    city_profile!.update!(ibge_code: "4106902")
    BillingSetting.delete_all
    generate
    expect([ response.status, json_body ]).to eq([ 409, { "error" => "settings_missing" } ])
    expect(ApacExport.count).to eq(0)
  end

  it "competência, unidade e chave inválidas → 422 com o path; sem step-up → 401" do
    stepped_up!(admin)
    [ [ { health_unit_id: unit.id, competence: "202613" }, "competence" ], [ { health_unit_id: "x", competence: "202611" }, "health_unit_id" ],
      [ { health_unit_id: unit.id, competence: "202611", file: "x" }, "file" ] ].each do |payload, field|
      json_post path, payload
      expect([ response.status, json_body ]).to eq([ 422, { "error" => "invalid_request", "path" => field } ]), field
    end
    get path, params: { competence: "2026-11" }
    expect([ response.status, json_body ]).to eq([ 422, { "error" => "invalid_request", "path" => "competence" } ])
    get path, params: { other: "1" }
    expect(json_body).to eq("error" => "invalid_request", "path" => "other")

    sign_in_as(billing_clerk!)
    json_post path, { health_unit_id: unit.id, competence: "202611" }
    expect([ response.status, json_body ]).to eq([ 401, { "error" => "mfa_required" } ])
  end

  it "regulador → 403 missing_role; interruptor desligado → 403 feature_disabled; arquivo desconhecido → 404" do
    stepped_up!(regulator)
    json_post path, { health_unit_id: unit.id, competence: "202611" }
    expect([ response.status, json_body ]).to eq([ 403, { "error" => "missing_role" } ])
    get path
    expect(response).to have_http_status(:forbidden)

    sign_in_as(admin)
    get "#{path}/#{SecureRandom.uuid}/file"
    expect(response).to have_http_status(:not_found)
    Platform::Features.set!(city: city, key: Regulation::ApacGate::KEY, enabled: false, maintainer: ledi_maintainer!)
    CityCatalog.reset_cache!
    get path
    expect([ response.status, json_body ]).to eq([ 403, { "error" => "feature_disabled", "feature" => "care_regulation_apac" } ])
  end
end
