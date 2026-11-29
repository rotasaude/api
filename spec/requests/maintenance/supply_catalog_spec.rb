require "rails_helper"

# Módulo 27 (Q16): o maintenance lê o catálogo de materiais (supplyCatalog) e
# aciona a carga (importSupplyCatalog, sem TOTP). Sessão humana só.
RSpec.describe "Maintenance: catálogo de insumos", type: :request do
  let(:frontend) { "https://maintenance.rotasaude.app" }
  let(:password) { "s3nha-forte-1" }
  let!(:maintainer) do
    Maintainer.create!(email_address: "sup-#{SecureRandom.hex(3)}@rotasaude.app", password: password,
                       otp_secret: ROTP::Base32.random, otp_enabled_at: Time.current)
  end

  def browser = { "Origin" => frontend, "X-Rota-Maintenance" => "1" }
  def json = JSON.parse(response.body)
  def gql!(query) = post("/graphql", params: { query: query, variables: "{}" }, headers: browser)

  before do
    host! "maintenance-api.rotasaude.app"
    allow(ENV).to receive(:[]).and_call_original
    allow(ENV).to receive(:[]).with(MaintenanceApi::ORIGIN).and_return(frontend)
    allow(Medications::Catmat::Client).to receive(:new).and_wrap_original { |m, **kw| m.call(**kw, sleeper: ->(_) {}) }
    post "/session", params: { email_address: maintainer.email_address, password: password }, headers: browser
    post "/session/challenge", params: { session_id: json["session_id"], code: ROTP::TOTP.new(maintainer.otp_secret).now },
         headers: browser
  end

  it "sem TOTP: ok, contagens e auditoria maintenance.supply_catalog.imported" do
    stub_supply_catmat!
    expect(Maintenance::CityReader).not_to receive(:call)
    gql!("mutation { importSupplyCatalog { ok errors { path message } releaseId added changed removed } }")
    payload = json.dig("data", "importSupplyCatalog")
    expect(payload).to include("ok" => true, "errors" => [], "added" => 7, "changed" => 0, "removed" => 0)
    expect(payload["releaseId"]).to eq(SupplyCatalogRelease.current.id)
    names = PlatformEvent.where("name LIKE '%supply_catalog.imported'").pluck(:name, Arel.sql("payload->>'outcome'"))
    expect(names).to include([ "maintenance.supply_catalog.imported", "ok" ], [ "supply_catalog.imported", nil ])
  end

  it "fonte fora do ar: ok false com o motivo, nada ativo muda" do
    stub_catmat!(supply_catmat_rows(6515), class_code: 6515, pages: { 1 => { status: 503 } })
    stub_catmat!(supply_catmat_rows(6550), class_code: 6550)
    stub_catmat_units!
    gql!("mutation { importSupplyCatalog { ok errors { path message } releaseId } }")
    expect(json.dig("data", "importSupplyCatalog"))
      .to eq("ok" => false, "errors" => [ { "path" => "catalog", "message" => "source_unavailable" } ], "releaseId" => nil)
    expect(SupplyCatalogRelease.current).to be_nil
  end

  it "supplyCatalog (só leitura): release ativa, contagens por grupo e a lista de revisão" do
    gql!("{ supplyCatalog { currentRelease { id } groupCounts { group count } reviewItems(first: 5) { catmatCode } } }")
    # Q33: todos os grupos conhecidos (Supplies::Catalog::GROUPS, na ordem dela), também os vazios.
    expect(json.dig("data", "supplyCatalog"))
      .to eq("currentRelease" => nil, "groupCounts" => Supplies::Catalog::GROUPS.map { |group| { "group" => group, "count" => 0 } }, "reviewItems" => [])

    stub_supply_catmat!
    gql!("mutation { importSupplyCatalog { ok } }")
    gql!("{ supplyCatalog { currentRelease { id importedAt itemsCount hiddenCount } groupCounts { group count } " \
         "reviewItems(first: 10) { catmatCode classCode pdmName description supplyUnit unitReview group sigtapCode } } }")
    catalog = json.dig("data", "supplyCatalog")
    expect(catalog["currentRelease"]).to include("id" => SupplyCatalogRelease.current.id, "itemsCount" => 7, "hiddenCount" => 0)
    # Q33: a regra do YAML que não casou nada (ostomy_accessory, no fixture) aparece com 0, na ordem de GROUPS.
    expect(catalog["groupCounts"]).to eq([ { "group" => "glucose_strip", "count" => 1 }, { "group" => "lancet", "count" => 1 },
                                           { "group" => "insulin_syringe", "count" => 1 }, { "group" => "pen_needle", "count" => 1 },
                                           { "group" => "ostomy_bag", "count" => 1 }, { "group" => "ostomy_accessory", "count" => 0 },
                                           { "group" => "other", "count" => 2 } ])
    expect(catalog["reviewItems"].map { |item| item["catmatCode"] }).to eq([ 450_001, 450_003 ])
    expect(catalog["reviewItems"].first).to include("classCode" => 6515, "supplyUnit" => "caixa", "unitReview" => true, "group" => "other",
                                                    "sigtapCode" => nil)
  end

  it "token de serviço, de qualquer nível, não alcança os dois campos: recusa antes de executar" do
    _record, secret = MaintenanceToken.issue!(maintainer: maintainer, name: "ci", access: "read_write", city_slugs: [], expires_at: 10.days.from_now)
    bearer = { "Authorization" => "Bearer #{secret}", "Cookie" => "" }
    expect(Supplies::CatalogImport).not_to receive(:call)
    [ "mutation { importSupplyCatalog { ok } }", "{ supplyCatalog { currentRelease { id } } }" ].each do |query|
      post "/graphql", params: { query: query, variables: "{}" }, headers: bearer
      expect(json["errors"]).to be_present
      expect(json["data"]).to be_nil
    end
  end

  it "o SDL publica supplyCatalog e importSupplyCatalog (Q16)" do
    sdl = Maintenance::Schema.to_definition
    expect(sdl).to include("supplyCatalog: SupplyCatalog\n")
    expect(sdl).to include("importSupplyCatalog: ImportSupplyCatalogPayload")
    expect(sdl).to include("reviewItems(first: Int!): [SupplyCatalogItem!]!")
  end
end
