require "rails_helper"

# Módulo 27 insumos, Task 11 (contrato §4; D10, Q10; Review Focus 2):
# POST /pharmacy/supply_dispensations (a retirada pela inscrição, 201 com o
# <dispensation> de `prescription: null`) e GET /pharmacy/locations/:id/pharmacists
# (quem pode liberar a exceção). A exceção do auxiliar exige o farmacêutico do
# local e o TOTP dele, uma vez só; a recusa do código é 422
# `override_code_invalid` (com `path`; Q24: nunca 401, que o dashboard lê como
# sessão vencida). Relógio fixo.
RSpec.describe "Farmácia — retirada de insumos pela inscrição", type: :request do
  include ActiveSupport::Testing::TimeHelpers

  def now = Time.zone.local(2026, 11, 25, 10)
  around { |example| travel_to(now) { example.run } }

  # Q31 (I5): a retirada pela inscrição é o programa: pede `supply_programs` também.
  let!(:city) do
    supplies_city!.tap do |found|
      Platform::Features.set!(city: found, key: SupplyPrograms::Gate::KEY, enabled: true, maintainer: ledi_maintainer!)
      CityCatalog.reset_cache!
    end
  end
  let!(:central) { central_location! }
  let(:unit) { create_unit("UBS Jardim das Flores") }
  let!(:farmacia) { unit_location!(unit) }
  let(:pharmacist) { step_up_enrolled!(pharmacy_staff!(farmacia, "pharmacist")) }
  let(:assistant) { pharmacy_staff!(farmacia, "pharmacy_assistant") }
  let(:patient) { pharmacy_consultation!.patient }
  let(:strip) { supply_item!(group: "glucose_strip") }
  let(:quotas) { [ { "rule_id" => nil, "group" => "glucose_strip", "quantity" => 50, "period_days" => 30 } ] }
  let(:enrollment) { supply_enrollment!(patient: patient, program: "diabetes", quotas: quotas) }
  let!(:lot) { supply_lot!(farmacia, item: strip, quantity: "500") }
  let(:reason) { "Paciente viaja por 45 dias para tratamento" }

  def code_of(user) = ROTP::TOTP.new(user.reload.otp_secret).now
  def line(quantity) = { supply_catalog_item_id: strip.id, lot_id: lot.id, quantity: quantity }
  def withdraw(items = [ line("10") ], location: farmacia, of: enrollment, query: "", **fields)
    post "/pharmacy/supply_dispensations#{query}", params: { location_id: location.id, enrollment_id: of.id, items: items }.merge(fields).to_json,
                                                    headers: { "CONTENT_TYPE" => "application/json" }
  end
  def written = [ Dispensation.count, DispensationItem.count, StockMovement.where(kind: "dispensing").count ]

  describe "POST /pharmacy/supply_dispensations" do
    it "farmacêutico dentro da cota: 201 com o <dispensation> de inscrição (prescription nula, item de insumo)" do
      sign_in_as(pharmacist)
      withdraw
      expect(response).to have_http_status(:created)
      saved = Dispensation.sole
      row = saved.items.sole
      expect(json_body).to eq(
        "id" => saved.id,
        "location" => { "id" => farmacia.id, "name" => farmacia.name, "kind" => "unit", "health_unit" => { "id" => unit.id, "name" => unit.name },
                        "active" => true },
        "prescription" => nil,
        "supply_enrollment" => { "id" => enrollment.id, "program" => "diabetes" },
        "collector" => nil,
        "patient" => { "id" => patient.id, "display_name" => patient.display_name, "has_cpf" => true, "cns_masked" => nil },
        "by" => { "name" => pharmacist.professional.professional_name, "role" => "pharmacist" },
        "at" => now.iso8601,
        "items" => [ { "id" => row.id, "prescription_item_id" => nil, "catalog_item_id" => nil, "supply_catalog_item_id" => strip.id,
                       "item" => { "catalog_item_id" => nil, "catmat_code" => strip.catmat_code, "supply_catalog_item_id" => strip.id, "item_kind" => "supply",
                                   "name" => strip.description, "unit" => "unidade", "dispensing_unit" => "unidade", "group" => "glucose_strip",
                                   "controlled" => false, "controlled_list" => nil, "vmp_code" => nil },
                       "lot_id" => lot.id, "lot" => { "id" => lot.id, "lot_number" => lot.lot_number, "expires_on" => lot.expires_on.iso8601 },
                       "quantity" => "10.00", "returned_total" => "0.00", "mapped_from_free_text" => false } ],
        "retention" => nil
      )
      expect(enrollment.reload.last_withdrawal_at).to eq(now)
      expect(DomainEvent.where(name: "dispensation.recorded").sole.payload).to eq("dispensation_id" => saved.id, "user_id" => pharmacist.id)
    end

    it "acima da cota → 422 quota_exceeded no path da linha; farmacêutico com motivo passa sem código" do
      sign_in_as(pharmacist)
      withdraw([ line("51") ])
      expect([ response.status, json_body ]).to eq([ 422, { "error" => "quota_exceeded", "path" => "items[0].quantity",
                                                            "problems" => [ { "path" => "items[0].quantity", "error" => "quota_exceeded" } ] } ])
      expect(written).to eq([ 0, 0, 0 ])
      withdraw([ line("51") ], override: { reason: reason })
      expect(response).to have_http_status(:created)
      expect(DispensationItem.sole).to have_attributes(quota_override_reason: reason, override_by_user_id: pharmacist.id)
      expect(response.body).not_to include("viaja")
    end

    it "Review Focus 2: auxiliar com o código do farmacêutico do local passa; outro local, o próprio código, o repetido → 422; sem farmacêutico → 403" do
      other_pharmacist = step_up_enrolled!(pharmacy_staff!(unit_location!, "pharmacist"))
      step_up_enrolled!(assistant)
      sign_in_as(assistant)

      withdraw([ line("60") ], override: { reason: reason, code: code_of(pharmacist) })
      expect([ response.status, json_body ]).to eq([ 403, { "error" => "override_requires_pharmacist", "path" => "override.pharmacist_user_id" } ])

      withdraw([ line("60") ], override: { reason: reason, pharmacist_user_id: other_pharmacist.id, code: code_of(other_pharmacist) })
      expect([ response.status, json_body ]).to eq([ 422, { "error" => "override_code_invalid", "path" => "override.code" } ])
      withdraw([ line("60") ], override: { reason: reason, pharmacist_user_id: assistant.id, code: code_of(assistant) })
      expect([ response.status, json_body ]).to eq([ 422, { "error" => "override_code_invalid", "path" => "override.code" } ])
      withdraw([ line("60") ], override: { reason: reason, pharmacist_user_id: SecureRandom.uuid, code: code_of(pharmacist) })
      expect(response).to have_http_status(:unprocessable_entity)
      expect(written).to eq([ 0, 0, 0 ])

      code = code_of(pharmacist)
      withdraw([ line("60") ], override: { reason: reason, pharmacist_user_id: pharmacist.id, code: code })
      expect(response).to have_http_status(:created)
      expect(json_body["by"]).to eq("name" => nil, "role" => "pharmacy_assistant")
      expect(DispensationItem.sole).to have_attributes(quota_override_reason: reason, override_by_user_id: pharmacist.id)

      # O mesmo passo duas vezes: a segunda é recusada e nada mais grava.
      withdraw([ line("5") ], override: { reason: reason, pharmacist_user_id: pharmacist.id, code: code })
      expect([ response.status, json_body ]).to eq([ 422, { "error" => "override_code_invalid", "path" => "override.code" } ])
      expect(written).to eq([ 1, 1, 1 ])
      # Q24: a recusa do código é 422 (nunca 401, que o dashboard lê como sessão vencida); a sessão segue.
      get "/pharmacy/locations"
      expect(response).to have_http_status(:ok)
    end

    # Fix round 1 (2): o código TOTP do farmacêutico, como nas outras rotas
    # que aceitam TOTP, vale 10 tentativas em 3 minutos — por usuário E por
    # farmacêutico (dois auxiliares não dividem os chutes). A retirada sem
    # código não conta.
    it "o 11º código em 3 minutos → 429, por auxiliar e por farmacêutico; sem código não conta" do
      allow(Rails).to receive(:cache).and_return(ActiveSupport::Cache::MemoryStore.new)
      helper = pharmacy_staff!(farmacia, "pharmacy_assistant")
      wrong = { reason: reason, pharmacist_user_id: pharmacist.id, code: "000000" }
      sign_in_as(assistant)
      6.times do
        withdraw([ line("60") ], override: wrong)
        expect(response).to have_http_status(:unprocessable_entity)
      end
      sign_in_as(helper)
      4.times do
        withdraw([ line("60") ], override: wrong)
        expect(response).to have_http_status(:unprocessable_entity)
      end
      withdraw([ line("60") ], override: wrong)
      expect([ response.status, json_body ]).to eq([ 429, { "error" => "too_many_requests" } ])
      withdraw([ line("60") ], override: wrong.merge(code: code_of(pharmacist)))
      expect(response).to have_http_status(:too_many_requests)
      withdraw([ line("5") ])
      expect(response).to have_http_status(:created)

      # O mesmo auxiliar contra outro farmacêutico: o teto do usuário também vale.
      other = step_up_enrolled!(pharmacy_staff!(farmacia, "pharmacist"))
      sign_in_as(assistant)
      4.times do
        withdraw([ line("60") ], override: wrong.merge(pharmacist_user_id: other.id))
        expect(response).to have_http_status(:unprocessable_entity)
      end
      withdraw([ line("60") ], override: wrong.merge(pharmacist_user_id: other.id))
      expect(response).to have_http_status(:too_many_requests)
      expect(written).to eq([ 1, 1, 1 ])
    end

    # Q24: a chave dos baldes leva a cidade; o id de farmacêutico que não é
    # uuid não cai num balde único da plataforma (vai no balde do usuário,
    # na cidade).
    it "Q24: os baldes do teto levam a cidade; farmacêutico não-uuid não divide balde entre usuários" do
      store = ActiveSupport::Cache::MemoryStore.new
      allow(Rails).to receive(:cache).and_return(store)
      keys = []
      allow(store).to receive(:increment).and_wrap_original do |original, key, *rest, **options|
        keys << key
        original.call(key, *rest, **options)
      end
      helper = pharmacy_staff!(farmacia, "pharmacy_assistant")
      wrong = { reason: reason, pharmacist_user_id: "não-é-uuid", code: "000000" }
      sign_in_as(assistant)
      10.times do
        withdraw([ line("60") ], override: wrong)
        expect(response).to have_http_status(:unprocessable_entity)
      end
      # Antes, todo id não-uuid caía no mesmo balde "invalid" da plataforma: o 11º era 429 para qualquer um.
      sign_in_as(helper)
      withdraw([ line("60") ], override: wrong)
      expect([ response.status, json_body["error"] ]).to eq([ 422, "override_code_invalid" ])
      withdraw([ line("60") ], override: wrong.merge(pharmacist_user_id: pharmacist.id))
      expect(response).to have_http_status(:unprocessable_entity)
      sign_in_as(assistant)
      withdraw([ line("60") ], override: wrong)
      expect(response).to have_http_status(:too_many_requests)

      expect(keys).to all(include(city.id))
      by_pharmacist = keys.grep(/_pharmacist:/).uniq
      expect(by_pharmacist.size).to eq(3) # o não-uuid de cada usuário e o farmacêutico
      expect(by_pharmacist.grep(/#{pharmacist.id}/).size).to eq(1)
      expect(keys.grep(/_user:/).uniq.size).to eq(2)
    end

    # Q24: cada código errado fica registrado (quem tentou e o alvo), fora da
    # transação desfeita, só com ids — nunca o código.
    it "Q24: cada override_code_invalid grava supply_dispensation.override_rejected só com ids, mesmo com a gravação desfeita" do
      step_up_enrolled!(assistant)
      sign_in_as(assistant)
      rejected = -> { PlatformEvent.where(name: "supply_dispensation.override_rejected").map(&:payload) }
      expected = { "city_id" => city.id, "user_id" => assistant.id, "pharmacist_user_id" => pharmacist.id, "enrollment_id" => enrollment.id,
                   "location_id" => farmacia.id }

      withdraw([ line("60") ], override: { reason: reason, code: "000000" })
      expect(response).to have_http_status(:forbidden)
      expect(rejected.call).to be_empty

      withdraw([ line("60") ], override: { reason: reason, pharmacist_user_id: pharmacist.id, code: "000000" })
      expect(json_body["error"]).to eq("override_code_invalid")
      expect(rejected.call).to eq([ expected ])

      code = code_of(pharmacist)
      withdraw([ line("60") ], override: { reason: reason, pharmacist_user_id: pharmacist.id, code: code })
      expect(response).to have_http_status(:created)
      # O passo repetido: a recusa vem sob as travas, e a transação desfeita não leva o registro junto.
      withdraw([ line("5") ], override: { reason: reason, pharmacist_user_id: pharmacist.id, code: code })
      expect(json_body["error"]).to eq("override_code_invalid")
      withdraw([ line("60") ], override: { reason: reason, pharmacist_user_id: "não-é-uuid", code: code })
      expect(json_body["error"]).to eq("override_code_invalid")
      expect(rejected.call).to contain_exactly(expected, expected, expected.merge("pharmacist_user_id" => nil))
      expect(written).to eq([ 1, 1, 1 ])
      expect(PlatformEvent.where(name: "supply_dispensation.override_rejected").pluck(:payload).to_json).not_to include(code, "000000", reason)
    end

    it "retirada por terceiro grava nome e documento cifrados e responde só o nome" do
      sign_in_as(pharmacist)
      withdraw(collector: { name: "Joana Lima", document: "RG12345" })
      expect(response).to have_http_status(:created)
      expect(json_body["collector"]).to eq("name" => "Joana Lima")
      expect(response.body).not_to include("RG12345")
      expect(Dispensation.sole).to have_attributes(collector_name: "Joana Lima", collector_document: "RG12345")
      raw = Dispensation.connection.select_one("SELECT collector_name, collector_document FROM dispensations")
      expect(raw.values.join).not_to include("Joana", "RG12345")
      withdraw(collector: { name: "Joana Lima" })
      expect([ response.status, json_body["error"], json_body["path"] ]).to eq([ 422, "invalid_request", "collector.document" ])
    end

    it "sem `pharmacy_supplies` → 403 com a chave; almoxarife e auxiliar de outro local → 403; inscrição inexistente → 404; chave na query → 422" do
      sign_in_as(pharmacy_staff!(central, "stock_keeper"))
      withdraw
      expect([ response.status, json_body ]).to eq([ 403, { "error" => "missing_role" } ])
      sign_in_as(pharmacy_staff!(unit_location!, "pharmacy_assistant"))
      withdraw
      expect([ response.status, json_body ]).to eq([ 403, { "error" => "missing_role" } ])
      sign_in_as(pharmacist)
      withdraw(of: Struct.new(:id).new(SecureRandom.uuid))
      expect([ response.status, json_body ]).to eq([ 404, { "error" => "not_found" } ])
      withdraw(of: Struct.new(:id).new("x"))
      expect([ response.status, json_body["path"] ]).to eq([ 422, "enrollment_id" ])
      withdraw(query: "?collector=Joana")
      expect([ response.status, json_body["path"] ]).to eq([ 422, "collector" ])
      Platform::Features.set!(city: city, key: Supplies::Gate::KEY, enabled: false, maintainer: ledi_maintainer!)
      CityCatalog.reset_cache!
      withdraw
      expect([ response.status, json_body ]).to eq([ 403, { "error" => "feature_disabled", "feature" => "pharmacy_supplies" } ])
      expect(written).to eq([ 0, 0, 0 ])
    end
  end

  # Q31 (I5, opção a): com `pharmacy_supplies` ligado e `supply_programs`
  # desligado, a retirada é recusada como a lista das inscrições: 403
  # feature_disabled com a chave; nada gravado, nenhum job de faturamento.
  describe "POST /pharmacy/supply_dispensations com supply_programs desligado" do
    include ActiveJob::TestHelper

    it "403 feature_disabled supply_programs; nada gravado, sem evento nem job de faturamento, o código não conta no teto" do
      store = ActiveSupport::Cache::MemoryStore.new
      allow(Rails).to receive(:cache).and_return(store)
      allow(store).to receive(:increment).and_call_original
      Platform::Features.set!(city: city, key: "procedure_billing", enabled: true, maintainer: ledi_maintainer!)
      Platform::Features.set!(city: city, key: SupplyPrograms::Gate::KEY, enabled: false, maintainer: ledi_maintainer!)
      CityCatalog.reset_cache!
      expect(Supplies::Gate.usable?(city)).to be(true)
      sign_in_as(pharmacist)
      clear_enqueued_jobs

      withdraw
      expect([ response.status, json_body ]).to eq([ 403, { "error" => "feature_disabled", "feature" => "supply_programs" } ])
      sign_in_as(assistant)
      withdraw([ line("60") ], override: { reason: reason, pharmacist_user_id: pharmacist.id, code: "000000" })
      expect([ response.status, json_body ]).to eq([ 403, { "error" => "feature_disabled", "feature" => "supply_programs" } ])

      expect(written).to eq([ 0, 0, 0 ])
      expect(DomainEvent.where(name: "dispensation.recorded")).to be_empty
      expect(enqueued_jobs.map { |job| job["job_class"] }).not_to include("Billing::SupplyProductionJob")
      expect(enrollment.reload.last_withdrawal_at).to be_nil
      expect(store).not_to have_received(:increment)
      expect(PlatformEvent.where(name: "supply_dispensation.override_rejected")).to be_empty
    end
  end

  describe "GET /pharmacy/locations/:id/pharmacists" do
    it "lista só os farmacêuticos válidos do local, por nome, sem e-mail nem CPF; auxiliar de outro local → 403" do
      first = pharmacist
      second = step_up_enrolled!(pharmacy_staff!(farmacia, "pharmacist"))
      revoked = pharmacy_staff!(farmacia, "pharmacist")
      revoked.memberships.find_by(role: "pharmacist").revoke!
      unlinked = pharmacy_staff!(farmacia, "pharmacist")
      StockLocationStaff.find_by!(user: unlinked, stock_location: farmacia).update!(revoked_at: Time.current, revoked_by_user: pharmacy_admin!)
      pharmacy_staff!(unit_location!, "pharmacist")
      sign_in_as(assistant)
      get "/pharmacy/locations/#{farmacia.id}/pharmacists"
      expect(response).to have_http_status(:ok)
      expected = [ first, second ].map { |user| { "user_id" => user.id, "name" => user.professional.professional_name } }
                                       .sort_by { |row| [ row["name"], row["user_id"] ] }
      expect(json_body).to eq("items" => expected, "next_before" => nil)
      expect(response.body).not_to include("@cidade.gov.br")

      sign_in_as(pharmacy_staff!(unit_location!, "pharmacy_assistant"))
      get "/pharmacy/locations/#{farmacia.id}/pharmacists"
      expect([ response.status, json_body ]).to eq([ 403, { "error" => "missing_role" } ])
      get "/pharmacy/locations/#{SecureRandom.uuid}/pharmacists"
      expect(response).to have_http_status(:not_found)
    end
  end
end
