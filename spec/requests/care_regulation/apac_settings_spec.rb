require "rails_helper"

# Módulo 26b, Task 8 (contrato §4; Q13; Valor 11): o momento da autorização.
# GET: municipal_admin ou care_regulator (o regulador lê e não grava); PUT: só
# municipal_admin, com step-up e expected_version (ausente → 422
# expected_version_required; diferente → 409 apac_settings_changed). Rota só
# do laudo.
RSpec.describe "Regulação — ajustes da regulação por laudo", type: :request do
  let!(:city) { apac_city! }
  let(:admin) { regulation_admin! }
  let(:path) { "/regulation/admin/apac_settings" }

  it "GET: admin e regulador leem { authorization_moment, version } (padrão before, versão 1)" do
    [ admin, care_regulator! ].each do |user|
      sign_in_as(user)
      get path
      expect([ response.status, json_body ]).to eq([ 200, { "authorization_moment" => "before", "version" => 1 } ])
    end
  end

  it "PUT com step-up troca o momento e sobe a versão; a versão velha → 409 apac_settings_changed; igual não sobe" do
    stepped_up!(admin)
    json_put path, { authorization_moment: "after", expected_version: 1 }
    expect([ response.status, json_body ]).to eq([ 200, { "authorization_moment" => "after", "version" => 2 } ])
    expect(RegulationApacSetting.current).to have_attributes(authorization_moment: "after", version: 2, updated_by_user_id: admin.id)
    json_put path, { authorization_moment: "before", expected_version: 1 }
    expect([ response.status, json_body ]).to eq([ 409, { "error" => "apac_settings_changed" } ])
    json_put path, { authorization_moment: "after", expected_version: 2 }
    expect([ response.status, json_body ]).to eq([ 200, { "authorization_moment" => "after", "version" => 2 } ])
  end

  it "PUT: 422 expected_version_required; invalid_request com path (momento, versão não inteira, chave desconhecida)" do
    stepped_up!(admin)
    json_put path, { authorization_moment: "after" }
    expect([ response.status, json_body ]).to eq([ 422, { "error" => "expected_version_required" } ])
    json_put path, { authorization_moment: "later", expected_version: 1 }
    expect([ response.status, json_body ]).to eq([ 422, { "error" => "invalid_request", "path" => "authorization_moment" } ])
    json_put path, { authorization_moment: "after", expected_version: "1" }
    expect([ response.status, json_body ]).to eq([ 422, { "error" => "invalid_request", "path" => "expected_version" } ])
    json_put path, { authorization_moment: "after", expected_version: 1, version: 1 }
    expect([ response.status, json_body ]).to eq([ 422, { "error" => "invalid_request", "path" => "version" } ])
    expect(RegulationApacSetting.current.version).to eq(1)
  end

  it "PUT sem step-up → 401 mfa_required; o regulador lê e não grava (403 missing_role)" do
    sign_in_as(admin)
    json_put path, { authorization_moment: "after", expected_version: 1 }
    expect([ response.status, json_body ]).to eq([ 401, { "error" => "mfa_required" } ])
    stepped_up!(care_regulator!)
    json_put path, { authorization_moment: "after", expected_version: 1 }
    expect([ response.status, json_body ]).to eq([ 403, { "error" => "missing_role" } ])
    expect(RegulationApacSetting.current).to have_attributes(authorization_moment: "before", version: 1)
  end

  it "outros papéis → 403 missing_role; interruptor desligado → 403 feature_disabled" do
    sign_in_as(billing_clerk!)
    get path
    expect([ response.status, json_body ]).to eq([ 403, { "error" => "missing_role" } ])
    Platform::Features.set!(city: city, key: Regulation::ApacGate::KEY, enabled: false, maintainer: ledi_maintainer!)
    sign_in_as(admin)
    get path
    expect([ response.status, json_body ]).to eq([ 403, { "error" => "feature_disabled", "feature" => "care_regulation_apac" } ])
  end
end
