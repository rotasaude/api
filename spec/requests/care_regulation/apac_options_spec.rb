require "rails_helper"

# Módulo 26b, Task 8 (contrato Q14; pré-voo A-c16): as listas das telas,
# lidas dos YAMLs de config/regulation, cada item { code, name }. Papéis:
# health_professional, care_regulator, municipal_admin e billing_clerk.
RSpec.describe "Regulação — opções da regulação por laudo", type: :request do
  let!(:city) { apac_city! }
  let(:path) { "/regulation/apac_options" }

  def yaml(file, key)
    YAML.safe_load_file(Rails.root.join("config/regulation", file)).fetch(key).map { |row| { "code" => row["code"], "name" => row["name"] } }
  end

  it "forma: { oci_exit_reasons, aih_clinics, faec_programs, budget_sources }, iguais aos YAMLs" do
    sign_in_as(care_regulator!)
    get path
    expect(response).to have_http_status(:ok)
    expect(json_body.keys).to eq(%w[oci_exit_reasons aih_clinics faec_programs budget_sources])
    expect(json_body["oci_exit_reasons"]).to eq(yaml("oci_exit_reasons.yml", "reasons"))
    expect(json_body["aih_clinics"]).to eq(yaml("sih_clinics.yml", "clinics"))
    expect(json_body["faec_programs"]).to eq(yaml("faec_programs.yml", "programs"))
    expect(json_body["budget_sources"]).to eq(yaml("budget_sources.yml", "sources"))
    expect(json_body.transform_values(&:size)).to eq("oci_exit_reasons" => 7, "aih_clinics" => 41, "faec_programs" => 46, "budget_sources" => 4)
    expect(json_body["oci_exit_reasons"].first).to eq("code" => "1.1", "name" => "Alta Curado")
    expect(json_body["budget_sources"].map { |row| row["code"] }).to eq(Regulation::ApacCatalog::BUDGET_SOURCES)
    expect(json_body["budget_sources"].map { |row| row["code"] }).to eq(%w[01 02 03 04])
    expect(json_body["faec_programs"]).to include("code" => "040086", "name" => "Programa Agora Tem Especialistas -Componente Ambulatorial")
  end

  it "os quatro papéis leem; outro papel → 403 missing_role; query → 422; interruptor desligado → 403 feature_disabled" do
    unit = create_unit("UBS Opções #{SecureRandom.hex(2)}")
    [ doctor!(unit), care_regulator!, regulation_admin!, billing_clerk! ].each do |user|
      sign_in_as(user)
      get path
      expect(response).to have_http_status(:ok), user.email_address
    end
    sign_in_as(reception!)
    get path
    expect([ response.status, json_body ]).to eq([ 403, { "error" => "missing_role" } ])
    sign_in_as(care_regulator!)
    get path, params: { kind: "oci" }
    expect([ response.status, json_body ]).to eq([ 422, { "error" => "invalid_request", "path" => "kind" } ])
    Platform::Features.set!(city: city, key: Regulation::ApacGate::KEY, enabled: false, maintainer: ledi_maintainer!)
    get path
    expect([ response.status, json_body ]).to eq([ 403, { "error" => "feature_disabled", "feature" => "care_regulation_apac" } ])
  end
end
