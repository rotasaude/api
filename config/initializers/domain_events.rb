# Bindings evento → consumer. Ver ADR-0004.
# Adicionar consumidor = uma linha aqui + queue_as no job.
Rails.application.config.to_prepare do
  DomainEvents.registry.clear

  DomainEvents.bind "triage.completed", to: [GenerateReportJob, UpdateDashboardJob, NotifyCitizenJob]

  # published_at só é marcado quando o PRIMEIRO (e único) consumer termina com
  # sucesso (ver IdempotentConsumer) — não quando o evento é apenas
  # enfileirado. ResendPendingAlertsJob confia nisso: ele redespacha todo
  # triage.urgent com published_at IS NULL. Ligar um segundo consumer aqui
  # divide essa garantia entre dois "primeiros terminam", enfraquecendo a rede
  # de segurança do resend sem levantar erro nenhum.
  DomainEvents.bind "triage.urgent", to: AlertMunicipalityJob

  # Eventos só de auditoria — sem consumidores. A linha existe para tornar
  # explícito que ninguém escuta, e não por esquecimento.
  DomainEvents.bind "consent.given",   to: []

  DomainEvents.bind "consent.revoked", to: [AnonymizeRevokedTriageJob, RecordConsentRevocationJob, ForgetRevokedTriageMetricsJob]

  # A2 (fix final do autenticador pendente): auditoria da promoção do segundo
  # fator (Mfa::PendingEnrollment#confirm). Sem consumidor, de propósito.
  DomainEvents.bind "user.authenticator_replaced", to: []

  # F2 (final-fix-brief.md): auditoria do uso de código de recuperação para
  # aprovar step-up (MfaController#step_up). Sem consumidor, de propósito —
  # mesmo caso de user.authenticator_replaced acima.
  DomainEvents.bind "user.recovery_code_used", to: []

  # Validação presencial (spec 2026-09-24): trilha; a prova é citizen_verifications.
  DomainEvents.bind "citizen.verified", to: []
  DomainEvents.bind "citizen.verification_revoked", to: []

  # Exclusão do cadastro (ADR 0026): trilha do pedido; payload só {request_id}.
  DomainEvents.bind "citizen.erasure_requested", to: []
  DomainEvents.bind "citizen.erasure_retained", to: []
  DomainEvents.bind "citizen.erasure_rejected", to: []
  DomainEvents.bind "citizen.erased", to: []

  # Check-in e desfecho do atendimento (ADR 0018): trilha; sem consumidor, de
  # propósito.
  DomainEvents.bind "attendance.checked_in", to: []
  DomainEvents.bind "attendance.closed", to: []

  # Chamada e pedido de agendamento (spec 2026-09-25): trilha; sem
  # consumidor, de propósito.
  DomainEvents.bind "attendance.called", to: []
  DomainEvents.bind "appointment.confirmed", to: []
  DomainEvents.bind "appointment.reminder_recorded", to: []
  DomainEvents.bind "health_unit.drained", to: []
  # Módulo 26a (ADR 0044; contrato §7, §13 G1, G6): a rede própria da
  # regulação acompanha o pedido de agendamento `regulated` pelos eventos do
  # 17 (CareRegulation::AppointmentSyncJob reconcilia pelo estado atual; a
  # ordem e o redespacho não importam). O nascimento do pedido também, pela
  # rede de segurança da corrida Cancelar × Drain. Só ids nos payloads.
  # Módulo 26c (contrato §2, gatilhos): os mesmos eventos movem o pedido no
  # envio à RNDS (Regulation::RndsSyncJob recalcula o desejado pelo estado
  # atual).
  %w[appointment.scheduled appointment.checked_in appointment.no_show appointment.expired appointment.booked
     appointment.moved appointment.cancelled appointment_request.closed appointment_request.moved
     appointment_request.created]
    .each { |name| DomainEvents.bind name, to: [ CareRegulation::AppointmentSyncJob, Regulation::RndsSyncJob ] }
  # Agenda dos profissionais (ADR 0029; contratos §6): trilha, só ids, sem consumidor.
  DomainEvents.bind "appointment.fit_in_created", to: []
  DomainEvents.bind "appointment.reschedule_requested", to: []
  DomainEvents.bind "appointment.reminded", to: []
  DomainEvents.bind "appointment_request.created_from_triage", to: []
  DomainEvents.bind "appointment_request.merged_triage", to: []
  DomainEvents.bind "appointment_request.unit_assigned", to: []
  DomainEvents.bind "appointment_type.changed", to: []
  DomainEvents.bind "schedule_template.changed", to: []
  DomainEvents.bind "professional.shift_template_set", to: []
  DomainEvents.bind "professional.link_default_type_set", to: []

  # ADR 0018: rastro LGPD da busca por exceção (POST check_ins/search) — expõe
  # dado de saúde sem código; sem CPF no payload, sem consumidor, de propósito.
  DomainEvents.bind "attendance.exception_searched", to: []

  # Profissionais (ADR 0021; spec 2026-09-27): trilha, só ids; sem consumidor,
  # de propósito.
  DomainEvents.bind "professional.created", to: []
  DomainEvents.bind "professional.profile_updated", to: []
  DomainEvents.bind "professional.linked", to: []
  DomainEvents.bind "professional.unlinked", to: []
  DomainEvents.bind "professional.shift_scheduled", to: []
  DomainEvents.bind "professional.shift_cancelled", to: []

  # Território (ADR 0023; spec 2026-09-28 §3.5): trilha, só ids; sem
  # consumidor, de propósito.
  DomainEvents.bind "neighborhood.created", to: []
  DomainEvents.bind "neighborhood.renamed", to: []
  DomainEvents.bind "neighborhood.deactivated", to: []
  DomainEvents.bind "neighborhood.activated", to: []
  DomainEvents.bind "neighborhood.coverage_changed", to: []
  DomainEvents.bind "citizen.neighborhood_changed", to: []

  # Campanhas (ADR 0024; spec 2026-09-29 §5.7): trilha, só ids, contagens,
  # booleanos e o público (JSON sem dado pessoal); sem consumidor, de propósito.
  DomainEvents.bind "campaign.created", to: []
  DomainEvents.bind "campaign.scheduled", to: []
  DomainEvents.bind "campaign.unscheduled", to: []
  DomainEvents.bind "campaign.cancelled", to: []
  DomainEvents.bind "campaign.dispatched", to: []
  DomainEvents.bind "campaign.failed", to: []
  DomainEvents.bind "campaign.sms_unavailable", to: []
  DomainEvents.bind "citizen.contact_preferences_changed", to: []
  DomainEvents.bind "city.campaigns_sms_toggled", to: []

  # Catálogo de triagens (ADR 0027; spec 2026-10-05 §3–§5): trilha, só ids e
  # nome de protocolo; nunca data de nascimento, idade, sexo ou identidade de
  # gênero. Sem consumidor, de propósito.
  DomainEvents.bind "citizen.profile_changed", to: []
  DomainEvents.bind "triage.suggested", to: []
  DomainEvents.bind "triage_offer.changed", to: []

  # Módulo 16 (ADR 0028): trilha; payload só com ids. Sem consumidor.
  DomainEvents.bind "integration_credential.changed", to: []
  DomainEvents.bind "cnes.proposals_applied", to: []
  DomainEvents.bind "citizen.cadsus_looked_up", to: []

  # Exportador LEDI (ADR 0028; contratos §6): só trilha, só ids.
  DomainEvents.bind "ledi.ficha_accepted", to: []
  DomainEvents.bind "ledi.ficha_rejected", to: []
  DomainEvents.bind "ledi.ficha_resent", to: []

  # Módulo 18 (ADR 0030; contratos §7): escuta e fichas não geradas; só trilha,
  # só ids. Nenhum texto livre da escuta entra em evento.
  DomainEvents.bind "screening.started", to: []
  DomainEvents.bind "screening.abandoned", to: []
  DomainEvents.bind "screening.completed", to: []
  DomainEvents.bind "screening.reassessed", to: []
  DomainEvents.bind "screening.viewed", to: []
  DomainEvents.bind "ledi.generation_failed", to: []
  DomainEvents.bind "ledi.generation_retried", to: []
  DomainEvents.bind "ledi.payload_purged", to: []

  # Módulo 19 (ADR 0031; contratos §7): prontuário; só trilha, só ids. Nenhum
  # texto clínico, nota de abertura ou nome entra em evento.
  DomainEvents.bind "patient.created", to: []
  DomainEvents.bind "patient.linked", to: []
  # ADR 0040: o problema que muda dispara a sugestão (e o encerramento) daquele paciente.
  DomainEvents.bind "patient_problem.changed", to: [ CareLines::ProblemChangedJob ]
  DomainEvents.bind "consultation.started", to: []
  # ADR 0032 (19b): a finalização e o adendo abrem o pedido de assinatura
  # (Signatures::RequestJob só abre o pedido e enfileira; o 19a não muda).
  # ADR 0043 (módulo 25): e passam pela rede de segurança da vigilância
  # (Surveillance::SafetyNetJob: "possível notificação não feita").
  DomainEvents.bind "consultation.finalized", to: [ Signatures::RequestJob, Surveillance::SafetyNetJob ]
  DomainEvents.bind "consultation.addendum_added", to: [ Signatures::RequestJob, Surveillance::SafetyNetJob ]
  DomainEvents.bind "clinical_record.viewed", to: []
  DomainEvents.bind "clinical_record.opened", to: []
  # ADR 0035: página do PEC, só trilha (ids e código do motivo).
  DomainEvents.bind "pec.external_view_opened", to: []
  DomainEvents.bind "pec.external_view_denied", to: []
  # Rascunho órfão (card api#51): descarte e designação pelo admin municipal;
  # só ids, nunca o motivo nem texto clínico.
  DomainEvents.bind "consultation.draft_discarded", to: []
  DomainEvents.bind "consultation.draft_reassigned", to: []

  # Módulo 19b (ADR 0032; contrato §11): assinatura digital; trilha, só ids.
  # Nenhum token, CPF, nome ou conteúdo assinado entra em evento.
  DomainEvents.bind "signature.certificate_linked", to: []
  DomainEvents.bind "signature.certificate_unlinked", to: []
  DomainEvents.bind "signature.session_opened", to: []
  DomainEvents.bind "signature.signed", to: []
  DomainEvents.bind "signature.failed", to: []
  DomainEvents.bind "signature.returned_to_paper", to: []
  DomainEvents.bind "signature.verified", to: []

  # Módulo 19c (ADR 0033): documentos clínicos e lista de medicamentos, só trilha.
  DomainEvents.bind "clinical_document.issued", to: []
  DomainEvents.bind "clinical_document.cancelled", to: []
  DomainEvents.bind "patient_medication.changed", to: []

  # Módulo 19d (ADR 0034): estoque SNCR e registro da Notificação — só ids.
  DomainEvents.bind "sncr.numbers_requested", to: []
  DomainEvents.bind "sncr.number_used", to: []
  DomainEvents.bind "sncr.number_voided", to: []
  DomainEvents.bind "controlled_notification.recorded", to: []

  # Módulo 21a (ADR 0036; contrato §12): só ids — nunca valor de resultado,
  # nome do exame com o paciente, CPF, motivo ou token.
  %w[requested authorized denied scheduled collected resulted acknowledged escalated cancelled].each do |kind|
    DomainEvents.bind "exam_order.#{kind}", to: []
  end
  DomainEvents.bind "exam_result.external_recorded", to: []
  DomainEvents.bind "exam.patient_looked_up", to: []
  DomainEvents.bind "exam_provider.fhir_token_rotated", to: []
  DomainEvents.bind "exam_provider.fhir_token_revoked", to: []

  # Módulo 21b (ADR 0037): laboratório municipal, só trilha, só ids. Nunca
  # valor, nome, CPF, mensagem HL7 ou token.
  %w[lab_requisition.opened lab_requisition.delivered lab_sample.collected lab_sample.received lab_sample.rejected
     lab_sample.label_printed lab_shipment.sent lab_shipment.received lab_result.entered
     lab_report.rectified lab_report.withdrawn lab_critical.notified lab_exam.version_created lab_releaser.assigned
     lab_releaser.ended lab_middleware.token_rotated lab_middleware.token_revoked exam_order.result_rectified
     exam_order.gal_registered].each { |name| DomainEvents.bind name, to: [] }

  # ADR 0039 (contrato §4): a liberação do PRIMEIRO laudo vira produção do
  # laboratório municipal (Billing::FromLab; idempotente por item).
  DomainEvents.bind "lab_report.released", to: [ Billing::LabProductionJob ]

  # Módulo 21c (ADR 0038): qualidade e insumos, só trilha, só ids. Nunca
  # valor de controle, valor de resultado, justificativa ou nome.
  %w[lab_qc_run.evaluated lab_qc_block.opened lab_qc_block.closed lab_qc_block.action_recorded lab_qc_exception.granted
     lab_qc_review.decided lab_qc_target.accepted lab_qc_rule.changed lab_eqa_round.recorded lab_eqa_annual_report.recorded lab_supply_lot.received
     lab_supply_lot.traced lab_supply_movement.recorded lab_supply_in_use.changed].each { |name| DomainEvents.bind name, to: [] }

  # Módulo 22 (ADR 0039): procedimentos e faturamento, só trilha, só ids (e
  # source/billable/version; procedure_ids na leitura da lista, §13 E19).
  # Nunca CPF, CNS, nome, motivo ou arquivo.
  %w[performed_procedure.recorded performed_procedure.cancelled billing_period.closed billing_period.reopened
     billing_period.pending_viewed billing_export.generated billing_export.downloaded billing_settings.changed
     billing_patient.looked_up billing_patient.demographics_updated patient.demographics_updated
     billing_procedures.listed].each { |name| DomainEvents.bind name, to: [] }

  # ADR 0040 (contrato §9): linhas de cuidado, só ids. O problema que muda e a
  # condição declarada disparam a sugestão daquela pessoa (Task 10).
  DomainEvents.bind "care_line.adopted", to: []
  DomainEvents.bind "care_line_suggestion.created", to: []
  DomainEvents.bind "care_line_suggestion.accepted", to: []
  DomainEvents.bind "care_line_suggestion.dismissed", to: []
  DomainEvents.bind "care_line_enrollment.created", to: []
  DomainEvents.bind "care_line_enrollment.ended", to: []
  DomainEvents.bind "care_outreach.recorded", to: []
  DomainEvents.bind "citizen_condition.withdrawn", to: []
  DomainEvents.bind "citizen_condition.declared", to: [ CareLines::ConditionDeclaredJob ]

  # Módulo 24a (ADR 0042): cadastro territorial, só trilha, só ids. Nunca CPF,
  # CNS, nome, nascimento ou justificativa sem CPF.
  DomainEvents.bind "patient.cpf_added", to: []
  DomainEvents.bind "micro_area.changed", to: []
  DomainEvents.bind "household.saved", to: []
  DomainEvents.bind "territory_registration.saved", to: []
  # §14 L30: o óbito encerra as inscrições e dispensa as sugestões pendentes da pessoa.
  DomainEvents.bind "territory_registration.exited", to: [ CareLines::RegistrationExitedJob ]
  # §14 L29: troca do responsável = família nova; só ids.
  DomainEvents.bind "family.responsible_replaced", to: []

  # Módulo 25 (ADR 0043): doença de notificação local; trilha, só ids
  # (local_disease_id, user_id), sem consumidor.
  DomainEvents.bind "local_disease.changed", to: []
  # Módulo 26a (ADR 0044): prazos por cor e lista do enfermeiro alterados; só
  # trilha, só ids (user_id), sem consumidor. Nenhum campo do documento RIRA
  # depende deles: não é gatilho do envio à RNDS (26c, Q27).
  DomainEvents.bind "care_regulation.settings_changed", to: []
  # Módulo 26c (ADR 0044): envio da regulação à RNDS; só ids. Os de envio são
  # trilha, sem consumidor; a mudança dos ajustes recalcula todos os pedidos
  # (Regulation::RndsSyncJob enfileira o Regulation::RndsRecomputeAllJob).
  %w[regulation_rnds.queued regulation_rnds.accepted regulation_rnds.blocked regulation_rnds.rejected
     regulation_rnds.excluded].each { |name| DomainEvents.bind name, to: [] }
  DomainEvents.bind "regulation_rnds.settings_changed", to: [ Regulation::RndsSyncJob ]
  # Módulo 26b (pré-voo A-c13): regulação por laudo — número da autorização,
  # revisão, reservas de teto da FPO, encerramento da OCI e remessas; só ids,
  # sem consumidor. Nenhum muda a situação do pedido (o RndsStatus só a lê) e o
  # RndsSync.affected_request_ids recusa evento que não conhece: nenhum vai ao
  # Regulation::RndsSyncJob. Task 12: apac_export.generated (apac_export_id,
  # user_id) ao gerar a remessa APAC — o conteúdo do arquivo nunca no evento.
  Regulation::ApacCatalog::DOMAIN_EVENTS.each { |name| DomainEvents.bind name, to: [] }
  # Mudança do CNES da unidade (HealthUnit#publish_cnes_change: controller ou
  # Cnes::Apply; só health_unit_id): o envio à RNDS recalcula os pedidos da
  # unidade (solicitante, prestador `own`, horários).
  DomainEvents.bind "health_unit.changed", to: [ Regulation::RndsSyncJob ]
  # Módulo 28 (ADR 0046): perfil do CEO e lista do TSB/ASB alterados; só trilha,
  # só ids (health_unit_id, user_id, count), sem consumidor.
  DomainEvents.bind "ceo_profile.changed", to: []
  DomainEvents.bind "dental.auxiliary_procedures_changed", to: []
  # Módulo 28 (Desvio 13, D7): eSB associada à eSF/eAP pelo admin; só ids
  # (team_id, user_id), sem consumidor.
  DomainEvents.bind "dental.team_association_changed", to: []
  # Módulo 28 (ADR 0046): consulta odontológica finalizada (consultation_id,
  # attendance_id) e plano de tratamento concluído ou cancelado (plan_id,
  # consultation_id); só ids, sem consumidor.
  DomainEvents.bind "dental_consultation.finalized", to: []
  DomainEvents.bind "dental_plan.completed", to: []
  DomainEvents.bind "dental_plan.cancelled", to: []
  # Módulo 28 (ADR 0046; Desvio 12): pedido de prótese criado (order_id,
  # user_id) e etapa mudada (order_id, stage, user_id); só ids e o código da
  # etapa — nunca laboratório, motivo nem paciente. Sem consumidor.
  DomainEvents.bind "prosthesis_order.created", to: []
  DomainEvents.bind "prosthesis_order.stage_changed", to: []
  # Módulo 27a (ADR 0045): locais, equipe, parâmetros e mínimos da farmácia
  # alterados (`subject`: location, staff, settings ou minimums; no módulo 27,
  # supply_quota_rules e device_models); só trilha, só ids (stock_location_id,
  # staff_user_id, device_model_id, user_id), sem consumidor.
  DomainEvents.bind "pharmacy.settings_changed", to: []
  # Módulo 29 (ADR 0047): sala de vacina e equipe da sala; só trilha, só ids
  # (vaccine_room_id, staff_user_id, user_id), sem consumidor.
  DomainEvents.bind "vaccine_room.saved", to: []
  DomainEvents.bind "vaccine_room_staff.linked", to: []
  DomainEvents.bind "vaccine_room_staff.revoked", to: []
  # Módulo 30 (ADR 0048): frota, motoristas e destinos do transporte sanitário;
  # só trilha, só ids (vehicle_id|driver_id|destination_id, user_id), sem consumidor.
  %w[transport.vehicle_saved transport.driver_saved transport.destination_saved].each { |name| DomainEvents.bind name, to: [] }
  # Viagem confirmada, cancelada (toda; o consumidor só avisa a que tinha
  # confirmed_at, T15) e alterada (confirmada: QUALQUER mudança da saída,
  # `change: "departure"` — o limiar de 30 min é do consumidor, que compara com
  # o último valor avisado (Ruling I-2); rótulo de embarque mudou, `change:
  # "boarding"` + `stop_id`), e
  # passageiro que entrou ou saiu (em qualquer situação). Só ids e o código da
  # mudança. Consumidor: os avisos ao cidadão (Transport::NoticeJob, Task 14),
  # que filtra pela situação da viagem (confirmed/in_progress).
  %w[transport.trip_confirmed transport.trip_cancelled transport.trip_changed transport.passenger_added
     transport.passenger_removed].each { |name| DomainEvents.bind name, to: [ Transport::NoticeJob ] }
  # Troca dos parâmetros do transporte e do TFD (T27); só trilha: id da cidade
  # e os NOMES das chaves mudadas (`changed`), nunca os valores; sem consumidor.
  DomainEvents.bind "transport.settings_changed", to: []
  # Tela do motorista e correção da central (Task 8): saída (trip_id),
  # fechamento (trip_id; o consumidor do TFD entra pelo Tfd::FleetLegs, na
  # mesma transação) e correção da presença (trip_id, passenger_ids). Só ids,
  # sem consumidor.
  %w[transport.trip_started transport.trip_done transport.attendance_corrected].each { |name| DomainEvents.bind name, to: [] }
  # Laudo de TFD criado e enviado à comissão (Task 9); só ids (tfd_case_id,
  # user_id), nunca o laudo; sem consumidor.
  %w[tfd.case_created tfd.case_submitted].each { |name| DomainEvents.bind name, to: [] }
  # Comissão de TFD (Task 10): decisão (tfd_case_id, user_id, decision —
  # authorize|return|deny), cancelamento e atendimento/internação
  # (tfd.case_updated) só com ids, nunca o motivo nem datas; sem consumidor.
  %w[tfd.case_decided tfd.case_cancelled tfd.case_updated].each { |name| DomainEvents.bind name, to: [] }
  # Trechos do TFD (Task 11): trecho registrado (tfd_case_id, tfd_leg_id,
  # user_id), sem consumidor; trecho feito (tfd_leg_id) e alimentação
  # calculada na volta (tfd_case_id, tfd_leg_id), os dois para o consumidor
  # do BPA (Task 13; §14 T11: as ajudas do trecho viram linhas BPA-I). Só ids.
  DomainEvents.bind "tfd.leg_added", to: []
  %w[tfd.leg_done tfd.allowances_calculated].each { |name| DomainEvents.bind name, to: [ Billing::TfdProductionJob ] }
  # Pagamento registrado (tfd_case_id, tfd_payment_id, user_id) e prestação de
  # contas fechada (tfd_case_id, user_id) do TFD (Task 12): só ids, nunca o
  # recibo, o valor nem o nome do arquivo; sem consumidor.
  %w[tfd.payment_recorded tfd.accountability_closed].each { |name| DomainEvents.bind name, to: [] }
  # Módulo 31 (ADR 0049; contrato §13): troca dos parâmetros do CAPS (limites
  # do acolhimento noturno, revisão do PTS); sem payload, sem consumidor.
  DomainEvents.bind "psychosocial.settings_changed", to: []
  # Encaminhamento da UBS (referral_id), acolhimento (reception_id), matrícula
  # (enrollment_id) e encerramento (enrollment_id) do CAPS (Task 4): só ids,
  # nunca CID, substância, motivo ou nome; sem consumidor.
  %w[psychosocial.referral_created psychosocial.reception_recorded psychosocial.enrolled
     psychosocial.enrollment_closed].each { |name| DomainEvents.bind name, to: [] }
  # PTS gravado e revisão vencida do PTS (Task 5): só o care_plan_id, nunca
  # necessidades, objetivos nem nome; sem consumidor (o aviso é a tabela
  # psychosocial_care_plan_alerts e a rota care_plans/due).
  %w[psychosocial.care_plan_saved psychosocial.care_plan_review_due].each { |name| DomainEvents.bind name, to: [] }
  # Ação gravada e cancelada do CAPS (Task 7): só o action_id, nunca notas,
  # participantes, CID ou nome. A gravada vai ao consumidor do BPA (Task 12:
  # BPA-C/BPA-I pelo módulo 22); a cancelada, sem consumidor (o
  # Psychosocial::CancelAction cancela a linha do BPA na mesma transação).
  DomainEvents.bind "psychosocial.action_recorded", to: [ Billing::PsychosocialProductionJob ]
  DomainEvents.bind "psychosocial.action_cancelled", to: []
  # Acolhimento noturno (Task 8): entrada, saída e limite passado com
  # reavaliação — só o night_stay_id, nunca o motivo, o leito ou o nome; sem
  # consumidor (as ações da noite publicam action_recorded).
  %w[psychosocial.night_stay_started psychosocial.night_stay_closed
     psychosocial.night_limit_overridden].each { |name| DomainEvents.bind name, to: [] }
  # Fechamento e reabertura do mês da RAAS (Task 9): só health_unit_id e month
  # ("YYYY-MM"), nunca a foto, o motivo da reabertura nem nome; sem consumidor.
  %w[psychosocial.month_closed psychosocial.month_reopened].each { |name| DomainEvents.bind name, to: [] }
  # Remessa RAAS gerada e baixada (Task 10): só o raas_export_id, nunca o
  # arquivo, a competência do paciente nem nome; sem consumidor (o download
  # grava também clinical_record.viewed por paciente).
  %w[psychosocial.raas_exported psychosocial.raas_downloaded].each { |name| DomainEvents.bind name, to: [] }
  # Matriciamento gravado (Task 11): só o matrix_support_id, nunca o tema, os
  # casos nem nome; sem consumidor (a ação BPA-C publica action_recorded).
  DomainEvents.bind "psychosocial.matrix_support_recorded", to: []
  # Conferência da caderneta na sala (confirmed_complete); só trilha, só ids
  # (vaccination_record_check_id, vaccine_room_id, user_id), sem consumidor.
  DomainEvents.bind "vaccination.record_checked", to: []
  # Frasco multidose aberto / fechado (descarte ou vencimento); só trilha, só
  # ids (vial_opening_id, vaccine_room_id, user_id; no fechamento também
  # `cause`: closed_out | expired), sem consumidor.
  DomainEvents.bind "vaccination.vial_opened", to: []
  DomainEvents.bind "vaccination.vial_closed", to: []
  # Cadeia de frio (módulo 29, Task 14): excursão aberta por leitura fora da
  # faixa e excursão fechada (todos os lotes com conduta aplicada, ou sem lote
  # a bloquear); só ids (cold_chain_excursion_id, stock_location_id, user_id) e,
  # no fechamento, `outcome` (decided | no_lots), sem consumidor.
  DomainEvents.bind "vaccination.cold_chain_excursion", to: []
  DomainEvents.bind "vaccination.cold_chain_excursion_decided", to: []
  # Troca do go-live da sala de vacina (revisão final I3); só trilha, só ids
  # (vaccination_setting_id, user_id) — nunca a data —, sem consumidor.
  DomainEvents.bind "vaccination.settings_changed", to: []
  # Dose registrada na sala ou transcrita; só trilha, só ids (immunization_id,
  # vaccine_room_id, user_id), sem consumidor.
  DomainEvents.bind "vaccination.immunization_recorded", to: []
  # Dose cancelada (com ou sem substituta); só trilha, só ids (immunization_id,
  # vaccine_room_id, user_id, replacement_id|nil), sem consumidor. O motivo
  # nunca sai no evento.
  DomainEvents.bind "vaccination.immunization_cancelled", to: []
  # Fila RNDS (módulo 29, Task 13): só outbox_id e immunization_id, sem consumidor.
  DomainEvents.bind "rnds.immunization_accepted", to: []
  DomainEvents.bind "rnds.immunization_rejected", to: []
  # Entrada de estoque gravada (nota, doação ou inventário de abertura); só
  # trilha, só ids (stock_entry_id, user_id), sem consumidor.
  DomainEvents.bind "stock_receipt.recorded", to: []
  # Complemento dos dados BNAFAR de um lote (módulo 27b); só ids (stock_lot_id,
  # user_id), sem consumidor.
  DomainEvents.bind "stock_lot.bnafar_completed", to: []
  # Saída externa do estoque gravada (módulo 27b; contrato §9); só ids
  # (stock_external_exit_id, user_id), sem consumidor.
  DomainEvents.bind "stock_external_exit.recorded", to: []
  # Importação do saldo inicial aplicada e desfeita (módulo 27b, Task 14;
  # contrato §9); só ids (opening_import_id, user_id), sem consumidor.
  DomainEvents.bind "opening_import.applied", to: []
  DomainEvents.bind "opening_import.reverted", to: []
  # Envio diário ao SI-BNAFAR (módulo 27b, Task 11; contrato §9, Q14); só
  # ids, sem consumidor: remessa montada, terminada e perdida
  # (bnafar_submission_id); registro recusado (bnafar_record_id,
  # bnafar_submission_id) e excluído na BNAFAR (bnafar_record_id,
  # bnafar_batch_id).
  DomainEvents.bind "bnafar_submission.queued", to: []
  DomainEvents.bind "bnafar_submission.finished", to: []
  DomainEvents.bind "bnafar_submission.lost", to: []
  DomainEvents.bind "bnafar_record.rejected", to: []
  DomainEvents.bind "bnafar_record.deleted", to: []
  # Correção da saída externa aceita (módulo 27b, Task 12; Q8): um registro novo
  # por registro corrigido; só ids (bnafar_record_id, replaces_record_id,
  # user_id), sem consumidor.
  DomainEvents.bind "bnafar_record.corrected", to: []
  # Módulo 27 insumos (contrato §9; Task 9): inscrição aberta, renovada e
  # encerrada na finalização da consulta (SupplyPrograms::Materialize); só ids
  # (supply_enrollment_id, consultation_id, user_id), sem consumidor.
  DomainEvents.bind "supply_enrollment.opened", to: []
  DomainEvents.bind "supply_enrollment.renewed", to: []
  DomainEvents.bind "supply_enrollment.closed", to: []
  # Inativação em 180 dias (Task 15, SupplyPrograms::InactivateJob): só o id.
  DomainEvents.bind "supply_enrollment.inactivated", to: []
  # Andamento do comodato (Task 14): emprestado, devolvido, trocado (um por
  # empréstimo) e perdido; só ids e a situação (device_loan_id, status,
  # user_id) — nunca o boletim, o serial nem o paciente —, sem consumidor.
  DomainEvents.bind "device_loan.changed", to: []
  # Importação dos pacientes atuais aplicada (Task 16; Q12); só ids
  # (supply_enrollment_import_id, user_id), sem consumidor.
  DomainEvents.bind "supply_enrollment_import.applied", to: []
  # Receita externa digitada na farmácia; só trilha, só ids
  # (external_prescription_id, user_id) — nunca prescritor, número da
  # notificação, item nem paciente —, sem consumidor.
  DomainEvents.bind "external_prescription.recorded", to: []
  # Transferência do central para a unidade: enviada e recebida; só trilha, só
  # ids (stock_transfer_id, user_id; o recebimento leva também `with_difference`,
  # booleano), sem consumidor.
  DomainEvents.bind "stock_transfer.sent", to: []
  DomainEvents.bind "stock_transfer.received", to: []
  # Ajuste, perda ou vencimento de lote: pedido (`pending`, booleano, quando
  # aguarda o segundo responsável), aprovado e rejeitado; só trilha, só ids
  # (stock_adjustment_id, user_id), sem consumidor.
  DomainEvents.bind "stock_adjustment.recorded", to: []
  DomainEvents.bind "stock_adjustment.approved", to: []
  DomainEvents.bind "stock_adjustment.rejected", to: []
  # Dispensação pela receita e devolução de parte de um item dispensado; só
  # trilha, só ids (dispensation_id, user_id) — nunca paciente, medicamento,
  # lote, quantidade, número da notificação nem motivo. A dispensação vai ao
  # BPA da bolsa de estomia (módulo 27 insumos, Task 13; o job só trata a
  # entrega pela inscrição); a devolução segue sem consumidor.
  DomainEvents.bind "dispensation.recorded", to: [ Billing::SupplyProductionJob ]
  DomainEvents.bind "dispensation.returned", to: []
  # Andamento do pedido de regulação (CareRegulation::Transition; contrato §11,
  # §13 G6) e prestadores/ofertas (R12): só ids (regulation_request_id e
  # user_id; care_provider_id/care_offer_id e user_id) — nunca alvo, cor,
  # diagnóstico, justificativa nem motivo. O envio à RNDS (26c) recalcula os
  # pedidos afetados (Regulation::RndsSyncJob).
  %w[regulation_request.created regulation_request.complemented regulation_request.external
     regulation_request.authorized regulation_request.returned regulation_request.denied
     regulation_request.cancelled regulation_request.scheduled regulation_request.completed
     regulation_request.missed regulation_request.closed care_offer.changed care_provider.changed]
    .each { |name| DomainEvents.bind name, to: [ Regulation::RndsSyncJob ] }
  # Notificação nascida (Surveillance::CreateNotification): só ids e booleanos
  # (notification_id, immediate) — nunca a doença, a origem nem dado do
  # paciente; o job relê a linha. O Surveillance::AlertJob só enfileira o
  # e-mail da equipe (→ MailJob); o VectorControl::ProposeBlockJob (módulo
  # 35a, contrato §8) propõe o bloqueio de transmissão da arbovirose; o
  # Zoonoses::OpenObservationJob (módulo 35b, contrato §5) abre a observação
  # do animal agressor.
  DomainEvents.bind "disease_notification.created", to: [ Surveillance::AlertJob, VectorControl::ProposeBlockJob,
                                                          Zoonoses::OpenObservationJob ]
  # Ficha da notificação gravada (Surveillance::SaveForm): só notification_id —
  # nunca a ficha nem dado do paciente. A ficha com o bloco do animal abre a
  # observação (Zoonoses::OpenObservationJob, módulo 35b).
  DomainEvents.bind "disease_notification.updated", to: [ Zoonoses::OpenObservationJob ]
  # Andamento (Surveillance::Transition) e descarte da possível
  # (Surveillance::Dismiss): só notification_id e user_id — nunca o motivo, a
  # classificação nem o número oficial. O andamento propõe o bloqueio quando a
  # possível passa a notified (VectorControl::ProposeBlockJob) e abre a
  # observação do animal agressor (Zoonoses::OpenObservationJob); o descarte
  # não tem consumidor (Q16: só parte de possible).
  DomainEvents.bind "disease_notification.transitioned", to: [ VectorControl::ProposeBlockJob, Zoonoses::OpenObservationJob ]
  DomainEvents.bind "disease_notification.dismissed", to: []
  # Negativa semanal da unidade (Surveillance::RecordNegative): só
  # weekly_negative_report_id e user_id; sem consumidor.
  DomainEvents.bind "weekly_negative.recorded", to: []
  # Módulo 32a (ADR 0050; contrato §12): chegada na UPA (Urgency::Arrive); só
  # o encounter_id — nunca nome, CPF, CNS nem a descrição do não
  # identificado; sem consumidor (o check-in do 13 publica attendance.checked_in).
  DomainEvents.bind "urgency.arrived", to: []
  # Classificação de risco (1ª) e reclassificação (Urgency::Classify): só
  # encounter_id e classification_id — nunca a cor, a queixa, os sinais, a dor
  # nem a justificativa; sem consumidor.
  DomainEvents.bind "urgency.classified", to: []
  DomainEvents.bind "urgency.reclassified", to: []
  # Identificação do provisório (Urgency::Identify; contrato §12, §14 Q17):
  # só encounter_id, patient_id (o paciente que ficou com o encontro) e, na
  # fusão, merged_from_id e as contagens moved/kept_duplicates — nunca nome,
  # CPF, CNS nem a descrição. O consumidor grava o BPA da urgência no
  # paciente real (Billing::UrgencyProductionJob; contrato §14 Q12).
  DomainEvents.bind "urgency.patient_identified", to: [ Billing::UrgencyProductionJob ]
  # Desfecho (Urgency::RecordOutcome; contrato §12): só o encounter_id —
  # nunca o tipo do desfecho, o destino, o pedido de vaga nem os motivos. O
  # consumidor grava o BPA da urgência (Billing::UrgencyProductionJob; pula o
  # registered_in_error e o provisório não identificado).
  DomainEvents.bind "urgency.encounter_closed", to: [ Billing::UrgencyProductionJob ]
  # Módulo 32b (ADR 0050; contrato §10): entrada e saída do leito da
  # observação (Urgency::StartObservation, EndObservation; a troca de leito
  # publica os dois) — só encounter_id e stay_id, nunca o leito, a pessoa nem
  # as horas; sem consumidor.
  DomainEvents.bind "urgency.observation_started", to: []
  DomainEvents.bind "urgency.observation_ended", to: []
  # Módulo 32b (contrato §10): a prescrição interna emitida (v1 ou nova versão)
  # e suspensa (Urgency::IssuePrescription, SuspendPrescription) — só
  # encounter_id e prescription_id, nunca o medicamento, a dose nem o motivo;
  # sem consumidor.
  DomainEvents.bind "urgency.prescription_issued", to: []
  DomainEvents.bind "urgency.prescription_suspended", to: []
  # Módulo 32b (contrato §10): a checagem da medicação
  # (Urgency::RecordAdministration) — só encounter_id e administration_id,
  # nunca o medicamento, o status nem o motivo; sem consumidor.
  DomainEvents.bind "urgency.medication_checked", to: []
  # Módulo 32b (contrato §10; R7): a falta de estoque da checagem
  # (Urgency::RecordAdministration com a baixa ligada: no_location,
  # insufficient_balance, lot_unavailable) — só o shortfall_id, nunca o
  # medicamento, a quantidade nem o local; sem consumidor.
  DomainEvents.bind "urgency.stock_shortfall_recorded", to: []
  # Módulo 32b (contrato §7; Task 11): a farmácia concilia a falta de estoque da
  # UPA (Pharmacy::ReconcileUrgencyShortfall) — só o shortfall_id, nunca a nota,
  # o medicamento nem o local; sem consumidor.
  DomainEvents.bind "pharmacy.urgency_shortfall_reconciled", to: []
  # "Chamar de novo" (Attendances::Recall; contrato §12): só attendance_id e
  # call_id — nunca a senha, o local nem a pessoa; sem consumidor (a TV lê
  # attendance_calls).
  DomainEvents.bind "attendance.recalled", to: []
  # TV da sala de espera (WaitingRoom::Pair, Revoke, SaveDisplay com active:
  # false; contrato §12, preflight C-17): só o display_id — nunca o token, o
  # código nem os digests; o pareamento de uma TV com token vivo publica o
  # display_revoked antes do display_paired. Sem consumidor.
  DomainEvents.bind "waiting_room.display_paired", to: []
  DomainEvents.bind "waiting_room.display_revoked", to: []
  # Módulo 33 (ADR 0051; contrato §13): a abertura de um anexo protegido ou da
  # identidade preservada — manifestation_id e access_id, nunca o arquivo, o
  # nome nem a justificativa; sem consumidor.
  DomainEvents.bind "ombudsman.identity_viewed", to: []
  # Módulo 33 (contrato §1; Task 8): a manifestação registrada
  # (Ombudsman::Register: canal do cidadão e denúncia anônima) — só
  # manifestation_id, nunca o texto, o tipo, a pessoa nem a unidade; sem
  # consumidor.
  DomainEvents.bind "ombudsman.manifestation_received", to: []
  # Módulo 33 (contrato §4; §16 Q21; Task 9): o primeiro bloqueio do dia pelo
  # teto da denúncia anônima (Ombudsman::RegisterAnonymous) — payload {}. O
  # consumidor só enfileira o e-mail com a contagem ao ombudsman.
  DomainEvents.bind "ombudsman.anonymous_cap_reached", to: [ Ombudsman::CapAlertJob ]
  # Módulo 33 (contrato §1, §2, §6; Task 12): o encaminhamento por extrato
  # (Ombudsman::Forward) e a resposta do respondente
  # (Ombudsman::ReplyForwarding) — manifestation_id e forwarding_id, nunca o
  # extrato, a resposta, o destino nem a pessoa; sem consumidor.
  DomainEvents.bind "ombudsman.forwarded", to: []
  DomainEvents.bind "ombudsman.forwarding_replied", to: []
  # Módulo 33 (contrato §1, §2; Task 13): a conclusão do ciclo — a resposta
  # conclusiva (Ombudsman::FinalResponse, outcome "answered", e o arquivamento
  # Ombudsman::Archive, "archived") — manifestation_id e outcome, nunca o
  # texto, a resolutividade nem a pessoa; sem consumidor.
  DomainEvents.bind "ombudsman.concluded", to: []
  # Módulo 33 (contrato §2; Task 14): a reabertura (Ombudsman::Reopen, de
  # ofício ou ao aceitar o pedido do cidadão) — só manifestation_id; sem
  # consumidor.
  DomainEvents.bind "ombudsman.reopened", to: []
  # Módulo 24b (ADR 0052; contrato §1, §6; Task 6): a atribuição de microárea a
  # um CBO de campo e o encerramento dela (HomeVisits::AssignMicroArea,
  # HomeVisits::EndAssignment) — micro_area_id, professional_id, user_id e
  # ended, nunca nome nem CBO; sem consumidor (o download do app recalcula o
  # escopo e responde reset, §9.3).
  DomainEvents.bind "micro_area.field_assignment_changed", to: []
  # Módulo 24b (ADR 0052; contrato §1, §2; Task 10): a retirada da visita
  # (HomeVisits::Withdraw) — home_visit_id, home_visit_day_id e user_id, nunca
  # o motivo — e o fechamento da folha (HomeVisits::CloseDay, pelo dono, pelo
  # job ou cheia) — home_visit_day_id e closed_by; sem consumidor.
  DomainEvents.bind "home_visit.withdrawn", to: []
  DomainEvents.bind "home_visit_day.closed", to: []
  # Módulo 24b (ADR 0052; contrato §1, §3; Task 8): o registro da visita
  # (HomeVisits::Record) — home_visit_id, home_visit_day_id e user_id, nunca
  # motivo, medida, observação ou pessoa; sem consumidor.
  DomainEvents.bind "home_visit.recorded", to: []
  # Módulo 24b (ADR 0052; contrato §1, §9.1, §9.2): o cadastro do aparelho de
  # campo (FieldDevices::Register) — field_device_id e user_id — e a revogação
  # (FieldDevices::Revoke: o dono, o municipal_admin ou a borda do app quando o
  # vínculo acabou) — field_device_id, user_id e reason (código). Nunca o
  # token, o digest nem o nome do aparelho. Sem consumidor.
  DomainEvents.bind "field_device.registered", to: []
  DomainEvents.bind "field_device.revoked", to: []
  # Módulo 24b (ADR 0052; contrato §1, §2, §4; Task 13): a gravação da
  # atividade coletiva (CollectiveActivities::Record) e o "registrada por
  # engano" (CollectiveActivities::MarkMistaken) — collective_activity_id e
  # user_id, nunca tema, público, prática, procedimento, motivo ou pessoa; sem
  # consumidor.
  DomainEvents.bind "collective_activity.recorded", to: []
  DomainEvents.bind "collective_activity.marked_mistaken", to: []
  # Módulo 35a (ADR 0054; contrato §17; Task 2; Q26(2)): os 20 eventos da vigilância
  # ambiental de endemias, na ordem da tabela do contrato. Só ids (e
  # `corrected`/`version`), nunca nota, endereço, caso ou pessoa. Sem
  # consumidor: o transmission_block.* (Task 11) não tem quem consuma; o
  # VectorControl::ProposeBlockJob consome os eventos do 25 (acima).
  DomainEvents.bind "city_block.changed", to: []
  DomainEvents.bind "household_vector_profile.changed", to: []
  DomainEvents.bind "vector_stock.shortfall_recorded", to: []
  DomainEvents.bind "vector_stock.shortfall_reconciled", to: []
  DomainEvents.bind "ovitrap.installed", to: []
  DomainEvents.bind "ovitrap.collected", to: []
  DomainEvents.bind "ovitrap_reading.counted", to: []
  DomainEvents.bind "vector_task.opened", to: []
  DomainEvents.bind "vector_task.closed", to: []
  DomainEvents.bind "liraa_survey.drawn", to: []
  DomainEvents.bind "liraa_survey.closed", to: []
  DomainEvents.bind "transmission_block.proposed", to: []
  DomainEvents.bind "transmission_block.confirmed", to: []
  DomainEvents.bind "transmission_block.dismissed", to: []
  DomainEvents.bind "transmission_block.closed", to: []
  DomainEvents.bind "transmission_block_case.address_viewed", to: []
  DomainEvents.bind "vector_sample.result_recorded", to: []
  DomainEvents.bind "vector_parameters.changed", to: []
  DomainEvents.bind "vector_product.changed", to: []
  # Q26(2): caso movido pela coordenação (VectorControl::Blocks::MoveCase):
  # transmission_block_id (destino), from_transmission_block_id e user_id.
  DomainEvents.bind "transmission_block_case.moved", to: []
  # Módulo 35b (ADR 0054; contrato §16, Q26; plano, Desvio 3): os 20 eventos do
  # centro de zoonoses, na ordem da lista, e as duas trilhas (21 e 22:
  # animal.viewed, zoonoses_demand.viewed). Só ids, nunca tutor, contato,
  # microchip nem endereço. Sem consumidor: o Zoonoses::OpenObservationJob
  # (Task 12) consome os eventos do 25.
  DomainEvents.bind "animal.registered", to: []
  DomainEvents.bind "animal.changed", to: []
  DomainEvents.bind "rabies_campaign.changed", to: []
  DomainEvents.bind "rabies_vaccination.recorded", to: []
  DomainEvents.bind "rabies_vaccination.cancelled", to: []
  DomainEvents.bind "zoonoses_demand.opened", to: []
  DomainEvents.bind "zoonoses_demand.changed", to: []
  DomainEvents.bind "bite_observation.opened", to: []
  DomainEvents.bind "bite_observation.closed", to: []
  DomainEvents.bind "bite_observation.contact_viewed", to: []
  DomainEvents.bind "leish_survey.changed", to: []
  DomainEvents.bind "leish_test.recorded", to: []
  DomainEvents.bind "leish_dog_outcome.recorded", to: []
  DomainEvents.bind "collar.placed", to: []
  DomainEvents.bind "collar.removed", to: []
  DomainEvents.bind "shelter_stay.opened", to: []
  DomainEvents.bind "shelter_stay.closed", to: []
  DomainEvents.bind "neutering.recorded", to: []
  DomainEvents.bind "euthanasia.recorded", to: []
  DomainEvents.bind "zoonoses_parameters.changed", to: []
  DomainEvents.bind "animal.viewed", to: []
  DomainEvents.bind "zoonoses_demand.viewed", to: []
end
