# app/services/signatures/canonical.rb
# JSON canônico da consulta, do adendo e do documento clínico (ADR 0032; ADR
# 0033; spec §7; contrato §10; esquema clinical-document-v1 da tag
# clinical-v1.1.0 em config/clinical/clinical-document-v1.json): o
# registro estruturado assinado em CAdES (fonte de verdade), na forma EXATA dos
# esquemas da tag clinical-v1.0.0 do contracts (commit ff7df1d), copiados sem
# alteração em config/clinical/consultation-v1.json e
# config/clinical/consultation-addendum-v1.json (mude a cópia só com tag nova;
# o vetor e os exemplos ficam em spec/fixtures/clinical/). Fechados: o que não
# está no esquema não entra. Texto vazio = null; horários UTC com Z; CPF, CNES,
# IBGE e CBO só dígitos; care_type, condutas e height_cm inteiros; todo exame
# com a competência SIGTAP (AAAAMM) gravada no ato. O cabeçalho lê o CityProfile, a unidade, o profissional e o paciente ATUAIS;
# o canonical_json gravado na assinatura é o definitivo (nunca se regera um
# documento já assinado). Determinístico para um mesmo estado (a ordem das
# chaves é a do RFC 8785).
require "json_schemer"

module Signatures
  module Canonical
    CONSULTATION_SCHEMA = "rotasaude.consultation.v1".freeze
    ADDENDUM_SCHEMA = "rotasaude.consultation_addendum.v1".freeze
    DOCUMENT_SCHEMA = "rotasaude.clinical_document.v1".freeze
    LAB_REPORT_SCHEMA = Lab::ReportContent::SCHEMA
    # Módulo 26b (Task 15): esquema da clinical-v1.3.0 do contracts (ainda sem
    # tag; SHA-256 preso em spec/services/signatures/canonical_vector_spec.rb).
    LAUDO_SCHEMA = "rotasaude.regulation_laudo.v1".freeze
    SCHEMA_FILES = { CONSULTATION_SCHEMA => Rails.root.join("config/clinical/consultation-v1.json"),
                     ADDENDUM_SCHEMA => Rails.root.join("config/clinical/consultation-addendum-v1.json"),
                     DOCUMENT_SCHEMA => Rails.root.join("config/clinical/clinical-document-v1.json"),
                     LAB_REPORT_SCHEMA => Lab::ReportContent::SCHEMA_PATH,
                     LAUDO_SCHEMA => Rails.root.join("config/clinical/regulation-laudo-v1.json") }.freeze

    class Invalid < StandardError; end

    Built = Data.define(:document, :json, :sha256) do
      def inspect = "#<Signatures::Canonical::Built #{sha256}>"
      alias_method :to_s, :inspect
    end

    module_function

    def for(document)
      case document
      when Consultation then consultation(document)
      when ConsultationAddendum then addendum(document)
      when ClinicalDocument then clinical_document(document)
      when LabReport then lab_report(document)
      when RegulationLaudo then regulation_laudo(document)
      else raise ArgumentError, "documento fora do catálogo"
      end
    end

    def consultation(consultation)
      raise Invalid, "not_finalized" unless consultation.finalized?

      own = ->(relation) { relation.where(addendum_id: nil).order(:created_at, :id) }
      body = {
        "id" => consultation.id, "started_at" => time(consultation.started_at),
        "finalized_at" => time(consultation.finalized_at), "care_type" => consultation.care_type,
        "subjective" => text(consultation.subjective), "objective" => text(consultation.objective),
        "assessment" => text(consultation.assessment), "plan" => text(consultation.plan), "vitals" => vitals(consultation),
        "evaluated_problems" => own.call(consultation.problem_items).map do |row|
          problem(row.terminology, row.code, row.terminology_release_id, row.action, row.onset_on, row.onset_precision)
        end,
        "conducts" => own.call(consultation.conducts).pluck(:code),
        "exam_requests" => own.call(consultation.exam_requests).map { |row| exam(row.sigtap_code, row.sigtap_competence, row.cid10_justification) },
        "outcome" => outcome(consultation.attendance)
      }
      built(CONSULTATION_SCHEMA, header(consultation, consultation.author_user)
                                   .merge("schema" => CONSULTATION_SCHEMA, "consultation" => body))
    end

    # O adendo é só da autora da consulta (19a, revisão da leitura; override 6):
    # o CBO do cabeçalho é o da consulta.
    def addendum(addendum, chain: {})
      consultation = addendum.consultation
      body = { "consultation_id" => consultation.id, "id" => addendum.id, "created_at" => time(addendum.created_at),
               "reason" => addendum.reason, "text" => addendum.text, "changes" => changes(addendum.item_changes),
               "previous_sha256" => previous_sha256(addendum, chain: chain) }
      built(ADDENDUM_SCHEMA, header(consultation, addendum.author_user)
                               .merge("schema" => ADDENDUM_SCHEMA, "addendum" => body))
    end

    # ADR 0033 (contrato §12): documento clínico da consulta, na forma do
    # esquema clinical-document-v1 (tag clinical-v1.1.0). O da recepção (sem
    # consulta) nunca é assinado. Módulo 31 (P28): o da ação do CAPS assina
    # como o da consulta, com o CAPS da ação no cabeçalho — no atestado, sem
    # o nome (P48: "Centro de Atenção Psicossocial" e o CNES, como o impresso).
    def clinical_document(document)
      raise Invalid, "not_signable" if document.notification_record?
      raise Invalid, "not_signable" unless (document.consultation_id || document.psychosocial_action_id) && document.patient

      head = header_for(unit: document.health_unit, author: document.author_user, cbo_code: document.cbo_code,
                        patient: document.patient)
      head["unit"] = head["unit"].merge("name" => ClinicalDocument::CAPS_UNIT_LABEL) if document.generic_unit?
      body = { "id" => document.id, "kind" => document.kind, "issued_at" => time(document.issued_at),
               "replaces_document_id" => document.replaces_document_id }
      built(DOCUMENT_SCHEMA, head.merge("schema" => DOCUMENT_SCHEMA, "document" => body,
                                        "content" => ClinicalDocuments::Canonical.content(document)))
    end

    # ADR 0037: o laudo assina o JSON CONGELADO na liberação (lab_reports.content);
    # o sha256 é o content_sha256 (mesma serialização RFC 8785).
    def lab_report(report)
      raise Invalid, "not_signable" unless report.status == "pending_signature"

      built(LAB_REPORT_SCHEMA, report.content_data).tap do |canonical|
        # O que se assina é exatamente o que foi congelado (nunca um laudo regerado).
        raise Invalid, "content_mismatch" unless canonical.sha256 == report.content_sha256
      end
    end

    # Módulo 26b (Task 15; contrato §3; esquema regulation-laudo-v1): o laudo do
    # pedido por laudo já promovido (o rascunho nunca se assina). Cabeçalho do
    # solicitante (unidade solicitante, o profissional e o CBO do pedido, o
    # paciente); `request` com os procedimentos na forma de laudo_procedures;
    # `laudo` com o texto (findings e cid_secondary vazios = null); character e
    # clinic só na AIH (chave ausente nas demais). Paciente sem CPF não passa no
    # esquema (Q12: nem se abre o pedido; o laudo sai impresso).
    def regulation_laudo(laudo)
      request = laudo.regulation_request
      raise Invalid, "not_signable" if request.status == "draft" || request.requested_at.nil?

      head = header_for(unit: request.requester_unit, author: request.requester_user, cbo_code: request.requester_cbo,
                        patient: request.patient)
      body = { "id" => request.id, "authorization_kind" => request.authorization_kind, "requested_at" => time(request.requested_at),
               "procedures" => laudo_procedures(request) }
      content = { "clinical_summary" => text(laudo.clinical_summary), "cid_principal" => laudo.cid_principal,
                  "cid_secondary" => text(laudo.cid_secondary), "findings" => text(laudo.findings) }
      content.merge!("character" => laudo.character, "clinic" => laudo.clinic) if request.authorization_kind == "aih"
      built(LAUDO_SCHEMA, head.merge("schema" => LAUDO_SCHEMA, "request" => body, "laudo" => content))
    end

    # Q51, Q56, Q57: o rótulo e a competência de cada procedimento são os da
    # SIGTAP em vigor no ATO que gerou o canônico — a promoção ou o último
    # complemento do laudo não assinado (RegulationLaudo#act_at) —, a mesma
    # release do LaudoRules desse ato; nunca a release mais nova nem a ativada
    # depois. O principal primeiro; depois a ordem gravada. Código sem rótulo na
    # release sai com label nil (o esquema recusa; o PDF mostra "—"). Também a
    # fonte do Regulation::LaudoPdf (antes da assinatura).
    def laudo_procedures(request)
      act = request.laudo&.act_at || request.requested_at
      release = act && Terminology::Sigtap.release_in_force(act)
      rows = request.requested_procedures.to_a
      names = release ? SigtapProcedure.where(release_id: release.id, code: rows.map(&:sigtap_code)).pluck(:code, :name).to_h : {}
      principal, others = rows.partition { |row| row.role == "principal" }
      (principal + others).map do |row|
        { "sigtap_code" => row.sigtap_code, "competence" => release&.version, "label" => names[row.sigtap_code],
          "role" => row.role, "quantity" => row.quantity }
      end
    end

    # Desvio 1 (esquema do contracts): o canonical_sha256 do documento ASSINADO
    # anterior da mesma consulta, na ordem de criação; os já preparados no MESMO
    # lote (chain) contam como assinados (se um falhar, os seguintes da consulta
    # não são assinados — Signing); nenhum → o sha256 do JSON canônico da consulta.
    def previous_sha256(addendum, chain: {})
      consultation = addendum.consultation
      earlier = consultation.addenda
                            .where("(consultation_addenda.created_at, consultation_addenda.id) < (?, ?)", addendum.created_at, addendum.id)
                            .order(created_at: :desc, id: :desc).pluck(:id)
      signed = Signature.where(document_type: "ConsultationAddendum", document_id: earlier).pluck(:document_id, :canonical_sha256).to_h
      earlier.each do |id|
        sha = chain[[ "ConsultationAddendum", id ]] || signed[id]
        return sha if sha
      end

      chain[[ "Consultation", consultation.id ]] ||
        Signature.where(document_type: "Consultation", document_id: consultation.id).pick(:canonical_sha256) ||
        consultation(consultation).sha256
    end

    # A mensagem leva só ponteiros e palavras-chave do esquema, nunca valores.
    def validate!(schema_name, document)
      errors = schema(schema_name).validate(document).first(5)
      return document if errors.empty?

      raise Invalid, "documento fora do esquema #{schema_name}: " \
                     "#{errors.map { |e| "#{e['data_pointer'].presence || '(root)'} #{e['type']}" }.join('; ')}"
    end

    def built(schema_name, document)
      validate!(schema_name, document)
      json = Jcs.dump(document)
      Built.new(document: document, json: json, sha256: Digest::SHA256.hexdigest(json))
    end

    def header(consultation, author)
      header_for(unit: consultation.attendance.health_unit, author: author, cbo_code: consultation.cbo_code,
                 patient: consultation.patient)
    end

    def header_for(unit:, author:, cbo_code:, patient:)
      profile = CityProfile.current
      professional = author.professional
      council = professional && { "name" => professional.council, "state" => professional.council_state,
                                  "registration_number" => professional.registration_number }
      { "city" => { "ibge_code" => profile&.ibge_code.presence, "name" => profile&.name.presence || Current.city&.name },
        "unit" => { "cnes" => unit.cnes.presence, "name" => unit.name },
        "professional" => { "name" => professional&.professional_name, "cpf" => professional&.cpf,
                            "cbo_code" => cbo_code, "council" => council },
        "patient" => { "display_name" => patient.display_name, "cpf" => patient.cpf, "birth_date" => patient.birth_date.presence } }
    end

    # item_changes do adendo (contrato do 19a §9; `changes` é do ActiveModel::Dirty):
    # chave presente = mudou. conducts e exam_requests são as listas FINAIS e
    # saem sempre que a chave existe — exam_requests [] = todos cancelados
    # (override 2). evaluated_problems só é gravado com eventos.
    def changes(stored)
      raw = stored.to_h.stringify_keys
      result = {}
      if raw.key?("evaluated_problems")
        result["evaluated_problems"] = Array(raw["evaluated_problems"]).map do |item|
          problem(item["terminology"], item["code"], item["release_id"], item["action"], item["onset_on"], item["onset_precision"])
        end
      end
      result["conducts"] = Array(raw["conducts"]).map(&:to_i) if raw.key?("conducts")
      if raw.key?("exam_requests")
        result["exam_requests"] = Array(raw["exam_requests"]).map do |item|
          exam(item["sigtap_code"], item["sigtap_competence"], item["cid10_justification"])
        end
      end
      result
    end

    def problem(terminology, code, release_id, action, onset_on, onset_precision)
      { "terminology" => terminology, "code" => code, "label" => ClinicalTerms.label(terminology, code, release_id),
        "release" => release_version(release_id), "action" => action,
        "onset_on" => onset_on.respond_to?(:iso8601) ? onset_on.iso8601 : onset_on.presence,
        "onset_precision" => onset_precision.presence }.compact
    end

    # A competência é a gravada no ato (consultation_exam_requests.sigtap_competence
    # ou item_changes[*].sigtap_competence): o rótulo sai da mesma tabela.
    def exam(code, competence, cid10)
      { "sigtap_code" => code, "competence" => competence, "label" => ClinicalTerms::SigtapExams.label(code, competence),
        "cid10_justification" => cid10.presence }.compact
    end

    # Só as medidas preenchidas; IMC nulo não entra (o esquema recusa null).
    def vitals(consultation)
      Screenings::VitalSigns.json(consultation.vitals).merge("bmi" => Screenings::VitalSigns.bmi(consultation.vitals))
                            .compact.transform_keys(&:to_s)
    end

    def outcome(attendance)
      { "code" => attendance.outcome, "referral_unit_cnes" => attendance.referral_unit&.cnes.presence,
        "referral_note" => text(attendance.referral_note) }.compact
    end

    def release_version(id) = id && TerminologyRelease.where(id: id).pick(:version)
    def text(value) = value.presence
    def time(value) = value&.utc&.iso8601

    # Como Protocols::Validation::Schema: o esquema lido do arquivo copiado.
    def schema(name)
      @schemas ||= {}
      @schemas[name] ||= JSONSchemer.schema(JSON.parse(File.read(SCHEMA_FILES.fetch(name))))
    end
    private_class_method :built, :header, :header_for, :changes, :problem, :exam, :vitals, :outcome, :release_version, :text, :time, :schema
  end
end
