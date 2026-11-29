require "rails_helper"
require "prism"

# Módulo 27 insumos (contrato §9; Q22; plano, Task 19): o sigilo dos programas
# de insumos. O CID, o perfil, o laudo externo, o nome e o documento de quem
# retira, o motivo da exceção de cota, o boletim de ocorrência e a planilha da
# importação (CPF) nunca vão para o log, a URL, os eventos, as listas nem as
# recusas 4xx; as colunas cifradas não guardam o texto em claro. Três grupos:
# - "Sigilo dos insumos" (Tasks 9, 10, 11, 14 e 16): um exemplo por rota, cada
#   um com o seu preparo. O bloco `supply_programs` do rascunho da consulta: o
#   CID, o perfil e o motivo da exceção de cota ficam em claro em
#   `consultations.draft_items` só enquanto a consulta é rascunho (Q22;
#   rotasaude/api#198); a finalização e o descarte do rascunho zeram o bloco.
#   A linha BPA-I da bolsa leva o CID da inscrição em claro em
#   `performed_procedures.cid10` (o faturamento do módulo 22 não cifra o CID;
#   rotasaude/api#200);
# - "cenário de ponta a ponta" (Task 19): um cenário só, pelas rotas reais e
#   pelos dois jobs, com o relógio fixo — regras de cota e modelo do comodato;
#   inscrição na consulta (rascunho recusado e aceito, finalização); laudo
#   externo (recusado e aceito); retirada por terceiro acima da cota com a
#   exceção do auxiliar (código errado e o TOTP do farmacêutico); devolução;
#   bolsa de estomia faturada (Billing::SupplyProductionJob) e a devolução
#   dela recusada; comodato com a perda (versão velha e boletim); importação
#   (arquivo fora do modelo, upload, apply; outro upload e o descarte); as
#   leituras da farmácia e do prontuário; o SupplyPrograms::InactivateJob 181
#   dias depois. Depois, as provas;
# - a varredura de fonte (Prism) de Platform.audit e DomainEvents.publish.
#
# Constantes num módulo próprio (dentro de um bloco do RSpec cairiam em
# Object). Tudo ASCII, palavras únicas. A varredura compara bytes COM caixa:
# o CID marcado (E109) só tem letras e dígitos hexadecimais, e sem caixa ele
# casaria com qualquer UUID.
module SuppliesSecrecy
  # Palavras únicas: a varredura compara bytes.
  CID10 = "N185".freeze
  STOMA = "ileostomy".freeze
  REASON = "MotivoSigilosoQuartzo da excecao de cota".freeze
  # Task 10: o nome do profissional do laudo externo.
  PROFESSIONAL = "Dra. Quartzelina Sigilosa".freeze
  # Task 11: quem retira (nome e documento) na retirada pela inscrição.
  COLLECTOR_NAME = "Joana Quartzolina".freeze
  COLLECTOR_DOCUMENT = "RGQZ98765".freeze
  # Task 14: o número do boletim de ocorrência da perda do aparelho.
  POLICE_REPORT = "BOQZ-447/2026".freeze
  SECRETS = [ CID10, STOMA, "MotivoSigilosoQuartzo", "Quartzelina", "Quartzolina", COLLECTOR_DOCUMENT, "BOQZ-447" ].freeze

  # Task 19: os marcadores do cenário de ponta a ponta. O CID marcado entra na
  # release de CID-10 de teste (é do diabetes; a estomia aceita qualquer um).
  CID = "E109".freeze
  CID_DESCRIPTION = "Diabetes mellitus insulino-dependente - sem complicacoes".freeze
  DIABETES_PROFILE = { "insulin_type" => "analog", "applications_per_day" => 2, "measurements_per_day" => 3 }.freeze
  OSTOMY_PROFILE = { "stoma_type" => "ileostomy" }.freeze
  # O perfil: o enum gravado, os valores da planilha (Q29) e as chaves.
  PROFILE_MARKERS = %w[ileostomy ileostomia analogica insulin_type stoma_type].freeze
  ENROLL_REASON = "Reservado SPX1 cota maior pela viagem longa".freeze
  DISPENSE_REASON = "Reservado SPX2 retirada antecipada da viagem".freeze
  # Só na devolução recusada (o motivo da devolução não é sigiloso: vai ao extrato).
  RETURN_REASON = "Reservado SPX3 embalagem trocada na entrega".freeze
  REPORT_PROFESSIONAL = "Dra. Turmalinda Laudeira".freeze
  REPORT_WORDS = %w[Turmalinda Laudeira].freeze
  WITHDRAWER_NAME = "Zuleidinha Coletorina Pimpinela".freeze
  WITHDRAWER_WORDS = %w[Zuleidinha Coletorina Pimpinela].freeze
  WITHDRAWER_DOCUMENT = "RGXQ55123".freeze
  POLICE = "BOXZ-8812/2026".freeze
  POLICE_MARKER = "BOXZ-8812".freeze
  BAG_SIGTAP = "0701050020".freeze
  # O CID, o perfil, o laudo e o motivo da consulta: só no eco do rascunho ao
  # autor e no detalhe da inscrição no prontuário.
  CLINICAL = [ CID, *PROFILE_MARKERS, *REPORT_WORDS, ENROLL_REASON ].freeze
  # Nunca em resposta nenhuma.
  ALWAYS = [ WITHDRAWER_DOCUMENT, DISPENSE_REASON, POLICE_MARKER ].freeze
  # Tudo o que é sigiloso (log, eventos, URL, recusas, banco).
  TEXTS = (CLINICAL + WITHDRAWER_WORDS + ALWAYS).freeze

  UUID = /\A\h{8}-\h{4}-\h{4}-\h{4}-\h{12}\z/
  UUID_IN_PATH = /\h{8}-\h{4}-\h{4}-\h{4}-\h{12}/
  # §9: os seis eventos do módulo e as chaves exatas de cada payload.
  PAYLOAD_KEYS = {
    "supply_enrollment.opened" => %w[supply_enrollment_id consultation_id user_id],
    "supply_enrollment.renewed" => %w[supply_enrollment_id consultation_id user_id],
    "supply_enrollment.closed" => %w[supply_enrollment_id consultation_id user_id],
    "supply_enrollment.inactivated" => %w[supply_enrollment_id],
    "device_loan.changed" => %w[device_loan_id status user_id],
    "supply_enrollment_import.applied" => %w[supply_enrollment_import_id user_id]
  }.freeze
  CONTRACT_EVENTS = PAYLOAD_KEYS.keys.freeze
  # Os vizinhos que o cenário dispara, só com ids (e um código fechado).
  NEIGHBOR_KEYS = {
    # 27a: a retirada pela inscrição e a devolução reaproveitam os da dispensação (§9).
    "dispensation.recorded" => %w[dispensation_id user_id],
    "dispensation.returned" => %w[dispensation_id user_id],
    # 19: a finalização da consulta que abre a inscrição, com o problema
    # avaliado no rascunho (o `kind` de PatientProblemEvent::KINDS) e o
    # fechamento do atendimento (o `outcome` de Attendance::OUTCOMES).
    "consultation.finalized" => %w[consultation_id attendance_id],
    "patient_problem.changed" => %w[patient_problem_id kind consultation_id],
    "attendance.closed" => %w[attendance_id outcome closed_by_user_id],
    # 24a: o apply da importação cria o paciente do par validado (Patients::Resolve).
    "patient.created" => %w[patient_id citizen_id],
    # 22: a linha BPA-I da bolsa (Billing::SupplyProductionJob → Billing::Record).
    "performed_procedure.recorded" => %w[performed_procedure_id source billable]
  }.freeze
  # 27a: as regras de cota e os modelos do comodato, pelo `subject`.
  SETTINGS_KEYS = { "supply_quota_rules" => %w[subject user_id], "device_models" => %w[subject device_model_id user_id] }.freeze
  # A trilha das leituras nominais (farmácia, prontuário e linha do tempo): só ids, o access e o person_ref.
  TRAIL_KEYS = %w[patient_id user_id access reason_code person_ref].freeze
  ALLOWED_EVENTS = (CONTRACT_EVENTS + NEIGHBOR_KEYS.keys + %w[pharmacy.settings_changed clinical_record.viewed]).freeze
  # R15: as únicas chaves de uma recusa 4xx.
  REFUSAL_KEYS = %w[error path problems feature].freeze
  # As chaves do corpo que o "Parameters:" do log mostra como [FILTERED].
  LOGGED_KEYS = %w[cid10 profile override_reason external_report collector override police_report_number file_base64].freeze
  # O eco do rascunho ao autor e o detalhe do prontuário: as únicas com o
  # CID, o perfil e o laudo (o motivo da consulta, só no eco).
  CLINICAL_ROUTES = { "PATCH /attendance/consultations/:id" => CLINICAL,
                      "GET /attendance/supply_enrollments/:id" => [ CID, *PROFILE_MARKERS, *REPORT_WORDS ] }.freeze
  # O <dispensation> (a retirada, a devolução e o histórico): o nome de quem retira, nunca o documento.
  DISPENSATION_ROUTES = [ "POST /pharmacy/supply_dispensations", "POST /pharmacy/returns", "GET /pharmacy/dispensations" ].freeze
  LIST_ROUTES = [ "GET /pharmacy/admin/supply_quota_rules", "GET /pharmacy/supply_enrollments", "GET /pharmacy/locations/:id/pharmacists",
                  "GET /pharmacy/device_loans", "GET /pharmacy/dispensations", "GET /pharmacy/supply_enrollment_imports/:id",
                  "GET /attendance/patients/:id/supply_enrollments", "GET /attendance/timeline" ].freeze

  # §9 e R18: os nomes de Platform.audit do módulo, num lugar só. O
  # `supply_dispensation.override_rejected` (Q24; nome aprovado pelo
  # coordenador) é o código errado da exceção, só com ids.
  AUDIT_NAMES = %w[supply_catalog.imported supply_dispensation.override_rejected].freeze
  MAINTENANCE_AUDIT_NAMES = %w[maintenance.supply_catalog.imported].freeze
  R18_NAMES = (AUDIT_NAMES + MAINTENANCE_AUDIT_NAMES).freeze
  MODULE_GLOBS = %w[
    app/**/supplies/**/*.rb app/**/supply_programs/**/*.rb app/**/supply_enrollment_imports/**/*.rb app/**/device_loans/**/*.rb
    app/**/device_models/**/*.rb app/models/supply_*.rb app/models/device_loan.rb app/models/device_model.rb
    app/controllers/pharmacy/supply_*_controller.rb app/controllers/pharmacy/device_*_controller.rb
    app/controllers/pharmacy/admin/supply_quota_rules_controller.rb app/controllers/pharmacy/admin/device_models_controller.rb
    app/controllers/pharmacy/location_pharmacists_controller.rb app/controllers/supply_enrollments_controller.rb
    app/commands/pharmacy/dispense_supplies.rb app/commands/billing/from_supply.rb app/jobs/billing/supply_production_job.rb
    app/graphql/maintenance/mutations/import_supply_catalog.rb app/graphql/maintenance/types/supply_*.rb
    app/services/timeline/sources/supply_enrollment_source.rb lib/supplies_crew.rb lib/tasks/supplies.rake
  ].freeze

  def self.cpf_forms(cpf) = [ cpf, "#{cpf[0, 3]}.#{cpf[3, 3]}.#{cpf[6, 3]}-#{cpf[9, 2]}" ]

  # A rota da resposta com os UUIDs no lugar de :id.
  def self.route(path) = path.gsub(UUID_IN_PATH, ":id")

  # Abaixo disto, o marcador só conta como token inteiro (sem letra nem dígito
  # colado): o CID (E109, 4 caracteres do alfabeto base64 e hexadecimal)
  # casaria por acaso com um trecho de texto cifrado ou de token. Os demais
  # marcadores têm 8 ou mais caracteres (64^-8 por posição) ou um caractere
  # fora do base64 (espaço, `_`, `-`).
  SHORT_MARKER = 8

  # Os segredos que o texto contém (bytes, com caixa).
  def self.found(text, secrets)
    haystack = text.to_s.b
    secrets.uniq.select do |secret|
      needle = secret.to_s.b
      needle.length < SHORT_MARKER ? haystack.match?(/(?<![A-Za-z0-9])#{Regexp.escape(needle)}(?![A-Za-z0-9])/n) : haystack.include?(needle)
    end
  end

  # Os códigos TOTP (seis dígitos) que o texto contém como número inteiro: sem
  # o limite, um código casaria com um trecho de UUID por acaso.
  def self.codes_in(text, codes) = codes.uniq.select { |code| text.to_s.b.match?(/(?<!\h)#{code}(?!\h)/) }

  # As chaves aceitas de um evento (pharmacy.settings_changed, pelo subject).
  def self.key_sets(name) = name == "pharmacy.settings_changed" ? SETTINGS_KEYS.values : [ PAYLOAD_KEYS.merge(NEIGHBOR_KEYS).fetch(name) ]

  # Todos os valores-folha de um JSON, em qualquer profundidade.
  def self.leaves_of(value)
    case value
    when Hash then value.values.flat_map { |inner| leaves_of(inner) }
    when Array then value.flat_map { |inner| leaves_of(inner) }
    else [ value ]
    end
  end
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

  # Task 10: a inscrição pela farmácia com o laudo externo. O CID, o perfil e
  # o nome do profissional do laudo nunca vão para o log nem para o payload
  # dos eventos (opened e a trilha); a lista da farmácia não traz o CID.
  it "farmácia: o POST do laudo fora do log e dos eventos; a lista sem o CID" do
    farmacia = unit_location!(unit)
    pharmacist = pharmacy_staff!(farmacia, "pharmacist")
    report = { "professional_name" => SuppliesSecrecy::PROFESSIONAL, "council" => "COREN", "council_state" => "PR", "council_number" => "98765",
               "issued_on" => Time.zone.today.iso8601 }
    sign_in_as(pharmacist)
    log = capture_log do
      json_post "/pharmacy/supply_enrollments", location_id: farmacia.id, patient_id: draft.patient_id, program: "ostomy", cid10: SuppliesSecrecy::CID10,
                                                profile: { "stoma_type" => SuppliesSecrecy::STOMA }, preferred_unit_id: unit.id,
                                                valid_until: (Time.zone.today >> 3).iso8601, external_report: report
      expect(response).to have_http_status(:created)
      absent!(response.body)
    end
    expect(log).to include("Pharmacy::SupplyEnrollmentsController#create", "INSERT INTO \"supply_enrollments\"")
    absent!(log)
    expect(DomainEvent.where(name: %w[supply_enrollment.opened clinical_record.viewed]).count).to eq(2)
    absent!(payloads)
    expect(SupplyEnrollment.sole).to have_attributes(cid10: SuppliesSecrecy::CID10, external_report: report, origin: "external_report")

    log = capture_log do
      get "/pharmacy/supply_enrollments?patient_id=#{draft.patient_id}"
      expect(response).to have_http_status(:ok)
      expect(json_body["items"].size).to eq(1)
      absent!(response.body)
    end
    absent!(log)
    absent!(payloads)
  end

  # Task 11: a retirada pelo auxiliar, por terceiro, acima da cota com o
  # código do farmacêutico. Nome e documento de quem retira, o motivo da
  # exceção e o código TOTP nunca no log nem nos eventos; a resposta traz só
  # o nome de quem retira.
  it "retirada: coletor, motivo da exceção e o código TOTP fora do log e dos eventos; a resposta só com o nome" do
    # Task 13 (D12): a bolsa só sai no ponto de estomia (nunca a UBS).
    farmacia = unit_location!(HealthUnit.create!(name: "Ambulatório de Estomia", kind: "other", ostomy_service: true))
    pharmacist = step_up_enrolled!(pharmacy_staff!(farmacia, "pharmacist"))
    assistant = pharmacy_staff!(farmacia, "pharmacy_assistant")
    bag = supply_item!(group: "ostomy_bag")
    lot = supply_lot!(farmacia, item: bag, quantity: "200")
    enrollment = supply_enrollment!(patient: Patient.find(draft.patient_id), program: "ostomy",
                                    quotas: [ { "rule_id" => nil, "group" => "ostomy_bag", "quantity" => 60, "period_days" => 30 } ])
    code = ROTP::TOTP.new(pharmacist.reload.otp_secret).now
    sign_in_as(assistant)
    log = capture_log do
      json_post "/pharmacy/supply_dispensations", location_id: farmacia.id, enrollment_id: enrollment.id,
                                                  items: [ { supply_catalog_item_id: bag.id, lot_id: lot.id, quantity: "90" } ],
                                                  collector: { name: SuppliesSecrecy::COLLECTOR_NAME, document: SuppliesSecrecy::COLLECTOR_DOCUMENT },
                                                  override: { reason: SuppliesSecrecy::REASON, pharmacist_user_id: pharmacist.id, code: code }
      expect(response).to have_http_status(:created)
      expect(json_body["collector"]).to eq("name" => SuppliesSecrecy::COLLECTOR_NAME)
      expect(response.body).not_to include(SuppliesSecrecy::COLLECTOR_DOCUMENT, "MotivoSigilosoQuartzo")
    end
    expect(log).to include("Pharmacy::SupplyDispensationsController#create", "INSERT INTO \"dispensations\"", "INSERT INTO \"dispensation_items\"")
    absent!(log)
    expect(log).not_to include("\"#{code}\"")
    expect(log.lines.grep(/Parameters:/).join).not_to include(code)
    expect(DomainEvent.where(name: "dispensation.recorded").count).to eq(1)
    absent!(payloads)
    expect(payloads).not_to include(code)
    expect(Dispensation.sole).to have_attributes(collector_name: SuppliesSecrecy::COLLECTOR_NAME, collector_document: SuppliesSecrecy::COLLECTOR_DOCUMENT)
    expect(DispensationItem.sole).to have_attributes(quota_override_reason: SuppliesSecrecy::REASON, override_by_user_id: pharmacist.id)
  end

  # Task 14: a perda do aparelho em comodato. O boletim nunca vai para o log,
  # para o evento nem para a resposta; a lista por unidade não traz o nome do
  # paciente nem o boletim.
  it "comodato: o boletim da perda fora do log e do evento; a lista por unidade sem o nome do paciente nem o boletim" do
    farmacia = unit_location!(unit)
    pharmacist = pharmacy_staff!(farmacia, "pharmacist")
    patient = Patient.find(draft.patient_id)
    loan = device_loan!(patient: patient, health_unit: unit)
    sign_in_as(pharmacist)
    log = capture_log do
      json_post "/pharmacy/device_loans/#{loan.id}/loss", location_id: farmacia.id, expected_version: 1, police_report_number: SuppliesSecrecy::POLICE_REPORT
      expect(response).to have_http_status(:ok)
      absent!(response.body)
    end
    expect(log).to include("Pharmacy::DeviceLoansController#loss", "UPDATE \"device_loans\"")
    absent!(log)
    expect(DomainEvent.where(name: "device_loan.changed").sole.payload.keys).to match_array(%w[device_loan_id status user_id])
    absent!(payloads)
    expect(loan.reload).to have_attributes(status: "lost", police_report_number: SuppliesSecrecy::POLICE_REPORT)

    log = capture_log do
      get "/pharmacy/device_loans?health_unit_id=#{unit.id}"
      expect(response).to have_http_status(:ok)
      expect(json_body["items"].sole["id"]).to eq(loan.id)
      absent!(response.body)
      expect(response.body).not_to include(patient.full_name, "full_name", "police_report")
    end
    absent!(log)
    expect(loan.inspect).not_to include("BOQZ-447")
  end

  # Task 16 (D14; Q12): a planilha dos pacientes atuais. O CPF, o CNS, o CID e
  # o perfil nunca vão para o log, para os eventos, para as linhas gravadas nem
  # para o relatório; o arquivo fica cifrado e é apagado no apply.
  it "importação: o upload e o apply sem CPF, CNS, CID nem perfil no log, nos eventos, nas linhas e no relatório" do
    unit.update!(cnes: "2384299")
    patient = Patient.find(draft.patient_id).tap { |found| found.update!(cns: valid_cns(971)) }
    pair = verified_citizen!(72)
    header = SupplyEnrollmentImports::Reader::HEADER.join(";")
    csv = [ header,
            [ "estomia", patient.cpf, patient.cns, SuppliesSecrecy::CID10, "", "", "", "ileostomia", (Time.zone.today >> 3).iso8601, "2384299" ].join(";"),
            [ "estomia", pair.cpf, "", SuppliesSecrecy::CID10, "", "", "", "ileostomia", (Time.zone.today >> 3).iso8601, "2384299" ].join(";") ]
          .join("\r\n") + "\r\n"
    # Q29: o valor da planilha (em português) e o enum gravado (SuppliesSecrecy::STOMA) também.
    identifiers = [ patient.cpf, patient.cns, pair.cpf, "ileostomia" ]
    stepped_up!(pharmacy_admin!)

    log = capture_log do
      json_post "/pharmacy/supply_enrollment_imports", file_base64: Base64.strict_encode64(csv)
      expect(response).to have_http_status(:created)
      absent!(response.body)
      json_post "/pharmacy/supply_enrollment_imports/#{json_body['id']}/apply", expected_version: 2
      expect(response).to have_http_status(:ok)
      absent!(response.body)
      identifiers.each { |identifier| expect(response.body).not_to include(identifier) }
    end
    import = SupplyEnrollmentImport.sole
    expect(log).to include("Pharmacy::SupplyEnrollmentImportsController#apply", "INSERT INTO \"supply_enrollments\"")
    absent!(log)
    identifiers.each { |identifier| expect(log).not_to include(identifier) }
    expect(DomainEvent.where(name: %w[supply_enrollment_import.applied supply_enrollment.opened]).count).to eq(3)
    absent!(payloads)
    identifiers.each { |identifier| expect(payloads).not_to include(identifier) }
    stored = [ import.report.to_json, SupplyEnrollmentImportRow.all.map(&:attributes).to_json, import.inspect ].join("\n")
    absent!(stored)
    identifiers.each { |identifier| expect(stored).not_to include(identifier) }
    expect(import).to have_attributes(status: "applied", file_data: nil)
    expect(SupplyEnrollment.where(origin: "import").pluck(:cid10).uniq).to eq([ SuppliesSecrecy::CID10 ])
  end
end

RSpec.describe "Sigilo dos insumos — cenário de ponta a ponta", type: :request do
  include ActiveSupport::Testing::TimeHelpers

  # Métodos, e não let: o cenário roda no seed_once (before(:context)).
  def secrecy = SuppliesSecrecy
  def now = Time.zone.local(2026, 11, 25, 10)

  after { travel_back }

  # A linha da cidade de teste no Current, com bloco (nunca Current.city
  # solto): a requisição reseta o Current ao fim, e o preparo e a leitura
  # decifrada entre requisições leem a cidade.
  def in_city(&) = Current.set(city: City.find_by!(slug: TEST_CITY_A.slug), &)

  # A release de CID-10 de teste com o CID marcado. O trigger da plataforma
  # congela a release ativa: o código entra antes da ativação.
  def cid10_marker_release!
    raise "release cid10 ativa antes do cenário" if TerminologyRelease.active.exists?(kind: "cid10")

    release = TerminologyRelease.create!(kind: "cid10", version: "2008", source_sha256: "d" * 64, imported_by: "rspec", imported_at: Time.current,
                                         status: "importing")
    ClinicalRecordHelpers::CID10.merge(secrecy::CID => [ secrecy::CID_DESCRIPTION, nil ]).each do |code, (description, sex)|
      Cid10Code.create!(release: release, code: code, description: description, sex_restriction: sex)
    end
    release.update!(status: "active", activated_at: Time.current)
  end

  # A release SIGTAP da competência com o código da bolsa como BPA-I ("02"),
  # o molde do from_supply_spec (Task 13).
  def sigtap_bag_release!
    release = TerminologyRelease.create!(kind: "sigtap", version: now.strftime("%Y%m"), source_sha256: "e" * 64, imported_by: "rspec",
                                         imported_at: Time.current, status: "importing")
    ClinicalRecordHelpers::SIGTAP.each { |code, name| SigtapProcedure.create!(release: release, code: code, name: name) }
    SigtapProcedure.create!(release: release, code: secrecy::BAG_SIGTAP, name: "EQUIPAMENTO COLETOR PARA ESTOMIA", max_quantity: 60)
    SigtapProcedureInstrument.create!(release: release, procedure_code: secrecy::BAG_SIGTAP, instrument_code: "02", instrument_name: "BPA 02")
    release.update!(status: "active", activated_at: Time.current)
  end

  # O texto da coluna como está no banco (SQL cru, sem o encrypts).
  def raw(model, column, id) = model.connection.select_value(model.sanitize_sql([ "SELECT #{column} FROM #{model.table_name} WHERE id = ?", id ]))

  # Cenário completo pelas rotas, com o log capturado, toda resposta guardada
  # (rota, URL, status e corpo) e as recusas forçadas.
  def secrecy_scenario!
    s = secrecy
    travel_to(now)
    city = supplies_city!
    maintainer = ledi_maintainer!
    [ SupplyPrograms::Gate::KEY, "procedure_billing", "patient_timeline" ].each do |key|
      Platform::Features.set!(city: city, key: key, enabled: true, maintainer: maintainer)
    end
    CityCatalog.reset_cache!
    ciap2_release!
    cid10_marker_release!
    sigtap_bag_release!
    city_profile!
    today = Time.zone.today

    # A consulta na UBS; a farmácia no ponto de estomia (a bolsa só sai nele,
    # D12), com a enfermeira responsável (a linha BPA-I).
    unit = create_unit("UBS Sigilo dos Insumos")
    doctor = doctor!(unit)
    point = HealthUnit.create!(name: "Ambulatorio de Estomia do Sigilo", kind: "other", cnes: billing_cnes, ostomy_service: true)
    farmacia = unit_location!(point)
    nurse = screener!(point, cbo: "223505")
    point.update!(ostomy_responsible_professional: nurse.professional)
    pharmacist = step_up_enrolled!(pharmacy_staff!(farmacia, "pharmacist"))
    assistant = pharmacy_staff!(farmacia, "pharmacy_assistant")
    admin = pharmacy_admin!
    strip = supply_item!(group: "glucose_strip")
    bag = supply_item!(group: "ostomy_bag", sigtap_code: s::BAG_SIGTAP)
    strip_lot = supply_lot!(farmacia, item: strip, quantity: "500")
    bag_lot = supply_lot!(farmacia, item: bag, quantity: "200")
    citizen = verified_citizen!(41)
    draft = started_consultation!(unit: unit, doctor: doctor, citizen: citizen)
    patient = draft.patient
    patient.update!(cns: valid_cns(4101))
    # A planilha: um paciente com CPF e CNS, um par validado sem paciente e um
    # CPF que ninguém tem; o descarte, outro par.
    csv_patient = registry_patient!.tap { |found| found.update!(cns: valid_cns(4102)) }
    csv_pair = verified_citizen!(42)
    discard_pair = verified_citizen!(43)
    unknown_cpf = valid_cpf(9_941)
    header = SupplyEnrollmentImports::Reader::HEADER.join(";")
    csv_lines = [
      [ "diabetes", csv_patient.cpf, csv_patient.cns, s::CID, "analogica", "2", "3", "", (today >> 6).iso8601, point.cnes ],
      [ "estomia", csv_pair.cpf, "", s::CID, "", "", "", "ileostomia", (today >> 3).iso8601, point.cnes ],
      [ "diabetes", unknown_cpf, "", s::CID, "nph", "2", "3", "", (today >> 6).iso8601, point.cnes ],
      [ "diabetes", discard_pair.cpf, "", s::CID, "regular", "1", "2", "", (today >> 6).iso8601, point.cnes ]
    ].map { |row| row.join(";") }
    bad_line = "Fulana;#{csv_pair.cpf}"
    files = [ ([ header ] + csv_lines.first(3)).join("\r\n") + "\r\n", ([ header ] + csv_lines.last(1)).join("\r\n") + "\r\n",
              "nome;cpf\r\n#{bad_line}\r\n" ]
    encoded = files.map { |bytes| Base64.strict_encode64(bytes) }

    responses = []
    refusals = []
    ids = {}
    raw_files = []
    send_request = lambda do |verb, path, payload|
      if verb == :get
        get(path)
      else
        public_send(verb, path, params: payload.to_json, headers: { "CONTENT_TYPE" => "application/json" })
      end
      responses << { verb: verb, path: request.path, url: request.fullpath, route: "#{verb.to_s.upcase} #{s.route(request.path)}",
                     status: response.status, raw: response.body.dup, media_type: response.media_type }
    end
    req = lambda do |verb, path, payload = {}|
      send_request.(verb, path, payload)
      raise "#{verb} #{path} → #{response.status} #{response.body}" unless response.successful?

      response.media_type == "application/json" && response.body.present? ? JSON.parse(response.body) : response.body
    end
    refuse = lambda do |label, verb, path, payload, status:, sent:|
      send_request.(verb, path, payload)
      raise "#{label}: #{path} → #{response.status} #{response.body}" unless response.status == status

      refusals << { label: label, status: response.status, raw: response.body.dup, json: JSON.parse(response.body), sent: Array(sent) }
    end
    # Preparo no meio do cenário (o atendimento novo): os eventos dele não são do cenário.
    setup_events = DomainEvent.pluck(:id)
    setup = lambda do |&work|
      before = DomainEvent.pluck(:id)
      result = in_city(&work)
      setup_events.concat(DomainEvent.pluck(:id) - before)
      result
    end
    platform_events_before = PlatformEvent.pluck(:id)

    log = capture_log do
      # 1. As regras de cota dos dois programas e o modelo do comodato (municipal_admin com step-up).
      stepped_up!(admin)
      ids[:rules] = req.(:put, "/pharmacy/admin/supply_quota_rules",
                         { program: "diabetes", expected_version: 0,
                           rules: [ { group: "glucose_strip", kind: "per_prescription", factor_field: "measurements_per_day" } ] })["rules"].map { |rule| rule["id"] }
      req.(:put, "/pharmacy/admin/supply_quota_rules",
           { program: "ostomy", expected_version: 0, rules: [ { group: "ostomy_bag", kind: "fixed", quantity: 60 } ] })
      req.(:get, "/pharmacy/admin/supply_quota_rules?program=diabetes")
      ids[:model] = req.(:post, "/pharmacy/admin/device_models", { name: "Glicosimetro do Sigilo", kind: "glucometer", supplier: "Fornecedor X",
                                                                   compatible_supply_catalog_item_id: strip.id, active: true }).fetch("id")

      # 2. A inscrição de diabetes na consulta, com a exceção de cota: o CID fora
      #    do programa recusado, o rascunho aceito e a finalização.
      sign_in_as(doctor)
      line = { "action" => "open", "program" => "diabetes", "cid10" => s::CID, "profile" => s::DIABETES_PROFILE,
               "valid_until" => (today >> 6).iso8601, "preferred_unit_id" => point.id,
               "quota_overrides" => [ { "group" => "glucose_strip", "quantity" => 120 } ], "override_reason" => s::ENROLL_REASON }
      refuse.(:cid_not_in_program, :patch, "/attendance/consultations/#{draft.id}", draft_body.merge("supply_programs" => [ line.merge("cid10" => "N390") ]),
              status: 422, sent: [ s::ENROLL_REASON, "N390" ])
      ids[:draft] = req.(:patch, "/attendance/consultations/#{draft.id}", draft_body.merge("supply_programs" => [ line ]))
      # rotasaude/api#198 (aceito pelo coordenador): só enquanto rascunho, o bloco fica em claro em draft_items.
      ids[:draft_items_before] = raw(Consultation, "draft_items", draft.id)
      req.(:post, "/attendance/consultations/#{draft.id}/finalize", { outcome: { outcome: "discharged" } })
      ids[:diabetes] = SupplyEnrollment.find_by!(patient_id: patient.id, program: "diabetes").id

      # 3. A inscrição de estomia pelo laudo externo, na farmácia: a validade
      #    longa recusada, depois o aceite; as leituras da farmácia.
      sign_in_as(pharmacist)
      report = { "professional_name" => s::REPORT_PROFESSIONAL, "council" => "COREN", "council_state" => "PR", "council_number" => "98765",
                 "issued_on" => today.iso8601 }
      external = { location_id: farmacia.id, patient_id: patient.id, program: "ostomy", cid10: s::CID, profile: s::OSTOMY_PROFILE,
                   preferred_unit_id: point.id, valid_until: (today >> 3).iso8601, external_report: report }
      refuse.(:invalid_validity, :post, "/pharmacy/supply_enrollments", external.merge(valid_until: (today >> 5).iso8601), status: 422,
              sent: [ s::CID, *s::REPORT_WORDS, *s::OSTOMY_PROFILE.values ])
      ids[:ostomy] = req.(:post, "/pharmacy/supply_enrollments", external).fetch("id")
      req.(:get, "/pharmacy/supply_enrollments?patient_id=#{patient.id}")
      req.(:get, "/pharmacy/locations/#{farmacia.id}/pharmacists")

      # 4. As tiras pelo auxiliar, por terceiro, acima da cota (120): a exceção
      #    com o código errado recusada, depois com o TOTP do farmacêutico.
      sign_in_as(assistant)
      code = ROTP::TOTP.new(pharmacist.reload.otp_secret).now
      wrong = format("%06d", (code.to_i + 1) % 1_000_000)
      ids[:codes] = [ code, wrong ]
      withdrawal = lambda do |override_code|
        { location_id: farmacia.id, enrollment_id: ids[:diabetes], items: [ { supply_catalog_item_id: strip.id, lot_id: strip_lot.id, quantity: "130" } ],
          collector: { name: s::WITHDRAWER_NAME, document: s::WITHDRAWER_DOCUMENT },
          override: { reason: s::DISPENSE_REASON, pharmacist_user_id: pharmacist.id, code: override_code } }
      end
      refuse.(:override_code_invalid, :post, "/pharmacy/supply_dispensations", withdrawal.(wrong), status: 422,
              sent: [ *s::WITHDRAWER_WORDS, s::WITHDRAWER_DOCUMENT, s::DISPENSE_REASON ])
      ids[:strips] = req.(:post, "/pharmacy/supply_dispensations", withdrawal.(code))

      # 5. A devolução de parte das tiras.
      ids[:returned] = req.(:post, "/pharmacy/returns", { location_id: farmacia.id, dispensation_item_id: ids[:strips]["items"].sole["id"], quantity: "10",
                                                          reason: "Paciente trocou de aparelho e devolveu tiras" })

      # 6. A bolsa pelo farmacêutico, com o procedure_billing ligado; a
      #    devolução da bolsa recusada; o consumidor do dispensation.recorded
      #    (Billing::SupplyProductionJob), como a fila faria.
      sign_in_as(pharmacist)
      ids[:bags] = req.(:post, "/pharmacy/supply_dispensations",
                        { location_id: farmacia.id, enrollment_id: ids[:ostomy], items: [ { supply_catalog_item_id: bag.id, lot_id: bag_lot.id, quantity: "20" } ] })
      refuse.(:ostomy_return_not_allowed, :post, "/pharmacy/returns",
              { location_id: farmacia.id, dispensation_item_id: ids[:bags]["items"].sole["id"], quantity: "5", reason: s::RETURN_REASON },
              status: 422, sent: [ s::RETURN_REASON ])
      DomainEvent.where(name: "dispensation.recorded").where.not(id: setup_events).find_each do |event|
        Billing::SupplyProductionJob.perform_now(event_id: event.id, event_name: event.name, city_slug: TEST_CITY_A.slug, payload: event.payload)
      end

      # 7. O comodato: o empréstimo pelo auxiliar; a perda com a versão velha
      #    recusada, depois com o boletim; as listas por unidade e nominal e o
      #    histórico de retiradas.
      sign_in_as(assistant)
      ids[:loan] = req.(:post, "/pharmacy/device_loans", { location_id: farmacia.id, patient_id: patient.id, device_model_id: ids[:model],
                                                           serial_number: "GS-4101", term_accepted: true }).fetch("id")
      sign_in_as(pharmacist)
      loss = { location_id: farmacia.id, police_report_number: s::POLICE }
      refuse.(:device_loan_changed, :post, "/pharmacy/device_loans/#{ids[:loan]}/loss", loss.merge(expected_version: 7), status: 409, sent: [ s::POLICE_MARKER ])
      req.(:post, "/pharmacy/device_loans/#{ids[:loan]}/loss", loss.merge(expected_version: 1))
      req.(:get, "/pharmacy/device_loans?health_unit_id=#{point.id}")
      req.(:get, "/pharmacy/device_loans?patient_id=#{patient.id}")
      req.(:get, "/pharmacy/dispensations?patient_id=#{patient.id}")
      req.(:get, "/pharmacy/supply_enrollments?patient_id=#{patient.id}")

      # 8. A importação (municipal_admin com step-up): o arquivo fora do modelo
      #    recusado; o upload, a leitura e o apply; outro upload e o descarte.
      stepped_up!(admin)
      refuse.(:invalid_file, :post, "/pharmacy/supply_enrollment_imports", { file_base64: encoded[2] }, status: 422, sent: [ csv_pair.cpf, encoded[2] ])
      ids[:import] = req.(:post, "/pharmacy/supply_enrollment_imports", { file_base64: encoded[0] }).fetch("id")
      raw_files << raw(SupplyEnrollmentImport, "file_data", ids[:import])
      req.(:get, "/pharmacy/supply_enrollment_imports/#{ids[:import]}")
      req.(:get, "/pharmacy/supply_enrollment_imports/template.csv")
      ids[:applied] = req.(:post, "/pharmacy/supply_enrollment_imports/#{ids[:import]}/apply", { expected_version: 2 })
      ids[:discard] = req.(:post, "/pharmacy/supply_enrollment_imports", { file_base64: encoded[1] }).fetch("id")
      raw_files << raw(SupplyEnrollmentImport, "file_data", ids[:discard])
      ids[:discarded] = req.(:post, "/pharmacy/supply_enrollment_imports/#{ids[:discard]}/discard", { expected_version: 2 })

      # 9. O prontuário, num atendimento novo do mesmo paciente: o painel
      #    (lista e os dois detalhes) e a linha do tempo.
      attendance = setup.call { consulting_attendance!(unit, citizen: citizen.reload, doctor: doctor) }
      sign_in_as(doctor)
      req.(:get, "/attendance/patients/#{patient.id}/supply_enrollments")
      ids[:diabetes_detail] = req.(:get, "/attendance/supply_enrollments/#{ids[:diabetes]}")
      ids[:ostomy_detail] = req.(:get, "/attendance/supply_enrollments/#{ids[:ostomy]}")
      ids[:timeline] = req.(:get, "/attendance/timeline?#{{ attendance_id: attendance.id, kinds: %w[supply_enrollment dispensation] }.to_query}")

      # 10. A inativação em 180 dias: o relógio anda 181 dias e volta.
      travel_to(now + 181.days)
      SupplyPrograms::InactivateJob.perform_now
      travel_to(now)
    end

    # As colunas cifradas: o texto no banco (SQL cru) e o decifrado (o controle).
    strip_dispensation = ids[:strips]["id"]
    strip_item = ids[:strips]["items"].sole["id"]
    imported = SupplyEnrollment.where(origin: "import").order(:program).pluck(:id)
    cells = [
      [ SupplyEnrollment, "cid10", ids[:diabetes] ], [ SupplyEnrollment, "profile", ids[:diabetes] ],
      [ SupplyEnrollment, "override_reason", ids[:diabetes] ], [ SupplyEnrollment, "cid10", ids[:ostomy] ],
      [ SupplyEnrollment, "profile", ids[:ostomy] ], [ SupplyEnrollment, "external_report", ids[:ostomy] ],
      *imported.flat_map { |id| [ [ SupplyEnrollment, "cid10", id ], [ SupplyEnrollment, "profile", id ] ] },
      [ Dispensation, "collector_name", strip_dispensation ], [ Dispensation, "collector_document", strip_dispensation ],
      [ DispensationItem, "quota_override_reason", strip_item ], [ DeviceLoan, "police_report_number", ids[:loan] ]
    ].map do |model, column, id|
      { cell: "#{model.table_name}.#{column}", id: id, raw: raw(model, column, id), plain: in_city { model.find(id).public_send(column) } }
    end

    ids[:pharmacist] = pharmacist.id
    ids[:assistant] = assistant.id
    ids[:farmacia] = farmacia.id
    ids[:city] = city.id
    ids[:consultation] = draft.id
    ids[:draft_items_after] = raw(Consultation, "draft_items", draft.id)

    { ids: ids, log: log, responses: responses, refusals: refusals, setup_events: setup_events, cells: cells, raw_files: raw_files,
      file_data: [ raw(SupplyEnrollmentImport, "file_data", ids[:import]), raw(SupplyEnrollmentImport, "file_data", ids[:discard]) ],
      platform_events: PlatformEvent.where.not(id: platform_events_before).map { |event| [ event.name, event.payload ] }, encoded: encoded, csv_lines: csv_lines + [ bad_line ],
      patient_id: patient.id, imported: imported,
      people: [ patient, csv_patient ].flat_map { |person| [ *s.cpf_forms(person.cpf), person.cns ] } +
              [ csv_pair.cpf, discard_pair.cpf, unknown_cpf ].flat_map { |cpf| s.cpf_forms(cpf) } }
  end

  describe "cenário" do
    # O cenário roda uma vez por arquivo (api#159); cada exemplo parte do
    # estado que ele deixou. O before(type: :request) do harness não roda
    # aqui: o host vem à mão.
    seed_once do
      use_test_city_host!
      @scenario = secrecy_scenario!
    ensure
      travel_back
    end
    let(:scenario) { @scenario }
    let(:ids) { scenario[:ids] }
    let(:people) { scenario[:people] }
    let(:codes) { scenario[:ids][:codes] }
    # O arquivo: o base64 enviado e as linhas de dados (o cabeçalho é o do modelo, template.csv).
    let(:csv_content) { scenario[:encoded] + scenario[:csv_lines] }
    let(:everything) { secrecy::TEXTS + people + csv_content }
    let(:events) { DomainEvent.where.not(id: scenario[:setup_events]).order(:occurred_at, :created_at).to_a }
    let(:responses) { scenario[:responses] }

    it "percorreu o cenário inteiro (controle positivo)" do
      expect(scenario[:refusals].map { |r| r[:label] })
        .to eq(%i[cid_not_in_program invalid_validity override_code_invalid ostomy_return_not_allowed device_loan_changed invalid_file])
      # Os marcadores chegaram ao banco pelas rotas: decifrados, são os enviados.
      plain = scenario[:cells].to_h { |cell| [ [ cell[:cell], cell[:id] ], cell[:plain] ] }
      expect(plain[[ "supply_enrollments.cid10", ids[:diabetes] ]]).to eq(secrecy::CID)
      expect(plain[[ "supply_enrollments.profile", ids[:diabetes] ]]).to eq(secrecy::DIABETES_PROFILE)
      expect(plain[[ "supply_enrollments.override_reason", ids[:diabetes] ]]).to eq(secrecy::ENROLL_REASON)
      expect(plain[[ "supply_enrollments.cid10", ids[:ostomy] ]]).to eq(secrecy::CID)
      expect(plain[[ "supply_enrollments.profile", ids[:ostomy] ]]).to eq(secrecy::OSTOMY_PROFILE)
      expect(plain[[ "supply_enrollments.external_report", ids[:ostomy] ]]).to include("professional_name" => secrecy::REPORT_PROFESSIONAL)
      expect(scenario[:imported].size).to eq(2)
      scenario[:imported].each { |id| expect(plain[[ "supply_enrollments.cid10", id ]]).to eq(secrecy::CID) }
      expect(scenario[:imported].map { |id| plain[[ "supply_enrollments.profile", id ]] })
        .to contain_exactly(include("insulin_type" => "analog"), { "stoma_type" => "ileostomy" })
      expect(plain.values_at(*%w[collector_name collector_document].map { |c| [ "dispensations.#{c}", ids[:strips]["id"] ] }))
        .to eq([ secrecy::WITHDRAWER_NAME, secrecy::WITHDRAWER_DOCUMENT ])
      expect(plain[[ "dispensation_items.quota_override_reason", ids[:strips]["items"].sole["id"] ]]).to eq(secrecy::DISPENSE_REASON)
      expect(plain[[ "device_loans.police_report_number", ids[:loan] ]]).to eq(secrecy::POLICE)

      # O fluxo: a exceção do auxiliar com o farmacêutico, a devolução, a bolsa
      # faturada com o CID da inscrição, a perda, a importação e a inativação.
      expect(DispensationItem.find(ids[:strips]["items"].sole["id"])).to have_attributes(quantity: 130, override_by_user_id: be_present)
      expect(ids[:returned]["items"].sole["returned_total"]).to eq("10.00")
      expect(PerformedProcedure.where(source: "supply").sole)
        .to have_attributes(dispensation_item_id: ids[:bags]["items"].sole["id"], cid10: secrecy::CID, sigtap_code: secrecy::BAG_SIGTAP, quantity: 20)
      expect(DeviceLoan.find(ids[:loan]).status).to eq("lost")
      expect(ids[:applied]).to include("status" => "applied")
      expect(ids[:applied]["report"]).to include("rows_applied" => 2, "rows_error" => 1)
      expect(ids[:discarded]).to include("status" => "discarded")
      expect(SupplyEnrollment.where(id: [ ids[:diabetes], ids[:ostomy], *scenario[:imported] ]).pluck(:status).uniq).to eq([ "inactive" ])
      expect(ids[:timeline]["entries"].map { |entry| entry["kind"] }).to include("supply_enrollment", "dispensation")
      # O detalhe do prontuário é a leitura que traz o CID, o perfil e o laudo.
      expect(ids[:diabetes_detail]).to include("cid10" => secrecy::CID, "profile" => secrecy::DIABETES_PROFILE)
      expect(ids[:ostomy_detail]["external_report"]).to include("professional_name" => secrecy::REPORT_PROFESSIONAL)
      expect(ids[:draft]["supply_programs"].sole).to include("cid10" => secrecy::CID, "override_reason" => secrecy::ENROLL_REASON)
      expect(responses.size).to be > 30
    end

    # §9: os eventos do módulo ⊂ Supplies::Catalog::DOMAIN_EVENTS, mais os
    # vizinhos que o cenário dispara; cada payload só com as chaves da lista,
    # só ids (e o código fechado de cada vizinho).
    it "os eventos ⊂ o catálogo do módulo + dispensação, devolução, parâmetros, consulta, paciente, BPA e trilha; só ids" do
      expect(secrecy::CONTRACT_EVENTS).to match_array(Supplies::Catalog::DOMAIN_EVENTS)
      expect(events.map(&:name).uniq - secrecy::ALLOWED_EVENTS).to be_empty
      expect(events.map(&:name).uniq).to include("supply_enrollment.opened", "supply_enrollment.inactivated", "device_loan.changed",
                                                  "supply_enrollment_import.applied", "dispensation.recorded", "dispensation.returned",
                                                  "pharmacy.settings_changed", "consultation.finalized", "performed_procedure.recorded",
                                                  "clinical_record.viewed")

      events.each do |event|
        keys = event.payload.keys
        case event.name
        when "clinical_record.viewed" then expect(keys - secrecy::TRAIL_KEYS).to be_empty, "trilha #{keys}"
        when "pharmacy.settings_changed" then expect(keys).to match_array(secrecy::SETTINGS_KEYS.fetch(event.payload["subject"])), keys.to_s
        else expect(keys).to match_array(secrecy.key_sets(event.name).sole), "#{event.name} publica #{keys}"
        end
        event.payload.each do |key, value|
          case key
          when "subject" then expect(value).to be_in(secrecy::SETTINGS_KEYS.keys)
          when "status" then expect(value).to be_in(Supplies::Catalog::LOAN_STATUSES)
          when "source" then expect(value).to eq("supply")
          when "billable" then expect(value).to be_in([ true, false ])
          when "kind" then expect(value).to be_in(PatientProblemEvent::KINDS)
          when "outcome" then expect(value).to be_in(Attendance::OUTCOMES)
          when "access" then expect(value).to be_in(%w[pharmacy in_context timeline])
          when "reason_code" then expect(value).to be_nil
          when "person_ref" then expect(value).to eq("patient:#{event.payload['patient_id']}")
          when "consultation_id" then expect(value.nil? || value.match?(secrecy::UUID)).to be(true), "#{event.name}.#{key}"
          else expect(value.to_s).to match(secrecy::UUID), "#{event.name}.#{key}"
          end
        end
      end

      payloads = events.map { |event| [ event.name, event.payload ] }.to_json
      expect(secrecy.found(payloads, everything)).to be_empty
      expect(events.flat_map { |event| secrecy.leaves_of(event.payload) }.map(&:to_s) & codes).to be_empty
    end

    it "o log do cenário não tem CID, perfil, laudo, quem retira, os motivos, o boletim, CPF, CNS, o arquivo nem o código TOTP" do
      log = scenario[:log]
      # Controle: a captura viu as rotas, os jobs e o filtro agiu.
      expect(log).to include("ConsultationsController#update", "Pharmacy::SupplyEnrollmentsController#create", "Pharmacy::SupplyDispensationsController#create",
                             "Pharmacy::ReturnsController#create", "Pharmacy::DeviceLoansController#loss", "Pharmacy::SupplyEnrollmentImportsController#apply",
                             "SupplyEnrollmentsController#show", "INSERT INTO \"performed_procedures\"", "UPDATE \"supply_enrollments\"", "[FILTERED]")
      expect(secrecy.found(log, everything)).to be_empty
      codes.each { |code| expect(log).not_to include("\"#{code}\"") }
      expect(secrecy.codes_in(log.lines.grep(/Parameters:/).join, codes)).to be_empty

      logged = log.scan(/"(#{secrecy::LOGGED_KEYS.join('|')})"\s*=>\s*("\[FILTERED\]"|.)/)
      expect(logged.map(&:first).uniq).to match_array(secrecy::LOGGED_KEYS)
      expect(logged.map(&:last)).to all(eq("\"[FILTERED]\""))
    end

    it "nenhuma URL do cenário tem CPF, CNS, CID nem outro marcador" do
      urls = responses.map { |r| r[:url] }
      expect(urls.grep(/\?/)).not_to be_empty # controle: as leituras com query
      urls.each { |url| expect(secrecy.found(url, everything)).to be_empty, url }
    end

    # Cada lista traz as linhas que o cenário gravou (uma lista vazia não vaza
    # e esconderia a regressão do serializer): o que se extrai de cada uma e
    # o que tem de estar lá.
    def list_rows(route, json)
      case route
      when "GET /pharmacy/admin/supply_quota_rules" then json.fetch("rules").map { |row| row["id"] }
      when "GET /pharmacy/locations/:id/pharmacists" then json.fetch("items").map { |row| row["user_id"] }
      when "GET /pharmacy/supply_enrollment_imports/:id" then [ json.fetch("id"), *json.fetch("rows").map { |row| "line:#{row['line']}" } ]
      when "GET /attendance/timeline" then json.fetch("entries").map { |row| row["id"] }
      when "GET /pharmacy/dispensations" then json.fetch("dispensations").map { |row| row["id"] }
      else json.fetch("items").map { |row| row["id"] }
      end
    end

    def list_expected(route)
      opened = SupplyEnrollmentEvent.where(supply_enrollment_id: [ ids[:diabetes], ids[:ostomy] ], kind: "opened").pluck(:id)
      dispensations = [ ids[:strips]["id"], ids[:bags]["id"] ]
      { "GET /pharmacy/admin/supply_quota_rules" => ids[:rules],
        "GET /pharmacy/supply_enrollments" => [ ids[:diabetes], ids[:ostomy] ],
        "GET /pharmacy/locations/:id/pharmacists" => [ ids[:pharmacist] ],
        "GET /pharmacy/device_loans" => [ ids[:loan] ],
        "GET /pharmacy/dispensations" => dispensations,
        "GET /pharmacy/supply_enrollment_imports/:id" => [ ids[:import], "line:2", "line:3", "line:4" ],
        "GET /attendance/patients/:id/supply_enrollments" => [ ids[:diabetes], ids[:ostomy] ],
        "GET /attendance/timeline" => dispensations.map { |id| "dispensation:#{id}" } + opened.map { |id| "supply_enrollment:#{id}" } }.fetch(route)
    end

    it "toda lista sem CID, perfil, laudo, documento de quem retira, boletim, CPF nem CNS; o nome de quem retira só no histórico" do
      lists = responses.select { |r| secrecy::LIST_ROUTES.include?(r[:route]) }
      expect(lists.map { |r| r[:route] }.uniq).to match_array(secrecy::LIST_ROUTES)
      lists.each do |r|
        # Controle: a lista não veio vazia e traz as linhas do cenário.
        expected = list_expected(r[:route])
        expect(expected).not_to be_empty
        expect(expected).to all(be_present)
        expect(list_rows(r[:route], JSON.parse(r[:raw]))).to include(*expected), r[:url]
        secrets = secrecy::CLINICAL + [ secrecy::WITHDRAWER_DOCUMENT, secrecy::POLICE_MARKER, secrecy::DISPENSE_REASON ] + people + csv_content
        secrets += secrecy::WITHDRAWER_WORDS unless r[:route] == "GET /pharmacy/dispensations"
        expect(secrecy.found(r[:raw], secrets)).to be_empty, r[:url]
      end
      # Controle: o histórico de retiradas mostra o nome de quem retira (Task 11).
      expect(lists.find { |r| r[:route] == "GET /pharmacy/dispensations" }[:raw]).to include(secrecy::WITHDRAWER_NAME)
    end

    it "nenhuma resposta traz o documento de quem retira, o motivo da retirada, o boletim, CPF, CNS, o arquivo nem o código; o CID e o perfil só no eco do rascunho e no detalhe" do
      responses.each do |r|
        secrets = secrecy::ALWAYS + people + csv_content
        secrets += secrecy::CLINICAL - secrecy::CLINICAL_ROUTES.fetch(r[:route], [])
        secrets += secrecy::WITHDRAWER_WORDS unless secrecy::DISPENSATION_ROUTES.include?(r[:route])
        expect(secrecy.found(r[:raw], secrets)).to be_empty, "#{r[:route]} (#{r[:status]})"
        expect(secrecy.codes_in(r[:raw], codes)).to be_empty, "#{r[:route]} traz o código"
      end
      expect(responses.map { |r| r[:route] }).to include(*secrecy::CLINICAL_ROUTES.keys, *secrecy::DISPENSATION_ROUTES)
    end

    it "toda recusa 4xx só com error, path, problems e feature, sem o valor enviado" do
      expected = { cid_not_in_program: "cid_not_in_program", invalid_validity: "invalid_validity", override_code_invalid: "override_code_invalid",
                   ostomy_return_not_allowed: "ostomy_return_not_allowed", device_loan_changed: "device_loan_changed", invalid_file: "invalid_file" }
      scenario[:refusals].each do |refusal|
        expect(refusal[:json]["error"]).to eq(expected.fetch(refusal[:label])), "#{refusal[:label]}: #{refusal[:json]}"
        expect(secrecy.found(refusal[:raw], refusal[:sent])).to be_empty, "#{refusal[:label]} ecoa o valor enviado"
      end
      failures = responses.select { |r| r[:status].between?(400, 499) }
      expect(failures.size).to eq(scenario[:refusals].size)
      failures.each do |r|
        expect(JSON.parse(r[:raw]).keys - secrecy::REFUSAL_KEYS).to be_empty, "#{r[:route]}: #{r[:raw]}"
        expect(secrecy.found(r[:raw], everything)).to be_empty, r[:route]
        expect(secrecy.codes_in(r[:raw], codes)).to be_empty, r[:route]
      end
    end

    # As colunas cifradas, lidas por SQL cru: o envelope do Active Record
    # Encryption, nunca o texto marcado. Fora daqui (rotasaude/api#198, aceito
    # pelo coordenador): `consultations.draft_items` guarda o bloco em claro só
    # enquanto a consulta é rascunho; a finalização o zera.
    it "as colunas cifradas no banco não contêm o texto marcado; file_data cifrado no upload e NULL depois do apply e do discard" do
      expect(scenario[:cells].map { |cell| cell[:cell] }.uniq)
        .to match_array(%w[supply_enrollments.cid10 supply_enrollments.profile supply_enrollments.override_reason supply_enrollments.external_report
                           dispensations.collector_name dispensations.collector_document dispensation_items.quota_override_reason
                           device_loans.police_report_number])
      scenario[:cells].each do |cell|
        expect(cell[:raw]).to be_present, cell[:cell]
        expect(JSON.parse(cell[:raw]).keys).to include("p", "h"), cell[:cell]
        expect(secrecy.found(cell[:raw], everything)).to be_empty, "#{cell[:cell]} em claro"
      end

      expect(scenario[:raw_files].size).to eq(2)
      scenario[:raw_files].each do |data|
        expect(data).to be_present # controle: o arquivo estava lá
        expect(JSON.parse(data).keys).to include("p", "h")
        expect(secrecy.found(data, everything)).to be_empty
      end
      expect(scenario[:file_data]).to eq([ nil, nil ])
      expect(SupplyEnrollmentImport.where(id: [ ids[:import], ids[:discard] ]).pluck(:status)).to contain_exactly("applied", "discarded")
    end

    # rotasaude/api#198 (aceito pelo coordenador): o rascunho guarda o bloco
    # `supply_programs` em claro em `consultations.draft_items` SÓ antes da
    # finalização. Depois dela, o bloco sumiu (a varredura abaixo não abre
    # exceção para draft_items).
    it "draft_items: o bloco com o CID só enquanto rascunho (api#198); depois da finalização, sem o bloco" do
      before = JSON.parse(ids[:draft_items_before])
      expect(before.fetch("supply_programs").sole).to include("cid10" => secrecy::CID) # controle: a exceção existe no rascunho
      expect(Consultation.find(ids[:consultation]).status).to eq("finalized")
      expect(JSON.parse(ids[:draft_items_after])).to eq({})
      expect(secrecy.found(ids[:draft_items_after], everything)).to be_empty
    end

    # Além das colunas cifradas: nenhuma coluna de texto do banco da cidade
    # (eventos e linhas da importação incluídos) guarda o texto marcado em
    # claro. As colunas cifradas ficam fora desta varredura (as de
    # CityEncryption::CITY_KEYED_TARGETS e toda coluna com o envelope
    # `{"p":…}`): já estão provadas pelo envelope e pela leitura decifrada, e o
    # texto cifrado só daria acaso. Fora, por desenho, só `performed_procedures.cid10`
    # (a linha BPA-I da bolsa leva o CID da inscrição, Task 13; o faturamento
    # do módulo 22 não cifra o CID — lacuna transversal em rotasaude/api#200).
    it "nenhuma coluna de texto em claro do banco da cidade guarda o texto marcado, salvo o CID da linha BPA-I" do
      allowed = { "performed_procedures.cid10" => [ secrecy::CID ] }
      encrypted = CityEncryption::CITY_KEYED_TARGETS.map { |model, attribute| "#{model.table_name}.#{attribute}" }
      conn = SupplyEnrollment.connection
      columns = conn.select_rows(<<~SQL)
        SELECT c.table_name, c.column_name FROM information_schema.columns c
        JOIN information_schema.tables t ON t.table_schema = c.table_schema AND t.table_name = c.table_name AND t.table_type = 'BASE TABLE'
        WHERE c.table_schema = 'public' AND c.data_type IN ('text', 'character varying', 'jsonb', 'json', 'ARRAY')
      SQL
      expect(columns.map { |table, column| "#{table}.#{column}" }).to include("domain_events.payload", "supply_enrollments.cid10", "stock_movements.reason")
      skipped = []
      hits = columns.flat_map do |table, column|
        name = "#{table}.#{column}"
        cell = "#{conn.quote_column_name(column)}::text"
        envelope = conn.select_value("SELECT bool_or(#{cell} LIKE '{\"p\":%') FROM #{conn.quote_table_name(table)}")
        next (skipped << name; []) if encrypted.include?(name) || envelope

        checks = secrecy::TEXTS.map do |marker|
          test = if marker.length < SuppliesSecrecy::SHORT_MARKER
                   "#{cell} ~ #{conn.quote("(^|[^A-Za-z0-9])#{Regexp.escape(marker)}([^A-Za-z0-9]|$)")}"
                 else
                   "strpos(#{cell}, #{conn.quote(marker)}) > 0"
                 end
          "CASE WHEN bool_or(#{test}) THEN #{conn.quote(marker)} END"
        end
        found = conn.select_value("SELECT array_remove(ARRAY[#{checks.join(', ')}]::text[], NULL) FROM #{conn.quote_table_name(table)}")
        PG::TextDecoder::Array.new.decode(found).map { |marker| [ name, marker ] }
      end
      # Controle: as cifradas do módulo ficaram fora; as em claro, dentro; a varredura acha o CID da linha BPA-I.
      expect(skipped).to include(*scenario[:cells].map { |c| c[:cell] }, "supply_enrollment_imports.file_data")
      expect(skipped).not_to include("domain_events.payload", "consultations.draft_items", "performed_procedures.cid10")
      expect(hits).to include([ "performed_procedures.cid10", secrecy::CID ])
      expect(hits.reject { |cell, marker| allowed.fetch(cell, []).include?(marker) }).to be_empty
    end

    # Q24: o único registro de plataforma do cenário é o do código errado da
    # exceção, só com ids (nunca o código, o motivo ou quem retira).
    it "o único Platform.audit do cenário é o supply_dispensation.override_rejected do código errado, só com ids" do
      ids = scenario[:ids]
      expect(scenario[:platform_events]).to eq(
        [ [ "supply_dispensation.override_rejected",
            { "city_id" => ids[:city], "user_id" => ids[:assistant], "pharmacist_user_id" => ids[:pharmacist],
              "enrollment_id" => ids[:diabetes], "location_id" => ids[:farmacia] } ] ]
      )
      text = scenario[:platform_events].to_json
      expect(secrecy.found(text, secrecy::TEXTS + ids[:codes] + scenario[:people])).to be_empty
    end
  end
end

# §9 e R18: a varredura de fonte (Prism). Platform.audit( é multilinha: o nó
# da chamada inteira, nunca a linha. Nos arquivos do módulo, só os nomes de
# SuppliesSecrecy::AUDIT_NAMES; o maintenance.supply_catalog.imported pela
# auditoria do maintenance (MaintenanceAudit::NAMES); todos no R18.
RSpec.describe "Sigilo dos insumos — Platform.audit e DomainEvents.publish na fonte" do
  def walk(file, &block)
    visit = lambda do |node|
      block.call(node)
      node.compact_child_nodes.each { |child| visit.call(child) }
    end
    visit.call(Prism.parse_file(file).value)
  end

  def calls(file, method, receiver)
    found = []
    walk(file) do |node|
      found << node if node.is_a?(Prism::CallNode) && node.name == method && node.receiver.respond_to?(:full_name) &&
                       node.receiver.full_name.delete_prefix("::") == receiver
    end
    found
  end

  # O nome literal; o interpolado ("supply_enrollment.#{kind}") vira o prefixo com `*`.
  def name_of(call)
    arg = call.arguments&.arguments&.first
    case arg
    when Prism::StringNode then arg.unescaped
    when Prism::InterpolatedStringNode
      head = arg.parts.first
      "#{head.unescaped}*" if head.is_a?(Prism::StringNode)
    end
  end

  def keys_of(call)
    call.arguments.arguments.grep(Prism::KeywordHashNode).flat_map(&:elements).grep(Prism::AssocNode)
        .map { |assoc| assoc.key.respond_to?(:unescaped) ? assoc.key.unescaped : assoc.key.slice }
  end

  def splats(call) = call.arguments.arguments.grep(Prism::KeywordHashNode).flat_map(&:elements).grep(Prism::AssocSplatNode)

  def module_files = SuppliesSecrecy::MODULE_GLOBS.flat_map { |glob| Dir[Rails.root.join(glob).to_s] }.uniq.sort

  def where(file, call) = "#{file.delete_prefix("#{Rails.root}/")}:#{call.location.start_line}"

  it "Platform.audit no módulo só com os nomes de AUDIT_NAMES; o do maintenance pela auditoria do maintenance; todos no R18" do
    files = module_files
    expect(files.size).to be >= 60
    %w[app/services/supplies/catalog_import.rb app/commands/pharmacy/dispense_supplies.rb app/commands/supply_programs/record_external.rb
       app/services/supply_programs/materialize.rb app/commands/supply_enrollment_imports/apply.rb app/commands/device_loans/report_loss.rb
       app/jobs/supply_programs/inactivate_job.rb app/controllers/pharmacy/supply_dispensations_controller.rb app/controllers/supply_enrollments_controller.rb
       app/graphql/maintenance/mutations/import_supply_catalog.rb app/commands/billing/from_supply.rb lib/supplies_crew.rb].each do |path|
      expect(files).to include(Rails.root.join(path).to_s), "#{path} fora das globs"
    end

    audits = files.flat_map { |file| calls(file, :audit, "Platform").map { |call| [ file, call ] } }
    expect(audits.map { |_, call| name_of(call) }).to match_array(SuppliesSecrecy::AUDIT_NAMES)
    # A varredura de texto não acha chamada que o Prism não achou (nome partido, receptor com espaço).
    expect(files.sum { |file| File.read(file).scan(/Platform\s*\.\s*audit\b/).size }).to eq(audits.size)
    audits.each do |file, call|
      keys = keys_of(call)
      expect(keys).not_to be_empty, where(file, call)
      expect(keys.grep(/name|cpf|cns|cid|profile|report|collector|reason|document/)).to be_empty, "#{where(file, call)}: #{keys}"
      expect(splats(call)).to be_empty, where(file, call)
    end
    imported = audits.find { |_, call| name_of(call) == "supply_catalog.imported" }
    expect(keys_of(imported.last)).to contain_exactly("release_id", "added", "changed", "removed")
    rejected = audits.find { |_, call| name_of(call) == "supply_dispensation.override_rejected" }
    expect(keys_of(rejected.last)).to contain_exactly("city_id", "user_id", "pharmacist_user_id", "enrollment_id", "location_id")
    app_audits = Dir[Rails.root.join("{app,lib}/**/*.{rb,rake}").to_s].sum { |file| calls(file, :audit, "Platform").size }
    expect(app_audits).to be > audits.size # controle: a varredura acha os Platform.audit da plataforma

    # O do maintenance: pelo `audited` da mutation, nunca Platform.audit direto.
    mutation = File.read(Rails.root.join("app/graphql/maintenance/mutations/import_supply_catalog.rb"))
    expect(mutation).to include('audited(event: "maintenance.supply_catalog.imported"')
    expect(mutation).not_to match(/Platform\s*\.\s*audit/)
    expect(MaintenanceAudit::NAMES).to include(*SuppliesSecrecy::MAINTENANCE_AUDIT_NAMES)

    guard = File.read(Rails.root.join("spec/events/platform_event_payload_guard_spec.rb"))
    r18 = guard[/R18_PLATFORM_EVENT_NAMES = %w\[(.*?)\]\.freeze/m, 1].to_s.split
    expect(r18).to include(*SuppliesSecrecy::R18_NAMES)
    expect(r18.grep(/supply|device_loan|device_model/)).to match_array(SuppliesSecrecy::R18_NAMES)
  end

  it "nos arquivos do módulo, todo DomainEvents.publish é do catálogo ou de um vizinho, com as chaves explícitas da lista" do
    publishes = module_files.flat_map { |file| calls(file, :publish, "DomainEvents").map { |call| [ file, call ] } }
    expect(publishes.size).to be >= 9
    known = SuppliesSecrecy::PAYLOAD_KEYS.keys + SuppliesSecrecy::NEIGHBOR_KEYS.keys + %w[pharmacy.settings_changed]
    published = publishes.flat_map do |file, call|
      name = name_of(call)
      expect(name).not_to be_nil, "#{where(file, call)}: nome sem resolver"
      names = name.end_with?("*") ? known.select { |candidate| candidate.start_with?(name.chomp("*")) } : [ name ]
      expect(names).not_to be_empty, "#{where(file, call)}: #{name}"
      expect(known).to include(*names), "#{where(file, call)}: #{name}"
      expect(splats(call)).to be_empty, where(file, call)
      expect(names.flat_map { |candidate| SuppliesSecrecy.key_sets(candidate) }.map(&:sort)).to include(keys_of(call).sort),
                                                                                                "#{where(file, call)}: #{keys_of(call)}"
      names
    end
    expect(published).to include(*Supplies::Catalog::DOMAIN_EVENTS)
  end
end
