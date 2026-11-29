# Junção da linha do tempo (ADR 0035; spec §4): cada fornecedor devolve até
# limit + 1 entradas depois do cursor; aqui junta, ordena pela chave total e
# corta. Se sobrou alguma, há próxima página e next_before é o cursor da
# última entrada mostrada.
module Timeline
  module Query
    DEFAULT_LIMIT = 50
    MAX_LIMIT = 100
    DOCUMENT_KINDS = %w[clinical_document controlled_notification].freeze
    DECLARED_KINDS = %w[triage appointment].freeze
    # 27a (H7): só o profissional vê; nunca entra na visão do cidadão. 24b
    # (contrato §12): a atividade coletiva também. 27 insumos (D18): a inscrição
    # em programa de insumos também.
    PROFESSIONAL_ONLY_KINDS = %w[dispensation collective_activity supply_enrollment].freeze
    # Módulo 31 (ADR 0049; contrato §10, P18): os kinds do CAPS ficam FORA de
    # Timeline::KINDS, então o cidadão, o PEC externo e todo filtro que valida
    # contra KINDS nunca os veem. O marcador do vínculo entra só na lista do
    # profissional (PROFESSIONAL_KINDS); a fonte do CAPS, só na rota da equipe
    # lotada (GET /psychosocial/enrollments/:id/timeline), sempre recortada
    # pelo CAPS da matrícula (`psychosocial_unit_id`). O cursor aceita os dois.
    LINK_KINDS = %w[psychosocial_link].freeze
    CAPS_ONLY_KINDS = %w[psychosocial].freeze
    PROFESSIONAL_KINDS = (Timeline::KINDS + LINK_KINDS).freeze
    CURSOR_KINDS = (PROFESSIONAL_KINDS + CAPS_ONLY_KINDS).freeze
    SOURCES = {
      "triage" => Sources::TriageSource, "attendance" => Sources::AttendanceSource,
      "screening" => Sources::ScreeningSource, "appointment" => Sources::AppointmentSource,
      "consultation" => Sources::ConsultationSource, "clinical_document" => Sources::ClinicalDocumentSource,
      "controlled_notification" => Sources::ControlledNotificationSource, "campaign" => Sources::CampaignSource,
      "exam" => Sources::ExamSource, "procedure" => Sources::ProcedureSource,
      "dispensation" => Sources::DispensationSource, "vaccination" => Sources::VaccinationSource,
      "transport" => Sources::TransportSource, "psychosocial" => Sources::PsychosocialSource,
      "psychosocial_link" => Sources::PsychosocialLinkSource, "urgency" => Sources::UrgencySource,
      "home_visit" => Sources::HomeVisitSource, "collective_activity" => Sources::CollectiveActivitySource,
      "supply_enrollment" => Sources::SupplyEnrollmentSource
    }.freeze
    # Módulo 32a (contrato §14 Q13, Q25): fontes com recorte próprio na visão
    # do cidadão (`citizen_view: true`) — a urgência só fechada, sem óbito nem
    # registro por engano; o procedimento sem as linhas do BPA da urgência
    # (a entrada da urgência já resume a visita). Módulo 24b (§12, Q22): a
    # visita domiciliar só realizada e não retirada, na forma fixa, ao
    # meio-dia local do dia; fora de DECLARED_KINDS (só o par validado; Q23).
    CITIZEN_FILTERED_KINDS = %w[urgency procedure home_visit].freeze
    # Contrato §14 Q27: a página do PEC externo (`pec_view: true`) recebe a
    # urgência na forma do profissional, sem o registro por engano nem o
    # provisório. As outras fontes não mudam no PEC.
    PEC_FILTERED_KINDS = %w[urgency].freeze

    Page = Data.define(:entries, :next_before)

    module_function

    # `active_vaccinations_only: true` (cidadão e PEC externo): a vacina só traz doses ativas, sem canceladas (29; W4).
    # `citizen_view: true` (só o histórico do cidadão): o recorte de CITIZEN_FILTERED_KINDS.
    # `pec_view: true` (só a página do PEC externo): o recorte de PEC_FILTERED_KINDS.
    # `psychosocial_unit_id`: o CAPS da matrícula, único recorte da fonte do CAPS (sem ele, a fonte não traz nada).
    def call(person:, kinds: Timeline::KINDS, before: nil, limit: DEFAULT_LIMIT, from: nil, to: nil, active_vaccinations_only: false,
             psychosocial_unit_id: nil, citizen_view: false, pec_view: false)
      rows = kinds.flat_map do |kind|
        args = { person: person, before: before, limit: limit + 1, from: from, to: to }
        args[:active_only] = true if active_vaccinations_only && kind == "vaccination"
        args[:health_unit_id] = psychosocial_unit_id if CAPS_ONLY_KINDS.include?(kind)
        args[:citizen] = true if citizen_view && CITIZEN_FILTERED_KINDS.include?(kind)
        args[:pec] = true if pec_view && PEC_FILTERED_KINDS.include?(kind)
        SOURCES.fetch(kind).entries(**args)
      end
      rows.sort_by!(&:sort_key)
      page = rows.first(limit)
      Page.new(entries: page, next_before: rows.size > limit ? Cursor.encode(page.last) : nil)
    end

    def limit(raw)
      value = raw.is_a?(Integer) ? raw : (raw.is_a?(String) && raw.match?(/\A\d+\z/) ? raw.to_i : nil)
      return DEFAULT_LIMIT if value.nil? || value < 1

      [ value, MAX_LIMIT ].min
    end

    def citizen_kinds(verified:, documents:)
      return DECLARED_KINDS.dup unless verified

      kinds = Timeline::KINDS - PROFESSIONAL_ONLY_KINDS
      documents ? kinds : kinds - DOCUMENT_KINDS
    end
  end
end
