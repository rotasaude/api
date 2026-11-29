require "rails_helper"

# Módulo 27 insumos, Task 13 (contrato §6; D12): o ponto de estomia na
# unidade de saúde. `ostomy_service` booleano, nunca na UBS, só com CNES; o
# responsável é um profissional com vínculo ativo na unidade; desligar o ponto
# limpa o responsável. A unidade sai com `ostomy_service` e
# `ostomy_responsible: { id, name } | null` (só o nome, nenhum documento).
RSpec.describe "Unidades de saúde — ponto de estomia", type: :request do
  let(:admin) { staff_with("admin-estomia-#{SecureRandom.hex(3)}@cidade.gov.br", "municipal_admin") }
  let(:unit) { create_unit("Ambulatório de Estomia", kind: "other", cnes: "2384299") }
  let(:nurse) { screener!(unit, cbo: "223505") }

  def body = JSON.parse(response.body)
  def update!(attrs) = json_post("/attendance/units/#{unit.id}", { name: unit.name, kind: unit.kind }.merge(attrs))
  def refused(error) = [ 422, { "error" => error } ]

  before { sign_in_as(admin) }

  it "admin marca um ambulatório com CNES e responsável com vínculo → `ostomy_service: true`" do
    update!(ostomy_service: true, ostomy_responsible_professional_id: nurse.professional.id)
    expect(response).to have_http_status(:ok)
    expect(body["unit"]).to include("ostomy_service" => true,
                                    "ostomy_responsible" => { "id" => nurse.professional.id, "name" => nurse.professional.professional_name })
    expect(body["unit"]["ostomy_responsible"].keys).to eq(%w[id name])
    expect(unit.reload).to have_attributes(ostomy_service: true, ostomy_responsible_professional_id: nurse.professional.id)

    # A lista de unidades também leva o ponto.
    get "/attendance/units/all"
    listed = body["units"].find { |row| row["id"] == unit.id }
    expect(listed).to include("ostomy_service" => true, "ostomy_responsible" => { "id" => nurse.professional.id, "name" => nurse.professional.professional_name })
    # Sem a chave, o ponto e o responsável ficam.
    update!(name: "Ambulatório de Estomia Central")
    expect(response).to have_http_status(:ok)
    expect(unit.reload).to have_attributes(ostomy_service: true, ostomy_responsible_professional_id: nurse.professional.id)
  end

  it "desligar o ponto limpa o responsável; unidade sem ponto sai com `ostomy_responsible: null`" do
    update!(ostomy_service: true, ostomy_responsible_professional_id: nurse.professional.id)
    update!(ostomy_service: false)
    expect(response).to have_http_status(:ok)
    expect(body["unit"]).to include("ostomy_service" => false, "ostomy_responsible" => nil)
    expect(unit.reload).to have_attributes(ostomy_service: false, ostomy_responsible_professional_id: nil)
  end

  it "o ponto sem responsável vale; `ostomy_responsible_professional_id: null` o tira" do
    update!(ostomy_service: true)
    expect([ response.status, body["unit"]["ostomy_service"], body["unit"]["ostomy_responsible"] ]).to eq([ 200, true, nil ])
    update!(ostomy_responsible_professional_id: nurse.professional.id)
    expect(body["unit"]["ostomy_responsible"]).to include("id" => nurse.professional.id)
    update!(ostomy_responsible_professional_id: nil)
    expect(unit.reload).to have_attributes(ostomy_service: true, ostomy_responsible_professional_id: nil)
  end

  it "UBS → 422 `ostomy_service_not_allowed_in_ubs`, na criação e na edição" do
    json_post "/attendance/units", name: "UBS Estomia", kind: "ubs", cnes: "2384302", ostomy_service: true
    expect([ response.status, body ]).to eq(refused("ostomy_service_not_allowed_in_ubs"))
    expect(HealthUnit.where(name: "UBS Estomia")).to be_empty

    ubs = create_unit("UBS Jardim", cnes: "2384310")
    json_post "/attendance/units/#{ubs.id}", name: ubs.name, kind: "ubs", ostomy_service: true
    expect([ response.status, body ]).to eq(refused("ostomy_service_not_allowed_in_ubs"))
    expect(ubs.reload.ostomy_service).to be(false)
  end

  # A20: o ponto que troca o kind para `ubs` cairia no CHECK (500).
  it "ponto que passa a UBS → 422 `ostomy_service_not_allowed_in_ubs`; desligando junto, passa" do
    update!(ostomy_service: true, ostomy_responsible_professional_id: nurse.professional.id)
    json_post "/attendance/units/#{unit.id}", name: unit.name, kind: "ubs"
    expect([ response.status, body ]).to eq(refused("ostomy_service_not_allowed_in_ubs"))
    expect(unit.reload).to have_attributes(kind: "other", ostomy_service: true)

    json_post "/attendance/units/#{unit.id}", name: unit.name, kind: "ubs", ostomy_service: false
    expect(response).to have_http_status(:ok)
    expect(unit.reload).to have_attributes(kind: "ubs", ostomy_service: false, ostomy_responsible_professional_id: nil)
  end

  it "sem CNES → `ostomy_service_requires_cnes`, também ao apagar o CNES do ponto ligado" do
    json_post "/attendance/units", name: "Ambulatório Sem CNES", kind: "other", ostomy_service: true
    expect([ response.status, body ]).to eq(refused("ostomy_service_requires_cnes"))

    update!(ostomy_service: true)
    expect(response).to have_http_status(:ok)
    update!(cnes: nil)
    expect([ response.status, body ]).to eq(refused("ostomy_service_requires_cnes"))
    expect(unit.reload.cnes).to eq("2384299")
  end

  it "responsável sem vínculo → `ostomy_responsible_not_linked` (vínculo em outra unidade, encerrado, id que não existe)" do
    elsewhere = screener!(create_unit("Policlínica", kind: "other"), cbo: "223505")
    update!(ostomy_service: true, ostomy_responsible_professional_id: elsewhere.professional.id)
    expect([ response.status, body ]).to eq(refused("ostomy_responsible_not_linked"))

    update!(ostomy_service: true, ostomy_responsible_professional_id: SecureRandom.uuid)
    expect([ response.status, body ]).to eq(refused("ostomy_responsible_not_linked"))
    update!(ostomy_service: true, ostomy_responsible_professional_id: "nao-e-uuid")
    expect([ response.status, body ]).to eq(refused("ostomy_responsible_not_linked"))

    ProfessionalLink.where(professional: nurse.professional).update_all(ended_at: Time.current, ended_by_user_id: admin.id)
    update!(ostomy_service: true, ostomy_responsible_professional_id: nurse.professional.id)
    expect([ response.status, body ]).to eq(refused("ostomy_responsible_not_linked"))
    expect(unit.reload).to have_attributes(ostomy_service: false, ostomy_responsible_professional_id: nil)
  end

  it "`ostomy_service` não booleano → 422 `invalid_ostomy_service`" do
    update!(ostomy_service: "sim")
    expect([ response.status, body ]).to eq(refused("invalid_ostomy_service"))
  end
end
