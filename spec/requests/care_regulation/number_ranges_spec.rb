require "rails_helper"

# Módulo 26b, Task 6 (contrato §4; Q8, Q10; Valor 11): as faixas de numeração
# da SES. Só municipal_admin; POST e PATCH com step-up; o PATCH só troca
# `active`; duas faixas do mesmo tipo, dígito e ano não se sobrepõem (EXCLUDE no
# banco → 409 number_range_overlap). É a primeira rota só do laudo: o
# interruptor care_regulation_apac desligado → 403 feature_disabled.
RSpec.describe "Regulação — faixas de numeração", type: :request do
  let!(:city) { apac_city! }
  let(:admin) { regulation_admin! }
  let(:regulator) { care_regulator! }
  let(:path) { "/regulation/admin/number_ranges" }
  let(:body) { { kind: "apac", fifth_digit: "7", year: 2026, first_number: 1, last_number: 3 } }

  before { city_profile!.update!(ibge_code: "4106902") }

  def create_range(payload = body)
    json_post path, payload
    json_body
  end

  describe "POST" do
    it "admin cria com step-up: 201, next_number = first_number e os números inteiros com o DV" do
      stepped_up!(admin)
      json_post path, body
      expect(response).to have_http_status(:created)
      expect(json_body).to eq(
        "id" => json_body["id"], "kind" => "apac", "fifth_digit" => "7", "year" => 2026, "first_number" => 1,
        "last_number" => 3, "next_number" => 1, "first_authorization_number" => "4126700000016",
        "last_authorization_number" => "4126700000038", "next_authorization_number" => "4126700000016",
        "remaining" => 3, "active" => true
      )
      range = AuthorizationNumberRange.find(json_body["id"])
      expect([ range.created_by_user_id, range.next_number ]).to eq([ admin.id, 1 ])
    end

    it "sem step-up → 401 mfa_required (POST e PATCH)" do
      sign_in_as(admin)
      json_post path, body
      expect([ response.status, json_body ]).to eq([ 401, { "error" => "mfa_required" } ])
      range = AuthorizationNumberRange.create!(kind: "apac", fifth_digit: "2", year: 2026, first_number: 1, last_number: 9,
                                               next_number: 1, created_by_user: admin)
      json_patch "#{path}/#{range.id}", { active: false }
      expect([ response.status, json_body ]).to eq([ 401, { "error" => "mfa_required" } ])
      expect(AuthorizationNumberRange.count).to eq(1)
    end

    it "sobreposição → 409 number_range_overlap; outro dígito, outro ano ou faixa contígua passam" do
      stepped_up!(admin)
      create_range(body.merge(first_number: 10, last_number: 20))
      json_post path, body.merge(first_number: 20, last_number: 30)
      expect([ response.status, json_body ]).to eq([ 409, { "error" => "number_range_overlap" } ])
      json_post path, body.merge(first_number: 1, last_number: 100)
      expect([ response.status, json_body ]).to eq([ 409, { "error" => "number_range_overlap" } ])
      [ body.merge(first_number: 21, last_number: 30), body.merge(first_number: 10, last_number: 20, fifth_digit: "2"),
        body.merge(first_number: 10, last_number: 20, year: 2027) ].each do |ok|
        json_post path, ok
        expect(response).to have_http_status(:created)
      end
      expect(AuthorizationNumberRange.count).to eq(4)
    end

    it "campo inválido → 422 invalid_request com o path" do
      stepped_up!(admin)
      [
        [ body.merge(kind: "oci"), "kind" ], [ body.except(:kind), "kind" ],
        [ body.merge(fifth_digit: "1"), "fifth_digit" ], [ body.merge(fifth_digit: 7), "fifth_digit" ],
        [ body.merge(kind: "aih", fifth_digit: "7"), "fifth_digit" ],
        [ body.merge(year: 1999), "year" ], [ body.merge(year: "2026"), "year" ],
        [ body.merge(first_number: 0), "first_number" ], [ body.merge(first_number: 1.5), "first_number" ],
        [ body.merge(last_number: 10_000_000), "last_number" ], [ body.merge(first_number: 5, last_number: 4), "last_number" ],
        [ body.merge(next_number: 2), "next_number" ], [ body.merge(active: false), "active" ]
      ].each do |payload, field|
        json_post path, payload
        expect([ response.status, json_body ]).to eq([ 422, { "error" => "invalid_request", "path" => field } ])
      end
      expect(AuthorizationNumberRange.count).to eq(0)
    end
  end

  describe "GET" do
    it "lista no envelope { items }, por tipo, ano, dígito e first_number; remaining acompanha o next_number" do
      stepped_up!(admin)
      create_range(body.merge(kind: "aih", fifth_digit: "1"))
      create_range(body.merge(first_number: 100, last_number: 199))
      create_range(body)
      Regulation::AuthorizationNumber.next!(kind: "apac", fifth_digit: "7", today: Date.new(2026, 5, 1))
      get path
      expect(response).to have_http_status(:ok)
      items = json_body.fetch("items")
      expect(items.map { |i| [ i["kind"], i["fifth_digit"], i["first_number"], i["next_number"], i["remaining"] ] }).to eq(
        [ [ "aih", "1", 1, 1, 3 ], [ "apac", "7", 1, 2, 2 ], [ "apac", "7", 100, 100, 100 ] ]
      )
      expect(items[1]["next_authorization_number"]).to eq("4126700000027")
    end

    it "faixa esgotada: remaining 0 e next_authorization_number nulo" do
      stepped_up!(admin)
      create_range(body.merge(first_number: 9_999_999, last_number: 9_999_999))
      Regulation::AuthorizationNumber.next!(kind: "apac", fifth_digit: "7", today: Date.new(2026, 5, 1))
      get path
      expect(json_body.fetch("items").first).to include("next_number" => 10_000_000, "remaining" => 0,
                                                         "next_authorization_number" => nil)
    end
  end

  describe "PATCH" do
    let!(:range) do
      AuthorizationNumberRange.create!(kind: "apac", fifth_digit: "7", year: 2026, first_number: 1, last_number: 3,
                                       next_number: 1, created_by_user: admin)
    end

    it "PATCH só active: desativa e reativa" do
      stepped_up!(admin)
      json_patch "#{path}/#{range.id}", { active: false }
      expect([ response.status, json_body["active"], range.reload.active ]).to eq([ 200, false, false ])
      json_patch "#{path}/#{range.id}", { active: true }
      expect([ response.status, json_body["active"] ]).to eq([ 200, true ])
    end

    it "outro campo → 422 path; active não booleano ou ausente → 422 path active" do
      stepped_up!(admin)
      [ [ { active: false, last_number: 9 }, "last_number" ], [ { first_number: 2 }, "first_number" ],
        [ { active: "false" }, "active" ], [ {}, "active" ] ].each do |payload, field|
        json_patch "#{path}/#{range.id}", payload
        expect([ response.status, json_body ]).to eq([ 422, { "error" => "invalid_request", "path" => field } ])
      end
      expect([ range.reload.active, range.last_number, range.first_number ]).to eq([ true, 3, 1 ])
    end

    it "id inexistente ou malformado → 404" do
      stepped_up!(admin)
      json_patch "#{path}/#{SecureRandom.uuid}", { active: false }
      expect(response).to have_http_status(:not_found)
      json_patch "#{path}/nao-e-uuid", { active: false }
      expect(response).to have_http_status(:not_found)
    end
  end

  it "regulador → 403 missing_role (GET, POST e PATCH); sem sessão → 401" do
    get path
    expect(response).to have_http_status(:unauthorized)
    stepped_up!(regulator)
    get path
    expect([ response.status, json_body ]).to eq([ 403, { "error" => "missing_role" } ])
    json_post path, body
    expect([ response.status, json_body ]).to eq([ 403, { "error" => "missing_role" } ])
    json_patch "#{path}/#{SecureRandom.uuid}", { active: false }
    expect([ response.status, json_body ]).to eq([ 403, { "error" => "missing_role" } ])
  end

  it "interruptor desligado → 403 feature_disabled care_regulation_apac; o 26a desligado aponta care_regulation" do
    Platform::Features.set!(city: city, key: Regulation::ApacGate::KEY, enabled: false, maintainer: ledi_maintainer!)
    stepped_up!(admin)
    get path
    expect([ response.status, json_body ]).to eq([ 403, { "error" => "feature_disabled", "feature" => "care_regulation_apac" } ])
    json_post path, body
    expect([ response.status, json_body ]).to eq([ 403, { "error" => "feature_disabled", "feature" => "care_regulation_apac" } ])
    expect(AuthorizationNumberRange.count).to eq(0)
    Platform::Features.set!(city: city, key: "care_regulation", enabled: false, maintainer: ledi_maintainer!)
    get path
    expect([ response.status, json_body ]).to eq([ 403, { "error" => "feature_disabled", "feature" => "care_regulation" } ])
  end
end
