require "rails_helper"

# Módulo 27 insumos (contrato §9; Q22): o sigilo dos programas de insumos. A
# Task 19 estende este arquivo (dispensação, quem retira, laudo, comodato,
# importação). Aqui, o bloco `supply_programs` do rascunho da consulta: o CID,
# o perfil e o motivo da exceção de cota ficam em claro em
# `consultations.draft_items` só enquanto a consulta é rascunho (Q22). Nunca
# vão para o log da requisição, para a URL nem para o payload de um evento; a
# finalização e o descarte do rascunho zeram o bloco.
module SuppliesSecrecy
  # Palavras únicas: a varredura compara bytes.
  CID10 = "N185".freeze
  STOMA = "ileostomy".freeze
  REASON = "MotivoSigilosoQuartzo da exceção de cota".freeze
  SECRETS = [ CID10, STOMA, "MotivoSigilosoQuartzo" ].freeze
end

RSpec.describe "Sigilo dos insumos", type: :request do
  before do
    @city = supplies_city!
    Platform::Features.set!(city: @city, key: SupplyPrograms::Gate::KEY, enabled: true, maintainer: ledi_maintainer!)
    CityCatalog.reset_cache!
    ciap2_release!; cid10_release!; sigtap_release!
    quota_rules!(program: "ostomy", rules: [ { group: "ostomy_bag", kind: "fixed", quantity: 60 } ])
  end

  let(:unit) { create_unit }
  let(:doctor) { doctor!(unit) }
  let!(:draft) { started_consultation!(unit: unit, doctor: doctor, citizen: verified_citizen!(1)) }
  let(:line) do
    { "action" => "open", "program" => "ostomy", "cid10" => SuppliesSecrecy::CID10, "profile" => { "stoma_type" => SuppliesSecrecy::STOMA },
      "valid_until" => (Time.zone.today >> 6).iso8601, "preferred_unit_id" => unit.id,
      "quota_overrides" => [ { "group" => "ostomy_bag", "quantity" => 90 } ], "override_reason" => SuppliesSecrecy::REASON }
  end

  def json_patch(path, params) = patch(path, params: params.to_json, headers: { "CONTENT_TYPE" => "application/json" })
  def payloads = DomainEvent.all.map { |event| event.payload.to_json }.join("\n")

  def save_draft!
    json_patch "/attendance/consultations/#{draft.id}", draft_body.merge("supply_programs" => [ line ])
    expect(response).to have_http_status(:ok)
    # O marcador é real: a resposta ao autor traz o bloco.
    expect(json_body["supply_programs"].sole).to include("cid10" => SuppliesSecrecy::CID10, "override_reason" => SuppliesSecrecy::REASON)
  end

  def absent!(text)
    SuppliesSecrecy::SECRETS.each { |secret| expect(text).not_to include(secret) }
  end

  it "salvar e finalizar: o bloco nunca no log nem nos eventos; a finalização zera o bloco" do
    sign_in_as(doctor)
    log = capture_log do
      save_draft!
      json_post "/attendance/consultations/#{draft.id}/finalize", outcome: { outcome: "discharged" }
      expect(response).to have_http_status(:ok)
      expect(json_body).not_to have_key("supply_programs")
    end
    # O log capturou as duas requisições (corpo filtrado e SQL).
    expect(log).to include("ConsultationsController#update", "ConsultationsController#finalize", "INSERT INTO \"supply_enrollments\"")
    absent!(log)
    expect(DomainEvent.where(name: %w[consultation.finalized supply_enrollment.opened]).count).to eq(2)
    absent!(payloads)
    expect(DomainEvent.find_by!(name: "supply_enrollment.opened").payload.keys).to match_array(%w[supply_enrollment_id consultation_id user_id])
    expect(draft.reload).to have_attributes(status: "finalized", draft_items: {})
    expect(SupplyEnrollment.sole).to have_attributes(cid10: SuppliesSecrecy::CID10, override_reason: SuppliesSecrecy::REASON)
  end

  it "descartar o rascunho zera o bloco; nem o log nem o evento do descarte o levam" do
    sign_in_as(doctor)
    log = capture_log { save_draft! }
    expect(log).to include("ConsultationsController#update")
    absent!(log)
    expect(draft.reload.draft_items["supply_programs"]).to be_present

    admin = staff_with("admin-#{SecureRandom.hex(3)}@cidade.gov.br", "municipal_admin")
    discarded = ConsultationDrafts::Discard.call(consultation_id: draft.id, reason: "Profissional desligada da unidade, rascunho sem dono",
                                                 by: admin, city: @city)
    expect(discarded).to be_ok
    expect(draft.reload).to have_attributes(status: "discarded", draft_items: {})
    expect(DomainEvent.where(name: "consultation.draft_discarded").count).to eq(1)
    absent!(payloads)
    expect(SupplyEnrollment.count).to eq(0)
  end
end
