# Formas JSON da regulação (contrato §2 `<regulation_request>`). Montadas na
# mão: o as_json dos modelos é redigido de propósito (R18). Quem chama a forma
# nominal grava a trilha (CareRegulation::Trail); aqui não há leitura de trilha
# nem dado em log.
module CareRegulation
  module Json
    module_function

    # events: true traz o andamento (detalhe, 201 e a lista da consulta);
    # list_item é a mesma forma sem `events`.
    # Módulo 26b (contrato §3, §11; pré-voo A-n12; Q13, Q25): o list_item ganha
    # só o `authorization_kind`; a forma com `events` ganha os `procedures`
    # (código SIGTAP, sem dado clínico), na OCI o `oci` (encerramento, Task
    # 11) e, só com `laudo: true`, o `laudo`
    # (nulo no BPA). `laudo: true` só na lista da consulta da autora, no
    # detalhe do regulador, na resposta das decisões e, nos devolvidos e no
    # complemento, a quem lê o laudo (RegulationRequest#laudo_reader?: quem
    # pediu OU o regulador; Q25, Q64). A fila (list_item) nunca traz o laudo.
    # Q38: `review_reason: true` no detalhe do regulador (GET
    # /regulation/requests/:id) e nas respostas das decisões do regulador: o
    # motivo do `review_denied` aparece como os do 26a. Escondido (nulo) só na
    # resposta do POST da revisão, no complemento (lado de quem pede) e nas
    # listas (da consulta e dos devolvidos).
    # Q62 (b): `clinical: false` (a fila; nos devolvidos e na resposta do
    # complemento, a linha de quem não lê o laudo, RegulationRequest#laudo_reader?:
    # quem pediu OU o regulador — Q64) devolve `cid10`, `ciap2` (Q72: a CIAP-2
    # segue o CID-10) e `justification` nulos
    # no pedido por laudo (LAUDO_KINDS); as chaves ficam e o BPA do 26a não
    # muda. Onda final (item 3 b): no mesmo caso, o `reason` do andamento
    # `pending` sai nulo — o do complemento é a justificativa nova
    # (CareRegulation::Complement); o da criação e o da volta à fila depois da
    # falta já são nulos. Os motivos do regulador (returned, denied, cancelled)
    # não são do laudo e ficam.
    # Onda final (item 5): as listas passam `batch` (Json.batch das linhas da
    # página): a reserva viva, a linha da FPO, o saldo, os solicitados e os
    # nomes SIGTAP lidos em lote. Sem `batch` (uma linha), lê na hora.
    def request(r, events: true, today: Time.zone.today, laudo: false, review_reason: false, clinical: true, batch: nil)
      json = list_item(r, today: today, clinical: clinical, batch: batch)
      return json unless events

      json = json.merge(procedures: procedures(r, today, batch))
      json = json.merge(oci: oci(r)) if r.authorization_kind == "oci"
      json = json.merge(laudo: laudo_json(r, batch)) if laudo
      hide_complement = !clinical && Regulation::ApacCatalog::LAUDO_KINDS.include?(r.authorization_kind)
      json.merge(events: r.events.map { |e| event(e, review_reason: review_reason, complement_reason: !hide_complement) })
    end

    # O lote de uma página de pedidos (onda final, item 5): reservas vivas das
    # autorizações mostradas (com a linha), saldos das linhas, os solicitados
    # dos pedidos com reserva viva e, com `procedures: true`, os nomes SIGTAP de
    # todos os solicitados — um punhado de consultas, qualquer que seja o
    # tamanho da página.
    # Q74: `signed` (com `laudo: true`): laudo_id → signed_at das assinaturas gravadas dos laudos da
    # página, numa consulta só; nulo quando a lista não mostra o laudo.
    Batch = Data.define(:reservations, :balances, :names, :signed)

    def batch(rows, today: Time.zone.today, procedures: false, laudo: false)
      rows = rows.to_a
      shown = rows.filter_map { |r| shown_authorization(r) }.select(&:financing)
      live = shown.empty? ? {} : FpoReservation.live.where(regulation_authorization_id: shown.map(&:id)).preload(:fpo_line)
                                                .index_by(&:regulation_authorization_id)
      balances = Regulation::Reservations.balances(live.values.map(&:fpo_line).uniq)
      with_live = rows.select { |r| (found = shown_authorization(r)) && live.key?(found.id) }
      wanted = procedures ? rows : with_live
      ActiveRecord::Associations::Preloader.new(records: wanted, associations: :requested_procedures).call if wanted.any?
      codes = procedures ? rows.flat_map { |r| r.requested_procedures.map { |row| [ "procedure", row.sigtap_code ] } }.uniq : []
      names = codes.empty? ? {} : Targets.names_for(codes, on: today)
      Batch.new(reservations: live, balances: balances, names: names, signed: laudo ? signed_at_of(rows) : nil)
    end

    # laudo_id → signed_at (pedido de assinatura `signed`, a fonte do RegulationLaudo#signed_signature).
    def signed_at_of(rows)
      ids = rows.filter_map { |r| r.laudo&.id }
      return {} if ids.empty?

      Signature.joins(:signature_request).where(signature_requests: { document_type: "RegulationLaudo", document_id: ids, status: "signed" })
               .pluck("signature_requests.document_id", :signed_at).to_h
    end

    def list_item(r, today: Time.zone.today, clinical: true, batch: nil)
      shown = clinical || !Regulation::ApacCatalog::LAUDO_KINDS.include?(r.authorization_kind)
      { id: r.id, patient: patient(r.patient), type: r.target_type, authorization_kind: r.authorization_kind,
        target: { code: r.target_code, name: r.target_name },
        cid10: shown ? r.cid10 : nil, ciap2: shown ? r.ciap2 : nil, justification: shown ? r.justification : nil, suggested_color: r.suggested_color,
        color: r.color, color_reason: r.color_reason, status: r.status, requested_at: r.requested_at&.iso8601,
        due_on: r.due_on&.iso8601, overdue: r.overdue?(today), requester: requester(r), consultation_id: r.consultation_id,
        authorization: authorization(r, batch), appointment_request_id: r.appointment_request_id, schedule: schedule(r),
        outcome: outcome(r), misses: r.misses, external: external(r), state_regulated: r.state_regulated, version: r.version }
    end

    # Encerramento da OCI (Task 11; Q7): só no pedido `oci` (as outras formas
    # não mudam); campos nulos enquanto aberta.
    def oci(r)
      { outcome: r.oci_outcome, exit_reason: r.oci_exit_reason, closed_at: r.oci_closed_at&.iso8601 }
    end

    # O laudo do pedido por laudo (o cid_principal é o cid10 do pedido, Q6); nulo no BPA.
    # Q74: `signed_at` é o instante da assinatura gravada (RegulationLaudo#signed_signature,
    # a mesma do `laudo_signed` do complemento); nulo enquanto não assinado.
    def laudo_json(r, batch = nil)
      found = r.laudo
      found && { version: found.version, clinical_summary: found.clinical_summary, cid_principal: found.cid_principal,
                 cid_secondary: found.cid_secondary, findings: found.findings, character: found.character, clinic: found.clinic,
                 signed_at: signed_at(found, batch)&.iso8601 }
    end

    def signed_at(laudo, batch)
      batch&.signed ? batch.signed[laudo.id] : laudo.signed_signature&.signed_at
    end

    # Os procedimentos solicitados, na ordem gravada, com o nome da SIGTAP de hoje.
    def procedures(r, today, batch = nil)
      rows = r.requested_procedures.to_a
      return [] if rows.empty?

      names = batch ? batch.names : Targets.names_for(rows.map { |row| [ "procedure", row.sigtap_code ] }, on: today)
      rows.map do |row|
        { id: row.id, sigtap_code: row.sigtap_code, name: names[[ "procedure", row.sigtap_code ]], role: row.role,
          quantity: row.quantity, performed_at: row.performed_at&.iso8601, performed_source: row.performed_source }
      end
    end

    def patient(patient)
      { id: patient.id, display_name: patient.display_name }.merge(Patients::IdentifierJson.call(patient))
    end

    def requester(r)
      { name: Screenings::Json.staff_name(r.requester_user), cbo: r.requester_cbo,
        unit: { id: r.requester_unit_id, name: r.requester_unit.name } }
    end

    # A autorização vigente só em authorized/scheduled; realizado ou encerrado
    # pela segunda falta mostra a última, mesmo liberada; nas demais situações
    # nula — a autorização consumida por uma falta não é liberada (a falta não
    # devolve a vaga), mas o pedido de volta em pending (e o que vier dele:
    # returned, denied, cancelled) não a tem mais (acréscimo do controlador,
    # Task 10).
    VIGENTE_STATUSES = %w[authorized scheduled].freeze
    LAST_STATUSES = %w[completed closed].freeze

    # Regulado pelo estado (state_regulated) não usa a cota municipal: nunca
    # mostra autorização, mesmo a antiga e consumida de antes da falta.
    def authorization(r, batch = nil)
      found = shown_authorization(r)
      return nil unless found

      offer = found.care_offer
      provider = offer.care_provider
      { offer_id: offer.id, provider: { id: provider.id, name: provider.name, kind: provider.kind }, month: offer.month_label,
        skip_reason: found.skip_reason, at: found.created_at.iso8601,
        by: { name: Screenings::Json.staff_name(found.authorized_by_user) } }.merge(apac_authorization(r, found, batch))
    end

    # A autorização que a forma mostra (ou nil).
    def shown_authorization(r)
      return nil if r.state_regulated

      case r.status
      when *VIGENTE_STATUSES then r.current_authorization
      when *LAST_STATUSES then r.authorizations.last
      end
    end

    # Módulo 26b (contrato §4; Q9; pré-voo B2): número, estágio, validade,
    # financiamento e a reserva VIVA da autorização (linha, valor e saldo lidos
    # de fpo_reservations, não do retrato gravado na autorização). O motivo de
    # passar do teto nunca sai: só `ceiling_overridden`. `reservation_mismatch`:
    # a reserva viva ficou numa competência diferente da que ela segue
    # (Regulation::PerformedLink.reservation_competence, a mesma do move!: na
    # AIH o principal realizado; senão o realizado mais recente — Q9, Q40).
    # Autorização do 26a (sem financiamento) não lê reserva.
    def apac_authorization(r, found, batch = nil)
      live = found.financing && (batch ? batch.reservations[found.id] : FpoReservation.live.find_by(regulation_authorization_id: found.id))
      line = live&.fpo_line
      balance = line && (batch ? batch.balances.fetch(line.id) : Regulation::Reservations.balance(line))
      { authorization_kind: found.authorization_kind, number: found.number, stage: found.stage,
        valid_from_competence: found.valid_from_competence, valid_until_competence: found.valid_until_competence,
        financing: found.financing, faec_program: found.faec_program, reserved_cents: live&.cents,
        fpo_line: line && { id: line.id, level: line.level, code: line.code, amount_cents: line.amount_cents,
                            complement_cents_per_unit: line.complement_cents_per_unit,
                            balance_cents: balance },
        budget_source: found.budget_source,
        ceiling_overridden: found.read_attribute_before_type_cast("ceiling_override_reason").present?,
        reservation_mismatch: mismatch?(r, live) }
    end

    def mismatch?(r, live)
      return false unless live

      competence = Regulation::PerformedLink.reservation_competence(r.authorization_kind, r.requested_procedures)
      competence.present? && competence != live.competence
    end

    def schedule(r)
      return nil unless r.scheduled_at

      provider = r.care_provider
      { at: r.scheduled_at.iso8601, place: r.schedule_place, notes: r.schedule_notes,
        care_provider: provider && { id: provider.id, name: provider.name } }
    end

    # `completed` realizado; `missed` quando a segunda falta fechou o pedido
    # (o último evento missed levou a closed; missed nunca é a situação
    # atual); senão nulo.
    def outcome(r)
      return "completed" if r.status == "completed"
      return "missed" if r.status == "closed" && r.misses >= Catalog::MAX_MISSES

      nil
    end

    def external(r)
      r.external_number && { system: r.external_system, number: r.external_number }
    end

    # <provider> (contrato §6): a unidade só no prestador próprio.
    def provider(record)
      unit = record.health_unit
      { id: record.id, name: record.name, cnes: record.cnes, kind: record.kind,
        health_unit: unit && { id: unit.id, name: unit.name }, ibge_code: record.ibge_code, active: record.active,
        default_performer_cbo: record.default_performer_cbo }
    end

    # Configurações do envio à RNDS (módulo 26c; contrato §5).
    def rnds_settings(setting)
      { priority_by_color: setting.priority_by_color, specialty_sigtap: setting.specialty_sigtap,
        default_sigtap: Regulation::RndsLimits::DEFAULT_SIGTAP, send_external: setting.send_external, version: setting.version }
    end

    # <offer> (contrato §2): used vem da Quota (contagem das autorizações não
    # liberadas), available = quantity - used. `name` do alvo quando quem
    # chama já o resolveu em lote (Targets.names_for).
    def offer(record, used:, name: nil)
      name ||= Targets.name_for(type: record.target_type, code: record.target_code) || record.target_code
      owner = record.care_provider
      { id: record.id, provider: { id: owner.id, name: owner.name, kind: owner.kind },
        target: { type: record.target_type, code: record.target_code, name: name },
        month: record.month_label, quantity: record.quantity, used: used, available: Quota.available(record, used: used),
        performer_cbo: record.performer_cbo }
    end

    # `by` nulo quando o evento é do sistema (by_user_id nulo). Módulo 26b
    # (Task 9; B7; Q38): o motivo da negativa da revisão (`review_denied`) fica
    # cifrado no andamento e só volta com `review_reason: true` (detalhe e
    # decisões do regulador); senão reason nulo. Nunca em lista, log, URL nem
    # evento.
    HIDDEN_REASON_STATUSES = %w[review_denied].freeze
    # O andamento do complemento (Transition: pending ← complemented) leva a justificativa.
    COMPLEMENT_STATUS = "pending".freeze

    def event(e, review_reason: false, complement_reason: true)
      hidden = (HIDDEN_REASON_STATUSES.include?(e.status) && !review_reason) || (e.status == COMPLEMENT_STATUS && !complement_reason)
      { status: e.status, at: e.created_at.iso8601, by: e.by_user_id ? { name: Screenings::Json.staff_name(e.by_user) } : nil,
        reason: hidden ? nil : e.reason }
    end
  end
end
