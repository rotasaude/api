require "rails_helper"

# Módulo 26a (ADR 0044; contrato §13 G3): GET /regulation/targets.
RSpec.describe "Regulação — alvos", type: :request do
  include ActiveSupport::Testing::TimeHelpers

  let!(:city) { regulation_city! }
  let(:unit) { create_unit("UBS Alvos") }
  let(:doctor) { doctor!(unit) }

  it "o profissional lista as especialidades por nome, com nurse_allowed" do
    CareRegulation::NurseItems.add(target_type: "specialty", target_code: "225250", by: regulation_admin!)
    sign_in_as(doctor)
    get "/regulation/targets", params: { type: "specialty" }
    expect(response).to have_http_status(:ok)
    targets = json_body.fetch("targets")
    expect(targets.size).to eq(CareRegulation::Targets.specialties.size)
    expect(targets.first.keys).to eq(%w[type code name group nurse_allowed])
    expect(targets.map { |t| t["name"] }).to eq(targets.map { |t| t["name"] }.sort_by { |n| I18n.transliterate(n).downcase })
    cardio = targets.find { |t| t["code"] == "225120" }
    expect(cardio).to eq("type" => "specialty", "code" => "225120", "name" => "Cardiologia", "group" => "medical", "nurse_allowed" => false)
    expect(targets.find { |t| t["code"] == "225250" }["nurse_allowed"]).to be(true)
    expect(targets.find { |t| t["code"] == "223212" }).to include("name" => "Endodontia", "group" => "dental")
  end

  it "q filtra a especialidade; limit corta" do
    sign_in_as(doctor)
    get "/regulation/targets", params: { type: "specialty", q: "cardio" }
    expect(json_body["targets"].map { |t| t["code"] }).to include("225120")
    expect(json_body["targets"].size).to be < 5
    get "/regulation/targets", params: { type: "specialty", limit: "3" }
    expect(json_body["targets"].size).to eq(3)
  end

  it "procedimento: busca por nome, só regulável, com o nome da SIGTAP" do
    sign_in_as(doctor)
    get "/regulation/targets", params: { type: "procedure", q: "esofago" }
    expect(response).to have_http_status(:ok)
    expect(json_body["targets"]).to eq([ { "type" => "procedure", "code" => "0209010037", "name" => "ESOFAGOGASTRODUODENOSCOPIA",
                                           "group" => "procedure", "nurse_allowed" => false } ])
    get "/regulation/targets", params: { type: "procedure", q: "hemodialise" }
    expect(json_body["targets"]).to eq([])
  end

  it "procedimento com q de 2 letras ou sem q → 422 invalid_query" do
    sign_in_as(doctor)
    get "/regulation/targets", params: { type: "procedure", q: "es" }
    expect([ response.status, json_body ]).to eq([ 422, { "error" => "invalid_query" } ])
    get "/regulation/targets", params: { type: "procedure" }
    expect([ response.status, json_body ]).to eq([ 422, { "error" => "invalid_query" } ])
    get "/regulation/targets", params: { type: "procedure", q: "  e " }
    expect(json_body).to eq("error" => "invalid_query")
  end

  it "tipo ausente ou desconhecido → 422 invalid_request (path type); limit ruim → 422 invalid_limit" do
    sign_in_as(doctor)
    get "/regulation/targets"
    expect([ response.status, json_body ]).to eq([ 422, { "error" => "invalid_request", "path" => "type" } ])
    get "/regulation/targets", params: { type: "exam" }
    expect(json_body).to eq("error" => "invalid_request", "path" => "type")
    %w[0 101 abc -1].each do |limit|
      get "/regulation/targets", params: { type: "specialty", limit: limit }
      expect([ response.status, json_body ]).to eq([ 422, { "error" => "invalid_limit" } ])
    end
    get "/regulation/targets", params: { type: "specialty", q: [ "a" ] }
    expect([ response.status, json_body ]).to eq([ 422, { "error" => "invalid_request", "path" => "q" } ])
  end

  it "procedimento: 20 por padrão e no máximo; de 21 a 100 → 422 invalid_limit; a especialidade segue até 100" do
    travel_to(Time.zone.local(2099, 1, 15, 12)) do
      regulation_bulk_sigtap!("209901", count: 25)
      sign_in_as(doctor)
      get "/regulation/targets", params: { type: "procedure", q: "regulavel de teste" }
      expect(response).to have_http_status(:ok)
      expect(json_body["targets"].size).to eq(20)
      get "/regulation/targets", params: { type: "procedure", q: "regulavel de teste", limit: "20" }
      expect(json_body["targets"].size).to eq(20)
      get "/regulation/targets", params: { type: "procedure", q: "regulavel de teste", limit: "4" }
      expect(json_body["targets"].size).to eq(4)
      %w[21 100].each do |limit|
        get "/regulation/targets", params: { type: "procedure", q: "regulavel de teste", limit: limit }
        expect([ response.status, json_body ]).to eq([ 422, { "error" => "invalid_limit" } ])
      end
      get "/regulation/targets", params: { type: "specialty", limit: "100" }
      expect(response).to have_http_status(:ok)
    end
  end

  it "regulador e administrador também leem" do
    [ care_regulator!, regulation_admin! ].each do |user|
      sign_in_as(user)
      get "/regulation/targets", params: { type: "specialty", q: "cardio" }
      expect(response).to have_http_status(:ok)
    end
  end

  it "papel sem acesso → 403 missing_role; sem sessão → 401" do
    get "/regulation/targets", params: { type: "specialty" }
    expect(response).to have_http_status(:unauthorized)
    sign_in_as(staff_with("viewer-#{SecureRandom.hex(2)}@cidade.gov.br", "viewer"))
    get "/regulation/targets", params: { type: "specialty" }
    expect([ response.status, json_body ]).to eq([ 403, { "error" => "missing_role" } ])
  end

  it "interruptor desligado → 403 feature_disabled" do
    Platform::Features.set!(city: city, key: "care_regulation", enabled: false, maintainer: ledi_maintainer!)
    sign_in_as(doctor)
    get "/regulation/targets", params: { type: "specialty" }
    expect([ response.status, json_body ]).to eq([ 403, { "error" => "feature_disabled", "feature" => "care_regulation" } ])
  end

  it "regulação ligada e prontuário desligado → 403 feature_disabled apontando clinical_record" do
    Platform::Features.set!(city: city, key: "clinical_record", enabled: false, maintainer: ledi_maintainer!)
    sign_in_as(doctor)
    get "/regulation/targets", params: { type: "specialty" }
    expect([ response.status, json_body ]).to eq([ 403, { "error" => "feature_disabled", "feature" => "clinical_record" } ])
  end
end

# Módulo 26b, Task 4 (Valor 5, Q6; pré-voo B4, Q24, Q28): `kind` na busca e os
# secundários compatíveis. O parâmetro da busca segue `q`; `kind` é chave a mais.
RSpec.describe "Regulação — alvos por laudo (26b)", type: :request do
  include ActiveSupport::Testing::TimeHelpers

  let!(:city) { apac_city! }
  let(:doctor) { doctor!(create_unit("UBS Alvos por laudo")) }

  def switch!(enabled) = Platform::Features.set!(city: city, key: Regulation::ApacGate::KEY, enabled: enabled, maintainer: ledi_maintainer!)

  describe "GET /regulation/targets?kind=" do
    it "`kind=oci` com o interruptor ligado lista a OCI com `authorization_kind: \"oci\"`; desligado → []" do
      sign_in_as(doctor)
      get "/regulation/targets", params: { type: "procedure", q: "0901", kind: "oci" }
      expect(response).to have_http_status(:ok)
      expect(json_body["targets"]).to eq([ { "type" => "procedure", "code" => "0901010014", "name" => "OCI AVALIACAO DIAGNOSTICA INICIAL DE CANCER DE MAMA",
                                             "group" => "procedure", "nurse_allowed" => false, "authorization_kind" => "oci" } ])

      switch!(false)
      get "/regulation/targets", params: { type: "procedure", q: "0901", kind: "oci" }
      expect([ response.status, json_body ]).to eq([ 200, { "targets" => [] } ])
    end

    it "`kind=apac` e `kind=aih` listam os do caminho; `kind=bpa` traz o authorization_kind bpa; sem kind, o 26a" do
      sign_in_as(doctor)
      get "/regulation/targets", params: { type: "procedure", q: "hemodialise", kind: "apac" }
      expect(json_body["targets"].map { |t| [ t["code"], t["authorization_kind"] ] }).to eq([ %w[0305010107 apac] ])
      get "/regulation/targets", params: { type: "procedure", q: "colecistectomia", kind: "aih" }
      expect(json_body["targets"].map { |t| [ t["code"], t["authorization_kind"] ] }).to eq([ %w[0407030026 aih] ])
      get "/regulation/targets", params: { type: "procedure", q: "esofago", kind: "bpa" }
      expect(json_body["targets"].map { |t| [ t["code"], t["authorization_kind"] ] }).to eq([ %w[0209010037 bpa] ])
      get "/regulation/targets", params: { type: "procedure", q: "esofago" }
      expect(json_body["targets"].first.keys).to eq(%w[type code name group nurse_allowed])

      switch!(false)
      get "/regulation/targets", params: { type: "procedure", q: "esofago", kind: "bpa" }
      expect(json_body["targets"].map { |t| t["code"] }).to eq(%w[0209010037])
    end

    it "`kind=xyz` → 422 invalid_request path kind; kind em lista também" do
      sign_in_as(doctor)
      get "/regulation/targets", params: { type: "procedure", q: "0901", kind: "xyz" }
      expect([ response.status, json_body ]).to eq([ 422, { "error" => "invalid_request", "path" => "kind" } ])
      get "/regulation/targets", params: { type: "procedure", q: "0901", kind: [ "oci" ] }
      expect([ response.status, json_body ]).to eq([ 422, { "error" => "invalid_request", "path" => "kind" } ])
    end

    it "laudo na especialidade → []" do
      sign_in_as(doctor)
      get "/regulation/targets", params: { type: "specialty", q: "cardio", kind: "apac" }
      expect([ response.status, json_body ]).to eq([ 200, { "targets" => [] } ])
    end
  end

  describe "GET /regulation/targets/compatible" do
    it "principal da OCI → os secundários compatíveis, no formato da busca" do
      sign_in_as(doctor)
      get "/regulation/targets/compatible", params: { principal: "0901010014", limit: "20" }
      expect(response).to have_http_status(:ok)
      targets = json_body.fetch("targets")
      expect(targets.map { |t| t["code"] }).to eq(%w[0301010072 0204030030 0301010307 0205020097])
      expect(targets.first).to eq("type" => "procedure", "code" => "0301010072", "name" => "CONSULTA MEDICA EM ATENCAO ESPECIALIZADA",
                                  "group" => "procedure", "nurse_allowed" => false)
      get "/regulation/targets/compatible", params: { principal: "0901010014", limit: "2" }
      expect(json_body["targets"].size).to eq(2)
    end

    it "principal fora do grupo 09 (APAC/AIH) → só os de tipo 1" do
      travel_to(Time.zone.local(2098, 3, 15, 12)) do
        apac_release!("209803", procedures: {
          "0409050083" => [ "POSTECTOMIA", %w[03 06] ], "0204030030" => [ "MAMOGRAFIA", %w[02 07] ],
          "0205020097" => [ "ULTRASSONOGRAFIA MAMARIA BILATERAL", %w[02 07] ]
        }, compatibilities: [ %w[0409050083 06 0204030030 07 1], %w[0409050083 06 0205020097 07 5] ])
        sign_in_as(doctor)
        get "/regulation/targets/compatible", params: { principal: "0409050083" }
        expect([ response.status, json_body["targets"].map { |t| t["code"] } ]).to eq([ 200, %w[0204030030] ])
      end
    end

    it "código inexistente ou ausente → 422 invalid_request path principal" do
      sign_in_as(doctor)
      [ { principal: "0301019999" }, {}, { principal: [ "0901010014" ] } ].each do |params|
        get "/regulation/targets/compatible", params: params
        expect([ response.status, json_body ]).to eq([ 422, { "error" => "invalid_request", "path" => "principal" } ])
      end
    end

    it "`q` filtra pelo código (prefixo) e pelo nome dobrado (Q33)" do
      sign_in_as(doctor)
      get "/regulation/targets/compatible", params: { principal: "0901010014", q: "0301" }
      expect(json_body["targets"].map { |t| t["code"] }).to eq(%w[0301010072 0301010307])
      get "/regulation/targets/compatible", params: { principal: "0901010014", q: "mamaria" }
      expect(json_body["targets"].map { |t| t["code"] }).to eq(%w[0205020097])
      get "/regulation/targets/compatible", params: { principal: "0901010014", q: "Consulta médica" }
      expect(json_body["targets"].map { |t| t["code"] }).to eq(%w[0301010072 0301010307])
      get "/regulation/targets/compatible", params: { principal: "0901010014", q: [ "x" ] }
      expect([ response.status, json_body ]).to eq([ 422, { "error" => "invalid_request", "path" => "q" } ])
    end

    it "`limit` até 50, padrão 20; 51, 0, negativo ou não numérico → 422 invalid_request path limit (Q33)" do
      travel_to(Time.zone.local(2098, 4, 15, 12)) do
        secondaries = (1..30).to_h { |i| [ format("02040399%02d", i), [ format("SECUNDARIO DE TESTE %02d", i), %w[02 07] ] ] }
        apac_release!("209804", procedures: { "0901010014" => [ "OCI DE TESTE", %w[06] ] }.merge(secondaries),
                                compatibilities: secondaries.keys.map { |code| [ "0901010014", "06", code, "07", "1" ] })
        sign_in_as(doctor)
        get "/regulation/targets/compatible", params: { principal: "0901010014" }
        expect([ response.status, json_body["targets"].size ]).to eq([ 200, 20 ])
        get "/regulation/targets/compatible", params: { principal: "0901010014", limit: "50" }
        expect(json_body["targets"].size).to eq(30)
        get "/regulation/targets/compatible", params: { principal: "0901010014", limit: "25" }
        expect(json_body["targets"].size).to eq(25)
        %w[51 0 -1 abc].each do |limit|
          get "/regulation/targets/compatible", params: { principal: "0901010014", limit: limit }
          expect([ response.status, json_body ]).to eq([ 422, { "error" => "invalid_request", "path" => "limit" } ]), limit
        end
      end
    end

    it "interruptor desligado → []; mesmo acesso da busca (papel, sessão, care_regulation)" do
      switch!(false)
      sign_in_as(doctor)
      get "/regulation/targets/compatible", params: { principal: "0901010014" }
      expect([ response.status, json_body ]).to eq([ 200, { "targets" => [] } ])

      sign_in_as(staff_with("viewer-#{SecureRandom.hex(2)}@cidade.gov.br", "viewer"))
      get "/regulation/targets/compatible", params: { principal: "0901010014" }
      expect([ response.status, json_body ]).to eq([ 403, { "error" => "missing_role" } ])

      Platform::Features.set!(city: city, key: "care_regulation", enabled: false, maintainer: ledi_maintainer!)
      sign_in_as(care_regulator!)
      get "/regulation/targets/compatible", params: { principal: "0901010014" }
      expect([ response.status, json_body ]).to eq([ 403, { "error" => "feature_disabled", "feature" => "care_regulation" } ])
    end

    it "sem sessão → 401" do
      get "/regulation/targets/compatible", params: { principal: "0901010014" }
      expect(response).to have_http_status(:unauthorized)
    end
  end
end
