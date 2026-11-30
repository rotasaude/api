require "rails_helper"

RSpec.describe "Sessão do cidadão com os interruptores", type: :request do
  include ActiveSupport::Testing::TimeHelpers

  it "GET /citizen/session devolve os interruptores utilizáveis da cidade" do
    timeline_city!(record_mode: "integrated", clinical_record: false)
    Platform::Features.set!(city: Current.city, key: "pec_external_view", enabled: true, maintainer: ledi_maintainer!)
    sign_in_citizen
    get "/citizen/session"
    features = JSON.parse(response.body)["features"]
    expect(features).to include("patient_timeline")
    expect(features).not_to include("pec_external_view", "clinical_record")
  end

  it "POST /citizen/session traz patient_timeline quando ligado e não traz quando desligado" do
    OtpSender::Test.reset!
    timeline_city!
    phone = "(41) 99876-5432"
    open_session = lambda do
      json_post "/citizen/otp", phone: phone
      json_post "/citizen/session", phone: phone, code: OtpSender::Test.deliveries.last[:code]
      expect(response).to have_http_status(:created)
      JSON.parse(response.body)["features"]
    end
    expect(open_session.call).to include("patient_timeline")

    Platform::Features.set!(city: Current.city, key: "patient_timeline", enabled: false, maintainer: ledi_maintainer!)
    travel 2.minutes do
      expect(open_session.call).not_to include("patient_timeline")
    end
  end

  # Módulo 23 (contrato §11 T6): care_lines chega pelo mecanismo genérico.
  it "GET /citizen/session traz care_lines só quando utilizável (modo record com o prontuário)" do
    care_city!
    sign_in_citizen
    get "/citizen/session"
    expect(JSON.parse(response.body)["features"]).to include("clinical_record", "care_lines")
    Current.city.update!(record_mode: "integrated")
    CityCatalog.reset_cache!
    get "/citizen/session"
    expect(JSON.parse(response.body)["features"]).not_to include("care_lines")
  end

  # Módulo 31 (contrato P19): o CAPS nunca aparece ao cidadão, nem ligado e utilizável.
  it "GET /citizen/session nunca traz psychosocial_care (CITIZEN_HIDDEN)" do
    city = psychosocial_city!
    expect(Platform::Features.usable?(city, "psychosocial_care")).to be(true)
    sign_in_citizen
    get "/citizen/session"
    expect(response).to have_http_status(:ok)
    features = JSON.parse(response.body)["features"]
    expect(features).to include("clinical_record")
    expect(features).not_to include("psychosocial_care")
  end

  # Módulo 33 (ADR 0051): as duas chaves da ouvidoria vão ao cidadão.
  it "GET /citizen/session traz ombudsman e ombudsman_anonymous_web quando ligados" do
    city = clinical_city!
    maintainer = ledi_maintainer!
    %w[ombudsman ombudsman_anonymous_web].each do |key|
      Platform::Features.set!(city: city, key: key, enabled: true, maintainer: maintainer)
    end
    sign_in_citizen
    get "/citizen/session"
    expect(JSON.parse(response.body)["features"]).to include("ombudsman", "ombudsman_anonymous_web")
  end

  # Módulo 24b (Q24): home_visits vai ao cidadão; collective_activities não.
  it "GET /citizen/session traz home_visits e não traz collective_activities quando ligados" do
    city = registry_city!
    maintainer = ledi_maintainer!
    %w[home_visits collective_activities].each do |key|
      Platform::Features.set!(city: city, key: key, enabled: true, maintainer: maintainer)
    end
    sign_in_citizen
    get "/citizen/session"
    features = JSON.parse(response.body)["features"]
    expect(features).to include("home_visits")
    expect(features).not_to include("collective_activities")
  end

  # Módulo 35a (CITIZEN_HIDDEN): a vigilância ambiental nunca vai ao cidadão.
  it "GET /citizen/session não traz vector_control ligado" do
    city = home_visit_city!
    Platform::Features.set!(city: city, key: "vector_control", enabled: true, maintainer: ledi_maintainer!)
    expect(Platform::Features.usable?(city, "vector_control")).to be(true)
    sign_in_citizen
    get "/citizen/session"
    features = JSON.parse(response.body)["features"]
    expect(features).to include("home_visits")
    expect(features).not_to include("vector_control")
  end

  # Módulo 35b (CITIZEN_HIDDEN; contrato §1): o centro de zoonoses nunca vai
  # ao cidadão pela sessão (o wpda lê a chave pela ouvidoria, §4).
  it "GET /citizen/session não traz zoonoses ligado" do
    city = home_visit_city!
    Platform::Features.set!(city: city, key: "zoonoses", enabled: true, maintainer: ledi_maintainer!)
    expect(Platform::Features.usable?(city, "zoonoses")).to be(true)
    sign_in_citizen
    get "/citizen/session"
    features = JSON.parse(response.body)["features"]
    expect(features).to include("home_visits")
    expect(features).not_to include("zoonoses")
  end

  # Módulo 27b (CITIZEN_HIDDEN; contrato §1): a sessão nunca traz as chaves bnafar.
  it "GET /citizen/session nunca traz as chaves bnafar" do
    city = home_visit_city!
    sign_in_citizen
    # As quatro escondidas ligadas e utilizáveis (o pré-requisito é forçado): ainda assim não saem.
    %w[bnafar bnafar_medications bnafar_vector_supplies bnafar_vaccines].each do |key|
      Platform::Features.set!(city: city, key: key, enabled: true, maintainer: ledi_maintainer!)
    end
    allow(Platform::Features).to receive(:missing).and_wrap_original do |original, *args, **kwargs|
      args[1].to_s.start_with?("bnafar") ? [] : original.call(*args, **kwargs)
    end
    get "/citizen/session"
    features = JSON.parse(response.body)["features"]
    expect(features.grep(/bnafar/)).to eq([])
  end

  # Módulo 26c (CITIZEN_HIDDEN; Valor 1): a sessão nunca traz rnds_regulation.
  it "GET /citizen/session nunca traz rnds_regulation" do
    city = home_visit_city!
    sign_in_citizen
    Platform::Features.set!(city: city, key: "rnds_regulation", enabled: true, maintainer: ledi_maintainer!)
    allow(Platform::Features).to receive(:missing).and_wrap_original do |original, *args, **kwargs|
      args[1].to_s == "rnds_regulation" ? [] : original.call(*args, **kwargs)
    end
    expect(Platform::Features.usable?(city, "rnds_regulation")).to be(true)
    get "/citizen/session"
    expect(JSON.parse(response.body)["features"]).not_to include("rnds_regulation")
  end

  # Módulo 27 (CITIZEN_HIDDEN; Q17): a sessão nunca traz os interruptores de insumos.
  it "GET /citizen/session nunca traz pharmacy_supplies nem supply_programs" do
    city = home_visit_city!
    sign_in_citizen
    allow(Platform::Features).to receive(:missing).and_wrap_original do |original, *args, **kwargs|
      %w[pharmacy_supplies supply_programs].include?(args[1].to_s) ? [] : original.call(*args, **kwargs)
    end
    maintainer = ledi_maintainer!
    %w[pharmacy_supplies supply_programs].each do |key|
      Platform::Features.set!(city: city, key: key, enabled: true, maintainer: maintainer)
      expect(Platform::Features.usable?(city, key)).to be(true)
    end
    get "/citizen/session"
    expect(JSON.parse(response.body)["features"]).not_to include("pharmacy_supplies", "supply_programs")
  end
  # Módulo 26b (CITIZEN_HIDDEN; A-c15): a sessão nunca traz care_regulation_apac.
  it "GET /citizen/session nunca traz care_regulation_apac" do
    city = home_visit_city!
    sign_in_citizen
    Platform::Features.set!(city: city, key: "care_regulation_apac", enabled: true, maintainer: ledi_maintainer!)
    allow(Platform::Features).to receive(:missing).and_wrap_original do |original, *args, **kwargs|
      args[1].to_s == "care_regulation_apac" ? [] : original.call(*args, **kwargs)
    end
    expect(Platform::Features.usable?(city, "care_regulation_apac")).to be(true)
    get "/citizen/session"
    expect(JSON.parse(response.body)["features"]).not_to include("care_regulation_apac")
  end

end
