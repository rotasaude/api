require "rails_helper"
require "prism"
require "pdf/reader"
require "webmock/rspec"

# Módulo 26b (contrato §11; Q38, Q46, Q50, Q52, Q55; plano, Task 17): o sigilo
# da regulação por laudo de ponta a ponta. Um cenário só, pelas rotas reais:
# - a médica: rascunho por laudo na consulta (uma recusa do LaudoRules e o
#   rascunho da OCI e da AIH, com o laudo marcado), a lista da autora, o
#   rascunho da consulta e a finalização que promove os dois pedidos;
# - o regulador: fila, detalhe, a autorização da OCI com o teto estourado
#   (ceiling_exhausted, mfa_required sem step-up e o override com step-up), a
#   lista da OCI, os dois secundários marcados à mão e o encerramento, o PDF
#   do laudo e a assinatura do laudo (Q55); a AIH autorizada com o momento
#   `after`, a lista de revisão, a revisão negada (uma recusa e o motivo
#   marcado) e o detalhe com o motivo (Q38);
# - quem não pediu nem regula: o PDF (Q50) e a assinatura (Q55) → 404;
# - a colega da unidade: a lista de devolvidos com o pedido APAC devolvido
#   (Q62: sem cid10 nem justificativa fora da linha de quem pediu);
# - o admin: o momento (after e de volta a before) e a remessa APAC da rede
#   própria, com uma APAC que entra (o paciente marcado) e outra pulada por
#   demografia (Q46), a lista e o arquivo.
# Fora do cenário: a fila nominal da OCI (oci_queue_exports, Task 14) está
# ESTACIONADA — nem a rota nem o job existem; ela entra nas varreduras quando a
# Task 14 chegar. As APAC da remessa nascem pelo laudo_request! (o caminho dos
# comandos) e o realizado pelo Billing::Record, como no spec da remessa.
# Depois, as provas de ausência: log, eventos, URLs, respostas (o laudo só
# onde o contrato o mostra), listas, recusas 4xx, inspect, o banco (só cifrado)
# e a varredura de fonte de Platform.audit e DomainEvents.publish.
#
# Constantes num módulo próprio (dentro de um bloco do RSpec cairiam em Object).
# Tudo ASCII, palavras únicas: a varredura compara bytes sem caixa (o PDF
# também pelo texto extraído). Os CID-10 marcados não são hexadecimais (nada
# de acaso num uuid) e estão na CID-10 de teste.
module RegulationApacSecrecy
  PATIENT = { full_name: "Gersonilda Paraquedina Vorstmann", mother_name: "Adalgisa Quiriquina Vorstmann" }.freeze
  OTHER = { full_name: "Teofrasto Brulhante Zamarripa", mother_name: "Filomena Brulhante Zamarripa" }.freeze
  WORDS = %w[Gersonilda Paraquedina Vorstmann Adalgisa Quiriquina Teofrasto Brulhante Zamarripa Filomena].freeze
  CID_PRINCIPAL = "N185".freeze
  CID_SECONDARY = "N390".freeze
  TEXTS = {
    summary: "Reservado AP1 nodulo endurecido no quadrante sigiloso Quelonita",
    findings: "Reservado AP2 achado de imagem sigiloso Turmalinha",
    aih_summary: "Reservado AP6 colica biliar sigilosa Rodonita de repeticao",
    apac_summary: "Reservado AP7 dialise sigilosa com fistula Amazonita"
  }.freeze
  # O motivo da devolução é do 26a (vai à unidade no andamento): texto comum, não é marca.
  RETURN_REASON = "Falta o exame de imagem anterior".freeze
  JUSTIFICATION = "Reservado AP3 justificativa clinica sigilosa Ametrina".freeze
  CEILING_REASON = "Reservado AP4 teto estourado por urgencia Crisoberila".freeze
  REVIEW_REASON = "Reservado AP5 revisao negada por motivo Espinelia".freeze
  SHORT_REASON = "Curta9 ok".freeze
  OCI = "0901010014".freeze
  MAMMOGRAPHY = "0204030030".freeze
  CONSULTATION = "0301010072".freeze
  AIH = "0407030026".freeze
  APAC = "0305010107".freeze
  UUID = /\A\h{8}-\h{4}-\h{4}-\h{4}-\h{12}\z/
  UUID_IN_PATH = /\h{8}-\h{4}-\h{4}-\h{4}-\h{12}/
  # Onde o laudo pode sair (contrato §3, §11; A-n12; Q25, Q51, Q55): a autora
  # na consulta, o detalhe e as decisões do regulador (a revisão inclusive),
  # a OCI (marca e encerramento), o PDF e a assinatura do laudo.
  LAUDO_ROUTES = [
    "POST /attendance/consultations/:id/regulation_requests", "GET /attendance/consultations/:id/regulation_requests",
    "GET /regulation/requests/:id", "POST /regulation/requests/:id/authorize", "POST /regulation/authorizations/:id/review",
    "POST /regulation/requests/:id/procedures/:id/performed", "POST /regulation/requests/:id/oci_close",
    "POST /regulation/requests/:id/return",
    "GET /regulation/requests/:id/laudo.pdf", "GET /signature/signatures/:id"
  ].freeze
  # O cid10 e a justificativa do pedido por laudo: onde o laudo sai (Q62 b: nunca numa lista).
  REQUEST_ROUTES = LAUDO_ROUTES
  # Q38: o motivo da revisão negada só no detalhe do regulador.
  REVIEW_ROUTES = [ "GET /regulation/requests/:id" ].freeze
  # CPF e CNS inteiros: só no arquivo da remessa, no PDF do laudo e na assinatura (o JSON mascara, L8).
  IDENTITY_ROUTES = [ "GET /regulation/apac_exports/:id/file", "GET /regulation/requests/:id/laudo.pdf", "GET /signature/signatures/:id" ].freeze
  # Toda lista: nenhuma marca (laudo, CID, justificativa, motivos, CPF, CNS), sem exceção (Q62 b):
  # a fila e os devolvidos do 26a (lidos pela colega da unidade) e as do 26b.
  # Task 14 (estacionada): GET /regulation/oci_queue_exports entra aqui quando chegar.
  LISTS = [ "GET /regulation/requests", "GET /regulation/returned", "GET /regulation/authorizations", "GET /regulation/oci",
            "GET /regulation/apac_exports" ].freeze
  REFUSAL_KEYS = %w[error path feature].freeze
  # Q46: os motivos de pular da remessa (códigos, nunca dado de pessoa). O app não tem a lista
  # numa constante (só PRINCIPAL_NOT_PERFORMED): os outros são os do cabeçalho de Regulation::ApacRemittance.
  SKIP_REASONS = ([ Regulation::ApacRemittance::PRINCIPAL_NOT_PERFORMED ] +
                  %w[oci_without_secondary missing_demographics missing_patient_cns missing_requester_cns missing_authorizer missing_cid
                     missing_cbo invalid_field]).freeze
  # Os eventos do 26b e os do pedido do 26a (regulation_request.<evento>).
  MODULE_EVENT = /\A(regulation_authorization|fpo_reservation|oci|apac_export|oci_queue_export|regulation_request)\./
  # Os arquivos do 26b (varredura de fonte). Arquivo NOVO do 26b entra aqui; o exemplo
  # "toda a pasta regulation/ do 26b está nas globs" falha se um de app/{commands,services}/regulation
  # ficar de fora (os do 26c, rnds/rira, são a exclusão de lá).
  MODULE_GLOBS = %w[
    app/commands/regulation/{apply_fpo_import,close_oci,discard_fpo_import,generate_apac_export,mark_performed,review_authorization,save_apac_settings,save_fpo_line,save_laudo,save_number_range,upload_fpo_import}.rb
    app/services/regulation/{apac_catalog,apac_file,apac_gate,apac_json,apac_remittance,authorization_number,authorization_preview,authorization_terms,authorizer,check_digit,fifth_digit,fpo_csv,fpo_pick,fpo_rules,laudo_pdf,laudo_rules,laudo_signature,laudo_targets,oci_block,oci_list,oci_recalculation,performed_link,reservations,validity}.rb
    app/controllers/care_regulation/{apac_exports,apac_options,authorization_previews,authorizations,laudos,oci}_controller.rb
    app/controllers/care_regulation/admin/{apac_settings,fpo_imports,fpo_lines,number_ranges}_controller.rb
    app/controllers/concerns/regulation_apac_gate.rb
    app/models/{apac_export,apac_export_link,authorization_number_range,fpo_import,fpo_line,fpo_reservation,oci_queue_export,regulation_apac_setting,regulation_laudo,regulation_requested_procedure}.rb
    lib/regulation_apac_crew.rb
  ].freeze
  # Arquivos de outros módulos com código do 26b (autorização, pedido por laudo, complemento, PDF).
  SHARED_FILES = %w[
    app/commands/care_regulation/authorize.rb app/commands/care_regulation/save_draft.rb app/commands/care_regulation/complement.rb
    app/commands/care_regulation/promote.rb app/controllers/care_regulation/decisions_controller.rb
    app/controllers/care_regulation/consultation_requests_controller.rb app/services/care_regulation/json.rb
  ].freeze
  # O nome dinâmico conhecido: Reservations#publish (fpo_reservation.created/released), só ids.
  DYNAMIC_PUBLISH = { "app/services/regulation/reservations.rb" => %w[fpo_reservation_id regulation_authorization_id] }.freeze

  def self.cpf_forms(cpf) = [ cpf, "#{cpf[0, 3]}.#{cpf[3, 3]}.#{cpf[6, 3]}-#{cpf[9, 2]}" ]

  # A rota da resposta com os UUIDs no lugar de :id, sem a query.
  def self.route(path) = path.sub(/\?.*\z/, "").gsub(UUID_IN_PATH, ":id")

  def self.pdf_text(raw) = PDF::Reader.new(StringIO.new(raw)).pages.map(&:text).join(" ").gsub(/\s+/, " ")

  # Onde procurar (bytes, sem caixa): o corpo inteiro e, no PDF, também o texto extraído.
  def self.haystack(raw, media_type)
    text = raw.to_s.b
    text += " #{pdf_text(raw)}".b if media_type == "application/pdf"
    text.downcase
  end

  def self.contains?(haystack, secret) = haystack.to_s.b.downcase.include?(secret.to_s.b.downcase)

  # Todas as chaves de um JSON, em qualquer profundidade.
  def self.keys_of(value)
    case value
    when Hash then value.keys + value.values.flat_map { |inner| keys_of(inner) }
    when Array then value.flat_map { |inner| keys_of(inner) }
    else []
    end
  end
end

RSpec.describe "Sigilo da regulação por laudo (26b)", type: :request do
  # Método, e não let: o cenário roda no seed_once (before(:context)).
  def secrecy = RegulationApacSecrecy

  def test_city = City.find_by!(slug: TEST_CITY_A.slug)

  # A cidade no Current, com bloco (nunca Current.city solto): a requisição
  # reseta o Current ao fim, e o preparo entre requisições cifra com a chave dela.
  def in_city(&) = Current.set(city: test_city, &)

  def json_headers = { "CONTENT_TYPE" => "application/json" }

  def keep!
    @responses << { verb: request.request_method, path: request.fullpath, route: "#{request.request_method} #{secrecy.route(request.fullpath)}",
                    status: response.status, raw: response.body.dup, media_type: response.media_type,
                    haystack: secrecy.haystack(response.body, response.media_type),
                    pdf_text: (secrecy.pdf_text(response.body) if response.media_type == "application/pdf") }
  end

  def call_city(verb, path, body)
    verb == :get ? get(path) : public_send(verb, path, params: (body || {}).to_json, headers: json_headers)
    keep!
  end

  def req(verb, path, body = nil)
    call_city(verb, path, body)
    raise "#{verb} #{path} → #{response.status} #{response.body[0, 300]}" unless response.successful?

    response.media_type == "application/json" && response.body.present? ? JSON.parse(response.body) : response.body
  end

  def refuse(label, verb, path, body = nil, status:, sent: [])
    call_city(verb, path, body)
    raise "#{label}: #{verb} #{path} → #{response.status} #{response.body[0, 300]}" unless response.status == status

    @refusals << { label: label, status: response.status, raw: response.body.dup, json: JSON.parse(response.body), sent: Array(sent) }
  end

  def principal(code) = { "sigtap_code" => code, "role" => "principal", "quantity" => 1 }
  def secondary(code) = { "sigtap_code" => code, "role" => "secondary", "quantity" => 1 }

  def oci_body
    s = secrecy
    { "type" => "procedure", "target_code" => s::OCI, "authorization_kind" => "oci", "cid10" => s::CID_PRINCIPAL,
      "justification" => s::JUSTIFICATION, "suggested_color" => "yellow",
      "laudo" => { "clinical_summary" => s::TEXTS[:summary], "cid_secondary" => s::CID_SECONDARY, "findings" => s::TEXTS[:findings] },
      "procedures" => [ principal(s::OCI), secondary(s::MAMMOGRAPHY), secondary(s::CONSULTATION) ] }
  end

  def aih_body
    s = secrecy
    { "type" => "procedure", "target_code" => s::AIH, "authorization_kind" => "aih", "cid10" => s::CID_PRINCIPAL,
      "justification" => s::JUSTIFICATION, "suggested_color" => "green",
      "laudo" => { "clinical_summary" => s::TEXTS[:aih_summary], "character" => "elective", "clinic" => "01" },
      "procedures" => [ principal(s::AIH) ] }
  end

  # O pedido APAC que o regulador devolve: o pedido da colega na lista de devolvidos (Q62 b).
  def apac_body
    s = secrecy
    { "type" => "procedure", "target_code" => s::APAC, "authorization_kind" => "apac", "cid10" => s::CID_PRINCIPAL, "ciap2" => "K86",
      "justification" => s::JUSTIFICATION, "suggested_color" => "yellow",
      "laudo" => { "clinical_summary" => s::TEXTS[:apac_summary] }, "procedures" => [ principal(s::APAC) ] }
  end

  # APAC da rede própria pelo caminho dos comandos (o rascunho e a promoção pelas
  # rotas já estão na OCI e na AIH): autorizada no `own` e, com performed, realizada.
  def own_apac!(citizen, offer, regulator, own_unit, performed:)
    request = laudo_request!(kind: "apac", code: secrecy::APAC, citizen: citizen)
    result = CareRegulation::Authorize.call(request: request, offer_id: offer.id, version: request.version, by: regulator, apac: true)
    raise "autorização recusada: #{result.reason}" if result.failure?

    if performed
      Billing::Record.insert!(patient: request.patient, establishment: Billing::Establishment.for_unit(own_unit), professional: doctor!(own_unit),
                              cbo_code: "225125", source: "manual", performed_on: Time.zone.today, sigtap_code: secrecy::APAC, quantity: 1,
                              cid10: nil, character: "elective", recorded_by: regulator)
    end
    request.reload
  end

  def secrecy_scenario!
    s = secrecy
    @responses = []
    @refusals = []
    ids = {}
    city = apac_city!
    Platform::Features.set!(city: city, key: Signatures::Gate::KEY, enabled: true, maintainer: ledi_maintainer!)
    CityCatalog.reset_cache!
    stub_psc!
    stub_signer!
    today = Time.zone.today
    competence = today.strftime("%Y%m")

    prep = in_city do
      city_profile!.update!(ibge_code: "4106902", uf: "PR")
      admin = regulation_admin!
      billing_settings!(by: admin)
      [ %w[apac 7], %w[apac 2], %w[aih 5], %w[aih 1] ].each { |kind, digit| number_range!(kind: kind, fifth_digit: digit) }
      unit = create_unit("UBS Sigilo Laudo #{SecureRandom.hex(2)}")
      own_unit = create_unit("Policlinica Sigilo #{SecureRandom.hex(2)}", kind: "other", cnes: regulation_cnes)
      own = own_provider!(own_unit)
      clinic = external_provider!(name: "Clinica Sigilo Teto")
      hospital = external_provider!(name: "Hospital Sigilo Revisao")
      # O teto da clínica não cabe uma OCI (22 245 centavos): ceiling_exhausted sem o override.
      fpo_line!(provider: clinic, code: s::OCI, financing: "faec", faec_program: "040086", amount_cents: 10_000, competence: competence)
      offers = { clinic: offer!(provider: clinic, target_type: "procedure", target_code: s::OCI, quantity: 5),
                 hospital: offer!(provider: hospital, target_type: "procedure", target_code: s::AIH, quantity: 5),
                 own: offer!(provider: own, target_type: "procedure", target_code: s::APAC, quantity: 10) }
      doctor = signer_doctor!(unit)
      regulator = apac_regulator!
      other = doctor!(unit)
      patient, citizen = regulation_patient!(exam_seq!, **s::PATIENT)
      patient.update!(BillingHelpers::DEMOGRAPHICS.merge(cns: valid_cns(9_000 + exam_seq!)))
      other_patient, other_citizen = regulation_patient!(exam_seq!, **s::OTHER)
      other_patient.update!(cns: valid_cns(9_000 + exam_seq!))
      { admin: admin, unit: unit, own_unit: own_unit, offers: offers, doctor: doctor, regulator: regulator, other: other, patient: patient,
        other_patient: other_patient,
        oci_consultation: started_consultation!(unit: unit, doctor: doctor, citizen: citizen),
        aih_consultation: started_consultation!(unit: unit, doctor: doctor, citizen: citizen),
        apac_consultation: started_consultation!(unit: unit, doctor: doctor, citizen: citizen),
        # B: a APAC do paciente marcado, realizada (entra na remessa); C: a do outro, sem endereço (pulada, Q46).
        apac_in: own_apac!(citizen, offers[:own], regulator, own_unit, performed: true),
        apac_skipped: own_apac!(other_citizen, offers[:own], regulator, own_unit, performed: true) }
    end
    admin, doctor, regulator, other = prep.values_at(:admin, :doctor, :regulator, :other)
    oci_path = "/attendance/consultations/#{prep[:oci_consultation].id}/regulation_requests"
    aih_path = "/attendance/consultations/#{prep[:aih_consultation].id}/regulation_requests"
    apac_path = "/attendance/consultations/#{prep[:apac_consultation].id}/regulation_requests"

    started_at = Time.current
    platform_before = PlatformEvent.count
    log = capture_log do
      # A médica: o rascunho por laudo (uma recusa do LaudoRules), a lista da autora e a promoção.
      sign_in_as(doctor)
      refuse(:laudo_rules, :post, oci_path, oci_body.merge("procedures" => [ principal(s::OCI) ]), status: 422,
                                                                                                  sent: s::TEXTS.values + [ s::JUSTIFICATION ])
      ids[:oci_draft] = req(:post, oci_path, oci_body)
      req(:get, oci_path)
      ids[:aih_draft] = req(:post, aih_path, aih_body)
      ids[:apac_draft] = req(:post, apac_path, apac_body)
      [ prep[:oci_consultation], prep[:aih_consultation], prep[:apac_consultation] ].each do |consultation|
        req(:patch, "/attendance/consultations/#{consultation.id}", draft_body)
        req(:post, "/attendance/consultations/#{consultation.id}/finalize", { outcome: { outcome: "discharged" } })
      end
      oci, aih = in_city { [ RegulationRequest.find(ids[:oci_draft]["id"]), RegulationRequest.find(ids[:aih_draft]["id"]) ] }
      ids[:oci] = oci.id
      ids[:aih] = aih.id
      ids[:signature] = in_city { sign_document!(oci.laudo, author: doctor).id }

      # O regulador: fila, detalhe e a OCI com o teto estourado (sem override, sem step-up, com os dois).
      sign_in_as(regulator)
      req(:get, "/regulation/requests")
      req(:get, "/regulation/requests/#{oci.id}")
      # A APAC devolvida à unidade (o motivo é do 26a, texto comum).
      ids[:apac] = ids[:apac_draft].fetch("id")
      ids[:returned_decision] = req(:post, "/regulation/requests/#{ids[:apac]}/return",
                                    { reason: s::RETURN_REASON, version: in_city { RegulationRequest.find(ids[:apac]).version } })
      authorize = "/regulation/requests/#{oci.id}/authorize"
      version = in_city { oci.reload.version }
      refuse(:ceiling_exhausted, :post, authorize, { offer_id: prep[:offers][:clinic].id, version: version }, status: 409)
      refuse(:mfa_required, :post, authorize, { offer_id: prep[:offers][:clinic].id, version: version, ceiling_override_reason: s::CEILING_REASON },
             status: 401, sent: [ s::CEILING_REASON ])
      stepped_up!(regulator)
      ids[:authorized] = req(:post, authorize, { offer_id: prep[:offers][:clinic].id, version: version,
                                                 ceiling_override_reason: s::CEILING_REASON })

      # A OCI: a lista, os dois secundários marcados à mão e o encerramento.
      ids[:oci_list] = req(:get, "/regulation/oci")
      rows = in_city { oci.requested_procedures.reload.index_by(&:sigtap_code) }
      version = ids[:authorized].fetch("version")
      [ s::MAMMOGRAPHY, s::CONSULTATION ].each do |code|
        version = req(:post, "/regulation/requests/#{oci.id}/procedures/#{rows.fetch(code).id}/performed",
                      { performed_at: today.iso8601, version: version }).fetch("version")
      end
      ids[:closed] = req(:post, "/regulation/requests/#{oci.id}/oci_close", { outcome: "concluded", exit_reason: "1.1", version: version })

      # O PDF e a assinatura do laudo: o regulador lê; quem não pediu nem regula recebe 404 (Q50, Q55).
      req(:get, "/regulation/requests/#{oci.id}/laudo.pdf")
      ids[:signature_read] = req(:get, "/signature/signatures/#{ids[:signature]}")
      sign_in_as(other)
      # A colega da unidade lê os devolvidos: a linha da APAC sem cid10 nem justificativa (Q62 b).
      ids[:returned] = req(:get, "/regulation/returned?unit_id=#{prep[:unit].id}")
      refuse(:laudo_pdf_outsider, :get, "/regulation/requests/#{oci.id}/laudo.pdf", status: 404)
      refuse(:signature_outsider, :get, "/signature/signatures/#{ids[:signature]}", status: 404)

      # O momento `after`, a AIH em revisão e a revisão negada (Q38).
      stepped_up!(admin)
      settings = req(:get, "/regulation/admin/apac_settings")
      req(:put, "/regulation/admin/apac_settings", { authorization_moment: "after", expected_version: settings.fetch("version") })
      sign_in_as(regulator)
      authorized_aih = req(:post, "/regulation/requests/#{aih.id}/authorize", { offer_id: prep[:offers][:hospital].id,
                                                                                 version: in_city { aih.reload.version } })
      ids[:awaiting] = req(:get, "/regulation/authorizations?stage=awaiting_review")
      review = "/regulation/authorizations/#{ids[:awaiting]['items'].sole.fetch('id')}/review"
      refuse(:review_reason, :post, review, { decision: "deny", reason: s::SHORT_REASON, version: authorized_aih.fetch("version") },
             status: 422, sent: [ s::SHORT_REASON ])
      ids[:review] = req(:post, review, { decision: "deny", reason: s::REVIEW_REASON, version: authorized_aih.fetch("version") })
      ids[:aih_detail] = req(:get, "/regulation/requests/#{aih.id}")
      ids[:awaiting_after] = req(:get, "/regulation/authorizations?stage=awaiting_review")
      req(:get, "/regulation/requests")
      stepped_up!(admin)
      settings = req(:get, "/regulation/admin/apac_settings")
      req(:put, "/regulation/admin/apac_settings", { authorization_moment: "before", expected_version: settings.fetch("version") })

      # A remessa APAC da rede própria: uma APAC entra, a outra é pulada (Q46); a lista e o arquivo.
      ids[:export] = req(:post, "/regulation/apac_exports", { health_unit_id: prep[:own_unit].id, competence: competence })
      ids[:exports] = req(:get, "/regulation/apac_exports")
      ids[:file] = req(:get, "/regulation/apac_exports/#{ids[:export].fetch('id')}/file")
    end

    in_city do
      connection = RegulationLaudo.connection
      ids[:raw] = {
        laudos: connection.select_rows("SELECT clinical_summary, cid_principal, cid_secondary, findings, character, clinic FROM regulation_laudos " \
                                       "WHERE regulation_request_id IN (#{[ ids[:oci], ids[:aih] ].map { |id| connection.quote(id) }.join(', ')})"),
        ceiling: connection.select_values("SELECT ceiling_override_reason FROM regulation_authorizations WHERE ceiling_override_reason IS NOT NULL"),
        review: connection.select_values("SELECT reason FROM regulation_request_events WHERE status = 'review_denied'"),
        files: connection.select_values("SELECT file FROM apac_exports"),
        signatures: connection.select_values("SELECT canonical_json FROM signatures WHERE document_type = 'RegulationLaudo'")
      }
      laudo = RegulationLaudo.find_by!(regulation_request_id: ids[:oci])
      authorization = RegulationRequest.find(ids[:oci]).current_authorization
      denied = RegulationRequestEvent.find_by!(regulation_request_id: ids[:aih], status: "review_denied")
      export = ApacExport.find(ids[:export].fetch("id"))
      ids[:decrypted] = { summary: laudo.clinical_summary, findings: laudo.findings, cid_secondary: laudo.cid_secondary,
                          ceiling: authorization.ceiling_override_reason, review: denied.reason, file: export.bytes }
      ids[:inspects] = [ laudo.inspect, laudo.to_s, laudo.as_json.to_json, laudo.pretty_inspect, authorization.inspect, authorization.to_s,
                         authorization.as_json.to_json, authorization.pretty_inspect, denied.inspect, denied.as_json.to_json, export.inspect,
                         export.to_s, export.pretty_inspect, RegulationLaudo.find_by!(regulation_request_id: ids[:aih]).inspect ]
      ids[:skipped_auth] = prep[:apac_skipped].current_authorization.id
      ids[:skipped_request] = prep[:apac_skipped].id
      ids[:skipped_code] = prep[:apac_skipped].requested_procedures.find_by!(role: "principal").sigtap_code
      ids[:included_auth] = prep[:apac_in].current_authorization.id
    end

    { ids: ids, log: log, responses: @responses, refusals: @refusals, started_at: started_at, patient: prep[:patient],
      other_patient: prep[:other_patient], platform_events: PlatformEvent.count - platform_before }
  end

  describe "cenário" do
    # O cenário roda uma vez por arquivo (api#159). O before(type: :request)
    # do harness não roda aqui: o host vem à mão, e os dublês (PSC, signer)
    # vivem num escopo temporário.
    seed_once do
      use_test_city_host!
      RSpec::Mocks.with_temporary_scope do
        @scenario = secrecy_scenario!
      end
    end

    let(:scenario) { @scenario }
    let(:ids) { scenario[:ids] }
    let(:responses) { scenario[:responses] }
    let(:identity) do
      [ scenario[:patient], scenario[:other_patient] ].flat_map { |patient| [ patient.cns, *secrecy.cpf_forms(patient.cpf) ] }
    end
    let(:names) { secrecy::PATIENT.values + secrecy::OTHER.values + secrecy::WORDS }
    let(:laudo) { secrecy::TEXTS.values + [ secrecy::CID_SECONDARY ] }
    let(:request_texts) { [ secrecy::CID_PRINCIPAL, secrecy::JUSTIFICATION ] }
    let(:reasons) { [ secrecy::CEILING_REASON, secrecy::REVIEW_REASON ] }
    let(:all_markers) { laudo + request_texts + reasons + identity + names }
    let(:events) { DomainEvent.where(occurred_at: scenario[:started_at]..).order(:occurred_at, :created_at).to_a }

    it "percorreu o cenário inteiro (controle positivo)" do
      expect(ids[:oci_draft]["laudo"]).to include("clinical_summary" => secrecy::TEXTS[:summary], "cid_principal" => secrecy::CID_PRINCIPAL)
      expect(ids[:authorized]["authorization"]).to include("stage" => "issued", "ceiling_overridden" => true)
      expect(ids[:authorized]["authorization"].keys).not_to include("ceiling_override_reason")
      expect(ids[:closed]["oci"]).to include("outcome" => "concluded", "exit_reason" => "1.1")
      expect(ids[:awaiting]["items"].map { |item| item["regulation_request_id"] }).to eq([ ids[:aih] ])
      expect(ids[:awaiting_after]["items"]).to be_empty
      expect(ids[:returned_decision]).to include("status" => "returned", "cid10" => secrecy::CID_PRINCIPAL, "ciap2" => "K86")
      expect(ids[:returned]["requests"].map { |row| row["id"] }).to eq([ ids[:apac] ])
      # Q72: a CIAP-2 segue o CID-10.
      expect(ids[:returned]["requests"].sole).to include("authorization_kind" => "apac", "cid10" => nil, "ciap2" => nil, "justification" => nil)
      expect(ids[:review]["events"].map { |event| event["status"] }).to include("review_denied")
      expect(ids[:aih_detail]["events"].find { |event| event["status"] == "review_denied" }["reason"]).to eq(secrecy::REVIEW_REASON)
      expect(ids[:export]).to include("apacs" => 1)
      expect(ids[:export]["skipped"]).to eq([ { "authorization_id" => ids[:skipped_auth], "regulation_request_id" => ids[:skipped_request],
                                                "request_ref" => Regulation::RndsJson.request_ref(ids[:skipped_request]),
                                                "sigtap_code" => ids[:skipped_code], "reason" => "missing_demographics" } ])
      expect(ids[:signature_read]).to include("document_type" => "regulation_laudo")
      expect(ids[:decrypted]).to include(summary: secrecy::TEXTS[:summary], findings: secrecy::TEXTS[:findings], cid_secondary: secrecy::CID_SECONDARY,
                                         ceiling: secrecy::CEILING_REASON, review: secrecy::REVIEW_REASON)
      expect(ids[:decrypted][:file]).to include(scenario[:patient].cpf, scenario[:patient].cns) # controle: o arquivo tem o paciente
      expect(scenario[:refusals].map { |r| r[:label] })
        .to eq(%i[laudo_rules ceiling_exhausted mfa_required laudo_pdf_outsider signature_outsider review_reason])
      expect(RegulationApacSetting.current.authorization_moment).to eq("before")
    end

    # A-n16 (filter_parameter_logging): as chaves do laudo e o motivo do teto saem [FILTERED].
    it "o log do cenário não tem laudo, CID, justificativa, motivos, CPF, CNS nem nome; as chaves do laudo filtradas" do
      log = scenario[:log]
      expect(log).to include("/regulation_requests", "/regulation/requests", "/authorize", "/regulation/authorizations", "/review",
                             "/oci_close", "/laudo.pdf", "/regulation/apac_exports", "[FILTERED]")
      all_markers.each { |secret| expect(secrecy.contains?(log, secret)).to be(false), "log contém #{secret.inspect}" }

      filter = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)
      keys = %w[laudo clinical_summary cid_principal cid_secondary findings character clinic ceiling_override_reason reason file_base64 cid10
                justification procedures]
      expect(filter.filter(keys.index_with { "x" }).values.uniq).to eq([ "[FILTERED]" ])
      logged = log.scan(/"(laudo|ceiling_override_reason|reason|cid10|justification|procedures)"\s*=>\s*("[^"]*"|\[FILTERED\]|\{[^}]*\}|\[[^\]]*\])/)
      expect(logged.map(&:first).uniq).to include("laudo", "ceiling_override_reason", "reason", "cid10", "justification")
      expect(logged.map(&:last)).to all(include("[FILTERED]"))
    end

    it "eventos do módulo ⊂ ApacCatalog::DOMAIN_EVENTS + os do pedido (26a), só ids e user_id; nenhum evento com marca" do
      allowed = Regulation::ApacCatalog::DOMAIN_EVENTS + CareRegulation::Transition::PUBLISHED_EVENTS.map { |name| "regulation_request.#{name}" }
      module_events = events.select { |event| event.name.match?(secrecy::MODULE_EVENT) }
      expect(module_events.map(&:name)).to include("regulation_authorization.issued", "regulation_authorization.review_denied",
                                                   "fpo_reservation.created", "oci.closed", "apac_export.generated")
      expect(module_events.map(&:name).uniq - allowed).to be_empty
      module_events.each do |event|
        event.payload.each do |key, value|
          expect(key).to match(/\A(user_id|\w+_id)\z/), "#{event.name}.#{key}"
          expect(value.nil? || value.to_s.match?(secrecy::UUID)).to be(true), "#{event.name}.#{key} = #{value.inspect}"
        end
      end
      payloads = events.map { |event| [ event.name, event.payload ] }.to_json
      all_markers.each { |secret| expect(secrecy.contains?(payloads, secret)).to be(false), "evento contém #{secret.inspect}" }
      expect(scenario[:platform_events]).to eq(0)
    end

    it "nenhuma URL do cenário leva marca: só ids, estágio e competência" do
      paths = responses.map { |r| r[:path] }
      expect(paths).to include("/regulation/authorizations?stage=awaiting_review")
      paths.each do |path|
        all_markers.each { |secret| expect(secrecy.contains?(path, secret)).to be(false), "#{path} contém #{secret.inspect}" }
        query = path.split("?", 2)[1]
        expect(query.nil? || query == "stage=awaiting_review" || query.match?(/\Aunit_id=\h{8}-\h{4}-\h{4}-\h{4}-\h{12}\z/)).to be(true), path
      end
    end

    # Contrato §3, §11 (Q25, Q38, Q51, Q55): o laudo só onde o contrato o mostra; o motivo do
    # teto em nenhuma; o da revisão só no detalhe do regulador; CPF e CNS inteiros só no
    # arquivo, no PDF e na assinatura.
    it "o laudo, os motivos e o paciente só nas respostas que o contrato prevê" do
      expect(responses.size).to be > 30
      expect(responses.map { |r| r[:route] }).to include(*secrecy::LAUDO_ROUTES, *secrecy::LISTS,
                                                         "POST /regulation/apac_exports", "GET /regulation/apac_exports/:id/file")
      responses.each do |r|
        where = "#{r[:route]} (#{r[:status]})"
        laudo.each { |secret| expect(secrecy.contains?(r[:haystack], secret)).to be(false), "#{where} contém #{secret.inspect}" } unless
          secrecy::LAUDO_ROUTES.include?(r[:route])
        request_texts.each { |secret| expect(secrecy.contains?(r[:haystack], secret)).to be(false), "#{where} contém #{secret.inspect}" } unless
          secrecy::REQUEST_ROUTES.include?(r[:route])
        expect(secrecy.contains?(r[:haystack], secrecy::CEILING_REASON)).to be(false), "#{where} contém o motivo do teto"
        expect(secrecy.contains?(r[:haystack], secrecy::REVIEW_REASON)).to be(false), "#{where} contém o motivo da revisão" unless
          secrecy::REVIEW_ROUTES.include?(r[:route])
        identity.each { |secret| expect(secrecy.contains?(r[:haystack], secret)).to be(false), "#{where} contém #{secret.inspect}" } unless
          secrecy::IDENTITY_ROUTES.include?(r[:route])
      end
      # Controles: o laudo no detalhe e no PDF (pelo texto extraído); o motivo da revisão só no detalhe da AIH.
      pdf = responses.find { |r| r[:route] == "GET /regulation/requests/:id/laudo.pdf" && r[:status] == 200 }
      expect(pdf[:pdf_text].downcase).to include("quelonita")
      expect(responses.select { |r| secrecy.contains?(r[:haystack], secrecy::REVIEW_REASON) }.map { |r| r[:route] }.uniq)
        .to eq([ "GET /regulation/requests/:id" ])
    end

    # Q38 e Q62 (b): toda lista sem marca nenhuma, sem exceção — a fila e os devolvidos (o pedido por
    # laudo sem cid10 nem justificativa fora da linha de quem pediu) e as do 26b. O nome do paciente
    # (display_name) é do item da fila do 26a e não é marca.
    it "nenhuma lista (fila, devolvidos, authorizations, oci, apac_exports) traz marca; a revisão sem o motivo" do
      lists = responses.select { |r| r[:verb] == "GET" && secrecy::LISTS.include?(r[:route]) }
      expect(lists.map { |r| r[:route] }.uniq).to match_array(secrecy::LISTS)
      lists.each do |r|
        (all_markers - names).each { |secret| expect(secrecy.contains?(r[:haystack], secret)).to be(false), "#{r[:path]} contém #{secret.inspect}" }
        body = JSON.parse(r[:raw])
        expect(secrecy.keys_of(body)).not_to include("laudo", "clinical_summary", "findings", "cid_secondary", "ceiling_override_reason", "file")
      end
      review = responses.find { |r| r[:route] == "POST /regulation/authorizations/:id/review" && r[:status] == 200 }
      expect(secrecy.contains?(review[:haystack], secrecy::REVIEW_REASON)).to be(false)
      expect(JSON.parse(review[:raw])["events"].find { |event| event["status"] == "review_denied" }["reason"]).to be_nil
      # Q46/Q74: skipped só com os ids da autorização e do pedido, a referência, o código SIGTAP do principal e o código do motivo.
      skipped = ids[:export]["skipped"]
      expect(skipped.map { |item| item.keys.sort }.uniq).to eq([ %w[authorization_id reason regulation_request_id request_ref sigtap_code] ])
      expect(skipped.map { |item| item["reason"] }).to all(be_in(secrecy::SKIP_REASONS))
      expect(ids[:exports]["items"].map(&:keys).flatten.uniq).not_to include("file", "skipped")
    end

    it "toda recusa 4xx só com error, path e feature, sem o valor enviado" do
      expected = { laudo_rules: [ "oci_needs_two_secondaries", "procedures" ], ceiling_exhausted: [ "ceiling_exhausted", nil ],
                   mfa_required: [ "mfa_required", nil ], laudo_pdf_outsider: [ "not_found", nil ], signature_outsider: [ "not_found", nil ],
                   review_reason: [ "invalid_request", "reason" ] }
      scenario[:refusals].each do |refusal|
        expect(refusal[:json].values_at("error", "path")).to eq(expected.fetch(refusal[:label])), "#{refusal[:label]}: #{refusal[:json]}"
        expect(refusal[:json].keys - secrecy::REFUSAL_KEYS).to be_empty, "#{refusal[:label]}: #{refusal[:json]}"
        refusal[:sent].each { |sent| expect(secrecy.contains?(refusal[:raw], sent)).to be(false), "#{refusal[:label]} ecoa o valor enviado" }
      end
      failures = responses.select { |r| r[:status].between?(400, 499) }
      expect(failures.size).to eq(scenario[:refusals].size)
      failures.each do |r|
        expect(JSON.parse(r[:raw]).keys - secrecy::REFUSAL_KEYS).to be_empty, "#{r[:path]}: #{r[:raw]}"
        all_markers.each { |secret| expect(secrecy.contains?(r[:haystack], secret)).to be(false), "#{r[:path]} contém #{secret.inspect}" }
      end
    end

    # Contrato §11: laudo, motivo do teto, motivo da revisão, arquivos e o canônico assinado só cifrados no banco.
    it "laudo, motivos e arquivos só cifrados no banco" do
      raw = ids[:raw]
      expect(raw[:laudos].size).to eq(2)
      expect([ raw[:ceiling].size, raw[:review].size, raw[:files].size, raw[:signatures].size ]).to all(be_positive)
      cells = raw.values.flatten.compact.map(&:to_s)
      cells.each { |cell| expect(cell).to start_with("{") } # o envelope do ActiveRecord::Encryption
      text = cells.join("\n")
      (all_markers + %w[elective]).each { |secret| expect(secrecy.contains?(text, secret)).to be(false), "banco contém #{secret.inspect}" }
    end

    it "inspect, to_s, as_json e pretty_print do laudo, da autorização, do andamento e da remessa sem marca" do
      text = ids[:inspects].join("\n")
      expect(ids[:inspects].size).to eq(14)
      all_markers.each { |secret| expect(secrecy.contains?(text, secret)).to be(false), "inspect contém #{secret.inspect}" }
    end
  end
end

# A cifra por cidade e o banco (contrato §11; Q52): todo `encrypts` do módulo na
# re-cifra, e o vínculo da remessa só com ids e a contagem.
RSpec.describe "Sigilo da regulação por laudo (26b) — banco", type: :model do
  it "todo `encrypts` dos modelos do 26b está em CityEncryption::CITY_KEYED_TARGETS e no spec da re-cifra" do
    models = [ RegulationLaudo, RegulationAuthorization, ApacExport, OciQueueExport, RegulationRequestEvent ]
    expected = models.flat_map { |model| model.encrypted_attributes.map { |attribute| [ model, attribute.to_sym ] } }
    expect(expected).to include([ RegulationLaudo, :clinical_summary ], [ RegulationAuthorization, :ceiling_override_reason ], [ ApacExport, :file ],
                                [ RegulationRequestEvent, :reason ])
    expect(expected - CityEncryption::CITY_KEYED_TARGETS.map { |model, attribute| [ model, attribute.to_sym ] }).to be_empty
    spec = File.read(Rails.root.join("spec/jobs/reencryption_job_spec.rb"))
    models.each { |model| expect(spec).to include(model.name) }
  end

  it "apac_export_links (Q52) só tem ids e units: nenhuma coluna de texto" do
    columns = ApacExportLink.columns.to_h { |column| [ column.name, column.type ] }
    expect(columns).to eq("id" => :uuid, "apac_export_id" => :uuid, "performed_procedure_id" => :uuid, "regulation_authorization_id" => :uuid,
                          "units" => :integer)
  end
end

# Contrato §11 e R18: a varredura de fonte (Prism). Platform.audit( e
# DomainEvents.publish( são multilinha: o nó da chamada inteira, nunca a linha.
RSpec.describe "Sigilo da regulação por laudo (26b) — Platform.audit e DomainEvents.publish na fonte" do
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

  def name_of(call)
    arg = call.arguments&.arguments&.first
    arg.unescaped if arg.is_a?(Prism::StringNode)
  end

  def keys_of(call)
    call.arguments.arguments.grep(Prism::KeywordHashNode).flat_map(&:elements).grep(Prism::AssocNode)
        .map { |assoc| assoc.key.respond_to?(:unescaped) ? assoc.key.unescaped : assoc.key.slice }
  end

  def module_files = RegulationApacSecrecy::MODULE_GLOBS.flat_map { |glob| Dir[Rails.root.join(glob).to_s] }.uniq.sort

  def shared_files = RegulationApacSecrecy::SHARED_FILES.map { |path| Rails.root.join(path).to_s }

  def relative(file) = file.delete_prefix("#{Rails.root}/")

  def where(file, call) = "#{relative(file)}:#{call.location.start_line}"

  # Arquivo novo do 26b em app/{commands,services}/regulation não fica fora da varredura: só os do 26c
  # (envio à RNDS: rnds_*, rira_* e os dois comandos dele) são a exclusão.
  it "toda a pasta regulation/ do 26b está nas globs" do
    rnds = %r{/(rnds_[^/]*|rira_[^/]*|retry_rnds_sync|save_rnds_settings)\.rb\z}
    folder = Dir[Rails.root.join("app/{commands,services}/regulation/*.rb").to_s].reject { |file| file.match?(rnds) }
    expect(folder.size).to eq(35)
    expect(folder - module_files).to eq([])
  end

  it "nenhum Platform.audit nos arquivos do 26b (nem nos compartilhados que ele tocou)" do
    files = module_files + shared_files
    # Controle das globs: os 56 arquivos do 26b em app/ (a semente de dev, lib/, entra quando existe).
    expect(module_files.count { |file| relative(file).start_with?("app/") }).to eq(56)
    expect(shared_files).to all(satisfy { |file| File.exist?(file) })

    audits = files.flat_map { |file| calls(file, :audit, "Platform").map { |call| where(file, call) } }
    expect(audits).to eq([])
    # A varredura de texto (sem os comentários) não acha chamada que o Prism não achou.
    code = files.map { |file| File.read(file).lines.reject { |line| line.strip.start_with?("#") }.join }
    expect(code.sum { |text| text.scan(/Platform\s*\.\s*audit\b/).size }).to eq(0)
  end

  it "todo DomainEvents.publish do 26b é do catálogo (ou a trilha), com as chaves só de ids e user_id" do
    allowed = Regulation::ApacCatalog::DOMAIN_EVENTS + %w[clinical_record.viewed]
    publishes = (module_files + shared_files).flat_map { |file| calls(file, :publish, "DomainEvents").map { |call| [ file, call ] } }
    expect(publishes.size).to be >= 6

    publishes.each do |file, call|
      name = name_of(call)
      keys = keys_of(call)
      expect(call.arguments.arguments.grep(Prism::KeywordHashNode).flat_map(&:elements).grep(Prism::AssocSplatNode)).to be_empty, where(file, call)
      expect(keys).to all(match(/\A(user_id|\w+_id|\w+_ids)\z/)), "#{where(file, call)}: #{keys}"
      if name
        expect(allowed).to include(name), "#{where(file, call)}: #{name}"
      else
        expect(RegulationApacSecrecy::DYNAMIC_PUBLISH.fetch(relative(file), nil)).to match_array(keys), "#{where(file, call)}: nome dinâmico"
      end
    end
    published = publishes.filter_map { |_, call| name_of(call) }.uniq
    # Task 14 (estacionada): oci_queue_export.generated ainda sem quem publique.
    expect(Regulation::ApacCatalog::DOMAIN_EVENTS - published - %w[fpo_reservation.created fpo_reservation.released])
      .to eq(%w[oci_queue_export.generated])
  end
end
