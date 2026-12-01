require "rails_helper"

RSpec.describe "consent.revoked bindings (F-07.15)" do
  it "binds consent.revoked to the anonymize + record jobs" do
    consumers = DomainEvents.registry["consent.revoked"].map(&:job)
    expect(consumers).to include("AnonymizeRevokedTriageJob", "RecordConsentRevocationJob")
  end
end

# Módulo 04 (F-04.1, F-04.7; ADR 0004/0010): o relatório congelado e o link do
# cidadão saem de triage.completed. Sem o binding, nenhum snapshot nasce e
# nenhuma spec de job percebe (elas chamam o job direto).
RSpec.describe "triage.completed bindings (F-04.1, F-04.7)" do
  it "binds triage.completed to GenerateReportJob and NotifyCitizenJob" do
    consumers = DomainEvents.registry["triage.completed"].map(&:job)
    expect(consumers).to include("GenerateReportJob", "NotifyCitizenJob")
  end

  it "enqueues both consumers when the event is published" do
    Current.city = TEST_CITY_A
    event_id = DomainEvents.publish("triage.completed", triage_id: SecureRandom.uuid, tier: "alta")
    enqueued = ActiveJob::Base.queue_adapter.enqueued_jobs
                              .select { |job| job.dig("arguments", 0, "event_id") == event_id }
                              .map { |job| job["job_class"] }

    expect(enqueued).to include("GenerateReportJob", "NotifyCitizenJob")
  ensure
    Current.reset
  end
end

# Módulo 11 (ADR 0023): eventos do território declarados, só trilha.
RSpec.describe "territory event bindings (ADR 0023)" do
  it "declares every territory event with no consumer" do
    names = %w[neighborhood.created neighborhood.renamed neighborhood.deactivated neighborhood.activated
               neighborhood.coverage_changed citizen.neighborhood_changed]
    expect(DomainEvents.registry.keys).to include(*names)
    expect(names.flat_map { |n| DomainEvents.registry[n] }).to be_empty
  end
end

# Módulo 12 (ADR 0024): eventos das campanhas declarados, só trilha.
RSpec.describe "campaign event bindings (ADR 0024)" do
  it "declares every campaign event with no consumer" do
    names = %w[campaign.created campaign.scheduled campaign.unscheduled campaign.cancelled campaign.dispatched
               campaign.failed campaign.sms_unavailable citizen.contact_preferences_changed
               city.campaigns_sms_toggled]
    expect(DomainEvents.registry.keys).to include(*names)
    expect(names.flat_map { |n| DomainEvents.registry[n] }).to be_empty
  end
end

# Módulo 15 (ADR 0027): eventos do catálogo de triagens, só ids e sem consumidor.
RSpec.describe "triage catalog event bindings (ADR 0027)" do
  it "declares every triage catalog event with no consumer" do
    names = %w[citizen.profile_changed triage.suggested triage_offer.changed]
    expect(DomainEvents.registry.keys).to include(*names)
    expect(names.flat_map { |n| DomainEvents.registry[n] }).to be_empty
  end
end

# Módulo 16 (ADR 0028): eventos declarados, só trilha.
RSpec.describe "record mode event bindings (ADR 0028)" do
  it "declares every module 16 city event with no consumer" do
    names = %w[integration_credential.changed cnes.proposals_applied citizen.cadsus_looked_up]
    expect(DomainEvents.registry.keys).to include(*names)
    expect(names.flat_map { |n| DomainEvents.registry[n] }).to be_empty
  end
end

# Módulo 16 (ADR 0028): eventos do exportador LEDI, só trilha.
RSpec.describe "ledi event bindings (ADR 0028)" do
  it "declares every exporter event with no consumer" do
    names = %w[ledi.ficha_accepted ledi.ficha_rejected ledi.ficha_resent]
    expect(DomainEvents.registry.keys).to include(*names)
    expect(names.flat_map { |n| DomainEvents.registry[n] }).to be_empty
  end
end

# Módulo 17 (ADR 0029): eventos da agenda declarados, só trilha.
RSpec.describe "scheduling event bindings (ADR 0029)" do
  it "declares every scheduling event with no consumer" do
    names = %w[appointment.fit_in_created appointment.reschedule_requested appointment.reminded
               appointment_request.created_from_triage appointment_request.merged_triage
               appointment_request.unit_assigned appointment_type.changed schedule_template.changed
               professional.shift_template_set professional.link_default_type_set]
    expect(DomainEvents.registry.keys).to include(*names)
    expect(names.flat_map { |n| DomainEvents.registry[n] }).to be_empty
  end
end

# Módulo 18 (ADR 0030): escuta e fichas não geradas, só trilha.
RSpec.describe "screening event bindings (ADR 0030)" do
  it "declares every module 18 city event with no consumer" do
    names = %w[screening.started screening.abandoned screening.completed screening.reassessed screening.viewed
               ledi.generation_failed ledi.generation_retried ledi.payload_purged]
    expect(DomainEvents.registry.keys).to include(*names)
    expect(names.flat_map { |n| DomainEvents.registry[n] }).to be_empty
  end
end

# Módulo 19 (ADR 0031): prontuário, só trilha.
RSpec.describe "clinical record event bindings (ADR 0031)" do
  it "declares every module 19 city event, with no consumer except patient_problem.changed (ADR 0040)" do
    names = %w[patient.created patient.linked consultation.started clinical_record.viewed clinical_record.opened]
    expect(DomainEvents.registry.keys).to include("patient_problem.changed")
    expect(DomainEvents.registry.keys).to include(*names)
    expect(names.flat_map { |n| DomainEvents.registry[n] }).to be_empty
  end
end

# Módulo 19b (ADR 0032): a finalização e o adendo abrem o pedido de assinatura;
# módulo 25 (ADR 0043): e passam pela rede de segurança da vigilância.
RSpec.describe "consultation signature and surveillance bindings (ADR 0032, ADR 0043)" do
  it "binds consultation.finalized and consultation.addendum_added to Signatures::RequestJob and Surveillance::SafetyNetJob" do
    %w[consultation.finalized consultation.addendum_added].each do |name|
      expect(DomainEvents.registry[name].map(&:job)).to eq([ "Signatures::RequestJob", "Surveillance::SafetyNetJob" ])
    end
  end
end

# Módulo 19b (ADR 0032): assinatura digital, só trilha.
RSpec.describe "digital signature event bindings (ADR 0032)" do
  it "declares every module 19b event with no consumer" do
    names = %w[signature.certificate_linked signature.certificate_unlinked signature.session_opened signature.signed
               signature.failed signature.returned_to_paper signature.verified]
    expect(DomainEvents.registry.keys).to include(*names)
    expect(names.flat_map { |n| DomainEvents.registry[n] }).to be_empty
  end
end

# Módulo 19c (ADR 0033): documentos clínicos, só trilha.
RSpec.describe "clinical document event bindings (ADR 0033)" do
  it "declares every module 19c event with no consumer" do
    names = %w[clinical_document.issued clinical_document.cancelled patient_medication.changed]
    expect(DomainEvents.registry.keys).to include(*names)
    expect(names.flat_map { |n| DomainEvents.registry[n] }).to be_empty
  end
end

# Módulo 19d (ADR 0034): estoque SNCR e registro da Notificação, só trilha.
RSpec.describe "controlled prescription event bindings (ADR 0034)" do
  it "declares every module 19d event with no consumer" do
    names = %w[sncr.numbers_requested sncr.number_used sncr.number_voided controlled_notification.recorded]
    expect(DomainEvents.registry.keys).to include(*names)
    expect(names.flat_map { |n| DomainEvents.registry[n] }).to be_empty
  end
end

# Módulo 20 (ADR 0035): página do PEC, só trilha.
RSpec.describe "patient timeline event bindings (ADR 0035)" do
  it "declares every module 20 city event with no consumer" do
    names = %w[clinical_record.viewed pec.external_view_opened pec.external_view_denied]
    expect(DomainEvents.registry.keys).to include(*names)
    expect(names.flat_map { |n| DomainEvents.registry[n] }).to be_empty
  end
end

# Módulo 21a (ADR 0036): rastreamento do exame, só trilha.
RSpec.describe "exam event bindings (ADR 0036)" do
  it "declares every exam event with no consumer" do
    names = %w[requested authorized denied scheduled collected resulted acknowledged escalated cancelled].map { |k| "exam_order.#{k}" } +
            %w[exam_result.external_recorded exam_provider.fhir_token_rotated exam_provider.fhir_token_revoked exam.patient_looked_up]
    expect(DomainEvents.registry.keys).to include(*names)
    expect(names.flat_map { |n| DomainEvents.registry[n] }).to be_empty
  end
end

# Módulo 21b (ADR 0037; contrato §11 e B19): laboratório municipal, só trilha.
RSpec.describe "municipal lab event bindings (ADR 0037)" do
  it "declares every lab event with no consumer" do
    names = %w[lab_requisition.opened lab_requisition.delivered lab_sample.collected lab_sample.received lab_sample.rejected
               lab_sample.label_printed lab_shipment.sent lab_shipment.received lab_result.entered
               lab_report.rectified lab_report.withdrawn lab_critical.notified lab_exam.version_created lab_releaser.assigned
               lab_releaser.ended lab_middleware.token_rotated lab_middleware.token_revoked exam_order.result_rectified
               exam_order.gal_registered]
    expect(DomainEvents.registry.keys).to include(*names)
    expect(names.flat_map { |n| DomainEvents.registry[n] }).to be_empty
  end

  # ADR 0039: a liberação do laudo vira produção do laboratório municipal.
  it "binds lab_report.released only to the billing consumer" do
    expect(DomainEvents.registry["lab_report.released"].map(&:job)).to eq([ "Billing::LabProductionJob" ])
  end
end

# Módulo 21c (ADR 0038): qualidade e insumos do laboratório, só trilha.
RSpec.describe "lab quality and supplies event bindings (ADR 0038)" do
  it "declares every quality and supplies event with no consumer" do
    names = %w[lab_qc_run.evaluated lab_qc_block.opened lab_qc_block.closed lab_qc_block.action_recorded lab_qc_exception.granted
               lab_qc_review.decided lab_qc_target.accepted lab_qc_rule.changed lab_eqa_round.recorded lab_eqa_annual_report.recorded lab_supply_lot.received
               lab_supply_lot.traced lab_supply_movement.recorded lab_supply_in_use.changed]
    expect(DomainEvents.registry.keys).to include(*names)
    expect(names.flat_map { |n| DomainEvents.registry[n] }).to be_empty
  end
end

# Módulo 22 (ADR 0039): eventos do faturamento declarados, só trilha.
RSpec.describe "billing event bindings (ADR 0039)" do
  it "declares every billing event with no consumer" do
    names = %w[performed_procedure.recorded performed_procedure.cancelled billing_period.closed billing_period.reopened
               billing_period.pending_viewed billing_export.generated billing_export.downloaded billing_settings.changed
               billing_patient.looked_up billing_patient.demographics_updated patient.demographics_updated billing_procedures.listed]
    expect(DomainEvents.registry.keys).to include(*names)
    expect(names.flat_map { |n| DomainEvents.registry[n] }).to be_empty
  end
end

# Módulo 23 (ADR 0040; contrato §9): trilha das linhas de cuidado, só ids.
RSpec.describe "care lines bindings (F-23.3, F-23.5, F-23.7)" do
  it "declara os eventos das linhas de cuidado" do
    %w[care_line.adopted care_line_suggestion.created care_line_suggestion.accepted care_line_suggestion.dismissed
       care_line_enrollment.created care_line_enrollment.ended care_outreach.recorded citizen_condition.withdrawn citizen_condition.declared].each do |name|
      expect(DomainEvents.registry.key?(name)).to be(true), name
    end
  end

  it "liga o problema que muda e a condição declarada às sugestões (Task 10)" do
    expect(DomainEvents.registry["patient_problem.changed"].map(&:job)).to eq([ "CareLines::ProblemChangedJob" ])
    expect(DomainEvents.registry["citizen_condition.declared"].map(&:job)).to eq([ "CareLines::ConditionDeclaredJob" ])
  end
end

# Módulo 24a (ADR 0042): cadastro territorial, só trilha, só ids. Nunca CPF,
# CNS, nome, nascimento ou justificativa sem CPF.
RSpec.describe "territory registry bindings (ADR 0042)" do
  it "declares every territory registry event with no consumer" do
    names = %w[patient.cpf_added micro_area.changed household.saved territory_registration.saved family.responsible_replaced]
    expect(DomainEvents.registry.keys).to include(*names)
    expect(names.flat_map { |n| DomainEvents.registry[n] }).to be_empty
  end

  it "liga a saída do cadastro às linhas de cuidado (L30)" do
    expect(DomainEvents.registry["territory_registration.exited"].map(&:job)).to eq([ "CareLines::RegistrationExitedJob" ])
  end
end

# Módulo 25 (ADR 0043): doenças locais de notificação, só trilha, só ids.
RSpec.describe "disease surveillance bindings (ADR 0043)" do
  it "declares local_disease.changed with no consumer" do
    expect(DomainEvents.registry.keys).to include("local_disease.changed")
    expect(DomainEvents.registry["local_disease.changed"]).to be_empty
  end

  # Só ids e booleanos (notification_id, immediate): nunca a doença, a origem
  # nem dado do paciente. O Surveillance::AlertJob só enfileira o e-mail; o
  # VectorControl::ProposeBlockJob (módulo 35a, Task 11) propõe o bloqueio; o
  # Zoonoses::OpenObservationJob (módulo 35b, Task 12) abre a observação do
  # animal agressor.
  it "declares disease_notification.created consumed by the surveillance alert, the block proposal and the bite observation" do
    expect(DomainEvents.registry.keys).to include("disease_notification.created")
    expect(DomainEvents.registry["disease_notification.created"].map(&:job))
      .to eq([ "Surveillance::AlertJob", "VectorControl::ProposeBlockJob", "Zoonoses::OpenObservationJob" ])
  end

  # Só notification_id (Surveillance::SaveForm): nunca a ficha. A ficha com o
  # bloco do animal abre a observação (módulo 35b, Task 12).
  it "declares disease_notification.updated consumed by the bite observation" do
    expect(DomainEvents.registry.keys).to include("disease_notification.updated")
    expect(DomainEvents.registry["disease_notification.updated"].map(&:job)).to eq([ "Zoonoses::OpenObservationJob" ])
  end

  # Só notification_id e user_id (Surveillance::Transition / Dismiss): nunca o
  # motivo, a classificação nem o número oficial. O andamento propõe o
  # bloqueio quando a possível passa a notified (módulo 35a, Task 11) e abre a
  # observação do animal agressor (módulo 35b, Task 12). O dismissed não tem
  # efeito (Q16).
  it "declares disease_notification.transitioned consumed by the block proposal and the bite observation" do
    expect(DomainEvents.registry.keys).to include("disease_notification.transitioned")
    expect(DomainEvents.registry["disease_notification.transitioned"].map(&:job))
      .to eq([ "VectorControl::ProposeBlockJob", "Zoonoses::OpenObservationJob" ])
  end

  it "declares disease_notification.dismissed (no consumer)" do
    expect(DomainEvents.registry.keys).to include("disease_notification.dismissed")
    expect(DomainEvents.registry["disease_notification.dismissed"]).to be_empty
  end

  # Só weekly_negative_report_id e user_id (Surveillance::RecordNegative).
  it "declares weekly_negative.recorded (no consumer)" do
    expect(DomainEvents.registry.keys).to include("weekly_negative.recorded")
    expect(DomainEvents.registry["weekly_negative.recorded"]).to be_empty
  end
end

# Módulo 26a (ADR 0044): configuração da regulação (prazos e lista do enfermeiro).
RSpec.describe "care regulation bindings (ADR 0044)" do
  # Módulo 26c, Q27: prazos e lista do enfermeiro não entram no documento RIRA;
  # o care_regulation.settings_changed não é gatilho do envio à RNDS.
  it "declares care_regulation.settings_changed with no consumer (Q27)" do
    expect(DomainEvents.registry.keys).to include("care_regulation.settings_changed")
    expect(DomainEvents.registry["care_regulation.settings_changed"]).to be_empty
  end

  it "binds the regulation request, provider and offer events to Regulation::RndsSyncJob only" do
    names = %w[regulation_request.created regulation_request.complemented regulation_request.external
               regulation_request.authorized regulation_request.returned regulation_request.denied
               regulation_request.cancelled regulation_request.scheduled regulation_request.completed
               regulation_request.missed regulation_request.closed care_offer.changed care_provider.changed]
    names.each do |name|
      expect(DomainEvents.registry[name].map(&:job)).to eq([ "Regulation::RndsSyncJob" ]), name
    end
    transition_names = CareRegulation::Transition::PUBLISHED_EVENTS.map { |event| "regulation_request.#{event}" }
    expect(transition_names - names).to be_empty
  end

  # Task 10 (contrato §7, §13 G1, G6): a rede própria acompanha o 17 pelos
  # nove eventos do pedido de agendamento e do horário, mais o nascimento do
  # pedido (rede de segurança da corrida Cancelar × Drain).
  # Módulo 26c, Task 10: o envio à RNDS acompanha os mesmos dez eventos.
  it "binds the scheduling events the own network follows to CareRegulation::AppointmentSyncJob and Regulation::RndsSyncJob" do
    names = %w[appointment.scheduled appointment.checked_in appointment.no_show appointment.expired appointment.booked
               appointment.moved appointment.cancelled appointment_request.closed appointment_request.moved
               appointment_request.created]
    names.each do |name|
      expect(DomainEvents.registry[name].map(&:job)).to eq([ "CareRegulation::AppointmentSyncJob", "Regulation::RndsSyncJob" ]), name
    end
    expect(CareRegulation::AppointmentSyncJob::EVENTS).to match_array(names)
    expect(DomainEvents.registry["appointment.confirmed"]).to be_empty
  end
end

# Módulo 26b (pré-voo A-c13; Task 8): os oito eventos da regulação por laudo
# (número, revisão, reservas de teto, OCI e remessas), só ids, sem consumidor —
# nenhum vai ao Regulation::RndsSyncJob.
RSpec.describe "regulation apac bindings (26b)" do
  it "declares the eight 26b events with no consumer" do
    expect(Regulation::ApacCatalog::DOMAIN_EVENTS).to match_array(
      %w[regulation_authorization.issued regulation_authorization.review_denied fpo_reservation.created fpo_reservation.released
         fpo_reservation.moved oci.closed apac_export.generated oci_queue_export.generated]
    )
    Regulation::ApacCatalog::DOMAIN_EVENTS.each do |name|
      expect(DomainEvents.registry.keys).to include(name)
      expect(DomainEvents.registry[name]).to be_empty, name
    end
  end

  # Task 9 (pré-voo B7): a negativa da revisão é andamento do pedido
  # (`review_denied`, sem situação nova) e publica só
  # regulation_authorization.review_denied — nunca um evento de pedido.
  it "review_denied: andamento sem evento de pedido; só regulation_authorization.review_denied" do
    expect(CareRegulation::Transition::EVENTS).to include("review_denied")
    expect(CareRegulation::Transition::EVENT_FOR).not_to have_key("review_denied")
    expect(CareRegulation::Transition::PUBLISHED_EVENTS).not_to include("review_denied")
    expect(DomainEvents.registry.keys).not_to include("regulation_request.review_denied")
    expect(DomainEvents.registry["regulation_authorization.review_denied"]).to eq([])
  end

  # Task 11 (Q7): o encerramento da OCI não muda a situação do pedido — só
  # oci.closed (regulation_request_id, user_id), sem consumidor; nunca um
  # evento de pedido (o envio à RNDS não o segue).
  # Task 12: a remessa APAC publica só apac_export.generated (apac_export_id,
  # user_id), sem consumidor; o download não publica evento próprio (a trilha é
  # o clinical_record.viewed da lista).
  it "apac_export.generated sem consumidor; nenhum apac_export.downloaded" do
    expect(DomainEvents.registry["apac_export.generated"]).to eq([])
    expect(DomainEvents.registry.keys).not_to include("apac_export.downloaded")
  end

  it "oci.closed sem consumidor; nenhum regulation_request.oci_closed" do
    expect(DomainEvents.registry["oci.closed"]).to eq([])
    expect(DomainEvents.registry.keys.grep(/\Aregulation_request\.oci/)).to be_empty
    expect(CareRegulation::Transition::EVENTS).not_to include("oci_closed")
  end
end

# Módulo 28 (ADR 0046): administração da saúde bucal, consulta odontológica
# finalizada e plano concluído/cancelado; só trilha, só ids, sem consumidor.
RSpec.describe "dental bindings (ADR 0046)" do
  %w[ceo_profile.changed dental.auxiliary_procedures_changed dental.team_association_changed dental_consultation.finalized dental_plan.completed
     dental_plan.cancelled prosthesis_order.created prosthesis_order.stage_changed].each do |name|
    it "declares #{name} with no consumer" do
      expect(DomainEvents.registry.keys).to include(name)
      expect(DomainEvents.registry[name]).to be_empty
    end
  end
end

# Módulo 27a (ADR 0045): configuração da farmácia (locais, equipe, parâmetros e
# mínimos); só trilha, só ids (subject, stock_location_id, staff_user_id,
# user_id), sem consumidor.
RSpec.describe "pharmacy bindings (ADR 0045)" do
  it "declares the vaccine room events with no consumer" do
    %w[vaccine_room.saved vaccine_room_staff.linked vaccine_room_staff.revoked].each do |name|
      expect(DomainEvents.registry.keys).to include(name)
      expect(DomainEvents.registry[name]).to be_empty
    end
  end

  # 26c, Task 6; Task 10: só regulation_rnds.settings_changed tem consumidor.
  it "declares the five regulation_rnds delivery events with no consumer and binds settings_changed to Regulation::RndsSyncJob" do
    (Regulation::RndsCatalog::DOMAIN_EVENTS - %w[regulation_rnds.settings_changed]).each do |name|
      expect(DomainEvents.registry.keys).to include(name)
      expect(DomainEvents.registry[name]).to be_empty
    end
    expect(DomainEvents.registry["regulation_rnds.settings_changed"].map(&:job)).to eq([ "Regulation::RndsSyncJob" ])
  end

  # 26c, Task 10 (contrato §2, gatilhos; pré-voo I12): os 25 eventos do
  # consumidor, com o health_unit.changed novo (mudança de CNES da unidade) e
  # sem o care_regulation.settings_changed (Q27).
  it "binds Regulation::RndsSyncJob to exactly its 25 events" do
    expected = CareRegulation::Transition::PUBLISHED_EVENTS.map { |event| "regulation_request.#{event}" } +
               %w[care_offer.changed care_provider.changed regulation_rnds.settings_changed
                  health_unit.changed] + CareRegulation::AppointmentSyncJob::EVENTS
    bound = DomainEvents.registry.select { |_name, subs| subs.map(&:job).include?("Regulation::RndsSyncJob") }.keys
    expect(bound).to match_array(expected)
    expect(bound.size).to eq(25)
    expect(DomainEvents.registry["health_unit.changed"].map(&:job)).to eq([ "Regulation::RndsSyncJob" ])
  end

  it "declares pharmacy.settings_changed with no consumer" do
    expect(DomainEvents.registry.keys).to include("pharmacy.settings_changed")
    expect(DomainEvents.registry["pharmacy.settings_changed"]).to be_empty
  end

  # Entrada de estoque (nota, doação, abertura); só ids (stock_entry_id,
  # user_id), sem consumidor.
  it "declares stock_receipt.recorded with no consumer" do
    expect(DomainEvents.registry.keys).to include("stock_receipt.recorded")
    expect(DomainEvents.registry["stock_receipt.recorded"]).to be_empty
  end

  # Receita externa digitada na farmácia; só ids (external_prescription_id,
  # user_id), sem consumidor.
  # Conferência da caderneta (módulo 29); só ids, sem consumidor.
  it "declares vaccination.record_checked with no consumer" do
    expect(DomainEvents.registry.keys).to include("vaccination.record_checked")
    expect(DomainEvents.registry["vaccination.record_checked"]).to be_empty
  end

  it "declares the vial events with no consumer" do
    %w[vaccination.vial_opened vaccination.vial_closed].each do |name|
      expect(DomainEvents.registry.keys).to include(name)
      expect(DomainEvents.registry[name]).to be_empty
    end
  end

  it "declares the cold chain excursion events with no consumer" do
    %w[vaccination.cold_chain_excursion vaccination.cold_chain_excursion_decided].each do |name|
      expect(DomainEvents.registry.keys).to include(name)
      expect(DomainEvents.registry[name]).to be_empty
    end
  end

  it "declares vaccination.immunization_recorded with no consumer" do
    expect(DomainEvents.registry.keys).to include("vaccination.immunization_recorded")
    expect(DomainEvents.registry["vaccination.immunization_recorded"]).to be_empty
  end

  # Troca do go-live da sala de vacina (revisão final I3); só ids, sem consumidor.
  it "declares vaccination.settings_changed with no consumer" do
    expect(DomainEvents.registry.keys).to include("vaccination.settings_changed")
    expect(DomainEvents.registry["vaccination.settings_changed"]).to be_empty
  end

  it "declares vaccination.immunization_cancelled with no consumer" do
    expect(DomainEvents.registry.keys).to include("vaccination.immunization_cancelled")
    expect(DomainEvents.registry["vaccination.immunization_cancelled"]).to be_empty
  end

  # Fila RNDS (módulo 29, Task 13): só outbox_id e immunization_id, sem consumidor.
  it "declares the rnds immunization events with no consumer" do
    %w[rnds.immunization_accepted rnds.immunization_rejected].each do |name|
      expect(DomainEvents.registry.keys).to include(name)
      expect(DomainEvents.registry[name]).to be_empty
    end
  end

  it "declares external_prescription.recorded with no consumer" do
    expect(DomainEvents.registry.keys).to include("external_prescription.recorded")
    expect(DomainEvents.registry["external_prescription.recorded"]).to be_empty
  end

  # Transferência do central para a unidade (enviada e recebida); só ids
  # (stock_transfer_id, user_id; o recebimento leva também with_difference),
  # sem consumidor.
  it "declares stock_transfer.sent and stock_transfer.received with no consumer" do
    expect(DomainEvents.registry.keys).to include("stock_transfer.sent", "stock_transfer.received")
    expect(DomainEvents.registry["stock_transfer.sent"]).to be_empty
    expect(DomainEvents.registry["stock_transfer.received"]).to be_empty
  end

  # Ajuste, perda e vencimento (pedido, aprovação, rejeição); só ids
  # (stock_adjustment_id, user_id; o pedido leva também `pending`), sem consumidor.
  it "declares stock_adjustment.recorded, .approved and .rejected with no consumer" do
    names = %w[stock_adjustment.recorded stock_adjustment.approved stock_adjustment.rejected]
    expect(DomainEvents.registry.keys).to include(*names)
    names.each { |name| expect(DomainEvents.registry[name]).to be_empty }
  end

  # Dispensação e devolução; só ids (dispensation_id, user_id). A dispensação
  # vai ao BPA da bolsa de estomia (Billing::SupplyProductionJob, módulo 27
  # insumos, Task 13); a devolução segue sem consumidor.
  it "binds dispensation.recorded to Billing::SupplyProductionJob and declares dispensation.returned with no consumer" do
    expect(DomainEvents.registry.keys).to include("dispensation.recorded", "dispensation.returned")
    expect(DomainEvents.registry["dispensation.recorded"].map(&:job)).to eq([ "Billing::SupplyProductionJob" ])
    expect(DomainEvents.registry["dispensation.returned"]).to be_empty
  end

  # Módulo 30 (ADR 0048): frota, motoristas e destinos; só ids, sem consumidor.
  it "declares transport.vehicle_saved, .driver_saved and .destination_saved with no consumer" do
    names = %w[transport.vehicle_saved transport.driver_saved transport.destination_saved]
    expect(DomainEvents.registry.keys).to include(*names)
    names.each { |name| expect(DomainEvents.registry[name]).to be_empty }
  end

  # Parâmetros do transporte (T27): id da cidade e nomes das chaves; sem consumidor.
  it "declares transport.settings_changed with no consumer" do
    expect(DomainEvents.registry.keys).to include("transport.settings_changed")
    expect(DomainEvents.registry["transport.settings_changed"]).to be_empty
  end

  # Viagens (Task 4) e passageiros (Task 5): só ids; o consumidor dos avisos
  # ao cidadão (Task 14) filtra pela situação da viagem.
  it "binds transport.trip_confirmed, .trip_cancelled, .trip_changed, .passenger_added and .passenger_removed to Transport::NoticeJob" do
    names = %w[transport.trip_confirmed transport.trip_cancelled transport.trip_changed transport.passenger_added
               transport.passenger_removed]
    names.each { |name| expect(DomainEvents.registry[name].map(&:job)).to eq([ "Transport::NoticeJob" ]) }
  end

  # Motorista e correção (Task 8): só ids, sem consumidor.
  it "declares transport.trip_started, .trip_done and .attendance_corrected with no consumer" do
    names = %w[transport.trip_started transport.trip_done transport.attendance_corrected]
    expect(DomainEvents.registry.keys).to include(*names)
    names.each { |name| expect(DomainEvents.registry[name]).to be_empty }
  end

  # Laudo de TFD (Task 9): só ids (tfd_case_id, user_id), sem consumidor.
  it "declares tfd.case_created and .case_submitted with no consumer" do
    names = %w[tfd.case_created tfd.case_submitted]
    expect(DomainEvents.registry.keys).to include(*names)
    names.each { |name| expect(DomainEvents.registry[name]).to be_empty }
  end

  # Comissão de TFD (Task 10): só ids (e o código da decisão), sem consumidor.
  it "declares tfd.case_decided, .case_cancelled and .case_updated with no consumer" do
    names = %w[tfd.case_decided tfd.case_cancelled tfd.case_updated]
    expect(DomainEvents.registry.keys).to include(*names)
    names.each { |name| expect(DomainEvents.registry[name]).to be_empty }
  end

  # Trechos do TFD (Task 11): só ids; o trecho feito e a alimentação
  # calculada vão ao consumidor do BPA (Task 13).
  it "declares tfd.leg_added with no consumer, and binds tfd.leg_done and .allowances_calculated to Billing::TfdProductionJob" do
    expect(DomainEvents.registry.keys).to include("tfd.leg_added", "tfd.leg_done", "tfd.allowances_calculated")
    expect(DomainEvents.registry["tfd.leg_added"]).to be_empty
    %w[tfd.leg_done tfd.allowances_calculated].each do |name|
      expect(DomainEvents.registry[name].map(&:job)).to eq([ "Billing::TfdProductionJob" ])
    end
  end

  # Módulo 31 (contrato §13): troca dos parâmetros do CAPS, sem payload e sem consumidor.
  it "declares psychosocial.settings_changed with no consumer" do
    expect(DomainEvents.registry.keys).to include("psychosocial.settings_changed")
    expect(DomainEvents.registry["psychosocial.settings_changed"]).to be_empty
  end

  # Módulo 31 (contrato §13; Task 4): encaminhamento, acolhimento e matrícula;
  # só ids, sem consumidor.
  it "declares psychosocial.referral_created, .reception_recorded, .enrolled and .enrollment_closed with no consumer" do
    names = %w[psychosocial.referral_created psychosocial.reception_recorded psychosocial.enrolled psychosocial.enrollment_closed]
    expect(DomainEvents.registry.keys).to include(*names)
    names.each { |name| expect(DomainEvents.registry[name]).to be_empty }
  end

  # Módulo 31 (contrato §13; Task 5): PTS gravado e revisão vencida (care_plan_id);
  # só ids, sem consumidor.
  it "declares psychosocial.care_plan_saved and .care_plan_review_due with no consumer" do
    names = %w[psychosocial.care_plan_saved psychosocial.care_plan_review_due]
    expect(DomainEvents.registry.keys).to include(*names)
    names.each { |name| expect(DomainEvents.registry[name]).to be_empty }
  end

  # Módulo 31 (contrato §13 e §8; Tasks 7 e 12): ação gravada e cancelada
  # (action_id); só ids. A gravada vai ao BPA (Billing::PsychosocialProductionJob);
  # a cancelada não tem consumidor (CancelAction cancela a linha na transação).
  it "binds psychosocial.action_recorded to Billing::PsychosocialProductionJob and declares .action_cancelled with no consumer" do
    expect(DomainEvents.registry.keys).to include("psychosocial.action_recorded", "psychosocial.action_cancelled")
    expect(DomainEvents.registry["psychosocial.action_recorded"].map(&:job)).to eq([ "Billing::PsychosocialProductionJob" ])
    expect(DomainEvents.registry["psychosocial.action_cancelled"]).to be_empty
  end

  # Módulo 31 (contrato §13; Task 8): acolhimento noturno (night_stay_id); só
  # ids, sem consumidor.
  it "declares psychosocial.night_stay_started, .night_stay_closed and .night_limit_overridden with no consumer" do
    names = %w[psychosocial.night_stay_started psychosocial.night_stay_closed psychosocial.night_limit_overridden]
    expect(DomainEvents.registry.keys).to include(*names)
    names.each { |name| expect(DomainEvents.registry[name]).to be_empty }
  end

  # Módulo 31 (contrato §13; Task 9): fechamento e reabertura do mês da RAAS
  # (health_unit_id, month); sem consumidor.
  it "declares psychosocial.month_closed and .month_reopened with no consumer" do
    names = %w[psychosocial.month_closed psychosocial.month_reopened]
    expect(DomainEvents.registry.keys).to include(*names)
    names.each { |name| expect(DomainEvents.registry[name]).to be_empty }
  end

  # Módulo 31 (contrato §13; Task 10): remessa RAAS gerada e baixada
  # (raas_export_id); sem consumidor.
  it "declares psychosocial.raas_exported and .raas_downloaded with no consumer" do
    names = %w[psychosocial.raas_exported psychosocial.raas_downloaded]
    expect(DomainEvents.registry.keys).to include(*names)
    names.each { |name| expect(DomainEvents.registry[name]).to be_empty }
  end

  # Módulo 31 (contrato §13; Task 11): matriciamento gravado (matrix_support_id); sem consumidor.
  it "declares psychosocial.matrix_support_recorded with no consumer" do
    expect(DomainEvents.registry.keys).to include("psychosocial.matrix_support_recorded")
    expect(DomainEvents.registry["psychosocial.matrix_support_recorded"]).to be_empty
  end

  # Pagamento e prestação de contas do TFD (Task 12): só ids, sem consumidor.
  it "declares tfd.payment_recorded and tfd.accountability_closed with no consumer" do
    names = %w[tfd.payment_recorded tfd.accountability_closed]
    expect(DomainEvents.registry.keys).to include(*names)
    names.each { |name| expect(DomainEvents.registry[name]).to be_empty }
  end

  # Módulo 32a (ADR 0050; contrato §12; Task 6): chegada na UPA (encounter_id);
  # só o id, sem consumidor.
  it "declares urgency.arrived with no consumer" do
    expect(DomainEvents.registry.keys).to include("urgency.arrived")
    expect(DomainEvents.registry["urgency.arrived"]).to be_empty
  end

  # Módulo 32a (Task 7): classificação e reclassificação (encounter_id,
  # classification_id); só ids, sem consumidor.
  it "declares urgency.classified and urgency.reclassified with no consumer" do
    names = %w[urgency.classified urgency.reclassified]
    expect(DomainEvents.registry.keys).to include(*names)
    names.each { |name| expect(DomainEvents.registry[name]).to be_empty }
  end

  # Módulo 32a (Tasks 9, 11 e 13): identificação do provisório (encounter_id,
  # patient_id, merged_from_id? e contagens) e desfecho do encontro
  # (encounter_id); os dois vão ao BPA da urgência (Billing::UrgencyProductionJob).
  it "binds urgency.patient_identified and urgency.encounter_closed to Billing::UrgencyProductionJob" do
    names = %w[urgency.patient_identified urgency.encounter_closed]
    expect(DomainEvents.registry.keys).to include(*names)
    names.each { |name| expect(DomainEvents.registry[name].map(&:job)).to eq([ "Billing::UrgencyProductionJob" ]) }
  end

  # Módulo 32a (Task 8): "chamar de novo" (attendance_id, call_id); só ids,
  # sem consumidor.
  it "declares attendance.recalled with no consumer" do
    expect(DomainEvents.registry.keys).to include("attendance.recalled")
    expect(DomainEvents.registry["attendance.recalled"]).to be_empty
  end

  # Módulo 32a (Task 12): pareamento e revogação da TV (display_id); só ids,
  # sem consumidor.
  it "declares waiting_room.display_paired and waiting_room.display_revoked with no consumer" do
    %w[waiting_room.display_paired waiting_room.display_revoked].each do |name|
      expect(DomainEvents.registry.keys).to include(name)
      expect(DomainEvents.registry[name]).to be_empty
    end
  end

  # Módulo 32b (Task 6; contrato §10): entrada, troca e saída do leito da
  # observação (encounter_id, stay_id); só ids, sem consumidor.
  it "declares urgency.observation_started and urgency.observation_ended with no consumer" do
    names = %w[urgency.observation_started urgency.observation_ended]
    expect(DomainEvents.registry.keys).to include(*names)
    names.each { |name| expect(DomainEvents.registry[name]).to be_empty }
  end

  # Módulo 32b (Task 7; contrato §10): a prescrição interna emitida e suspensa
  # (encounter_id, prescription_id); só ids, sem consumidor.
  it "declares urgency.prescription_issued and urgency.prescription_suspended with no consumer" do
    names = %w[urgency.prescription_issued urgency.prescription_suspended]
    expect(DomainEvents.registry.keys).to include(*names)
    names.each { |name| expect(DomainEvents.registry[name]).to be_empty }
  end

  # Módulo 32b (Task 9; contrato §10): a checagem da medicação
  # (encounter_id, administration_id); só ids, sem consumidor.
  it "declares urgency.medication_checked with no consumer" do
    expect(DomainEvents.registry.keys).to include("urgency.medication_checked")
    expect(DomainEvents.registry["urgency.medication_checked"]).to be_empty
  end

  # Módulo 32b (Task 10; contrato §10; R7): a falta de estoque da checagem
  # (shortfall_id); só o id, sem consumidor.
  it "declares urgency.stock_shortfall_recorded with no consumer" do
    expect(DomainEvents.registry.keys).to include("urgency.stock_shortfall_recorded")
    expect(DomainEvents.registry["urgency.stock_shortfall_recorded"]).to be_empty
  end

  # Módulo 32b (Task 11; contrato §7): a conciliação da falta pela farmácia
  # (shortfall_id); só o id, sem consumidor.
  it "declares pharmacy.urgency_shortfall_reconciled with no consumer" do
    expect(DomainEvents.registry.keys).to include("pharmacy.urgency_shortfall_reconciled")
    expect(DomainEvents.registry["pharmacy.urgency_shortfall_reconciled"]).to be_empty
  end

  # Módulo 32a (Task 18, conferência final): os eventos do módulo são
  # exatamente os oito do contrato §12, e só os dois do fechamento e da
  # identificação têm consumidor (o BPA da urgência). Módulo 32b (Task 17;
  # Q10, A27): mais os sete do contrato §10 (15 nomes); nenhum deles tem consumidor.
  it "declares exactly the 15 events of modules 32a and 32b, and only the two of 32a have a consumer" do
    names = DomainEvents.registry.keys.grep(/\A(urgency|waiting_room)\.|\Aattendance\.recalled\z|\Apharmacy\.urgency_shortfall_reconciled\z/)
    expect(names).to contain_exactly("urgency.arrived", "urgency.classified", "urgency.reclassified", "urgency.patient_identified",
                                     "urgency.encounter_closed", "attendance.recalled", "waiting_room.display_paired",
                                     "waiting_room.display_revoked", "urgency.observation_started", "urgency.observation_ended",
                                     "urgency.prescription_issued", "urgency.prescription_suspended",
                                     "urgency.medication_checked", "urgency.stock_shortfall_recorded",
                                     "pharmacy.urgency_shortfall_reconciled")
    expect(names.size).to eq(15)
    consumed = names.reject { |name| DomainEvents.registry[name].empty? }
    expect(consumed).to contain_exactly("urgency.patient_identified", "urgency.encounter_closed")
  end

  # Módulo 33 (ADR 0051; Tasks 6 e 11, F-13): a abertura de um anexo protegido
  # ou da identidade preservada — manifestation_id e access_id; sem consumidor.
  it "declares ombudsman.identity_viewed with no consumer" do
    expect(DomainEvents.registry.keys).to include("ombudsman.identity_viewed")
    expect(DomainEvents.registry["ombudsman.identity_viewed"]).to be_empty
  end

  # Módulo 33 (ADR 0051; Task 8): a manifestação registrada
  # (Ombudsman::Register) — só manifestation_id; sem consumidor.
  it "declares ombudsman.manifestation_received with no consumer" do
    expect(DomainEvents.registry.keys).to include("ombudsman.manifestation_received")
    expect(DomainEvents.registry["ombudsman.manifestation_received"]).to be_empty
  end

  # Módulo 33 (ADR 0051; Task 9; Q21): o primeiro bloqueio do dia pelo teto da
  # denúncia anônima — payload {}; o consumidor só enfileira o e-mail do teto.
  it "binds ombudsman.anonymous_cap_reached to Ombudsman::CapAlertJob" do
    expect(DomainEvents.registry["ombudsman.anonymous_cap_reached"].map(&:job)).to eq([ "Ombudsman::CapAlertJob" ])
  end

  # Módulo 33 (ADR 0051; Task 12): o encaminhamento por extrato
  # (Ombudsman::Forward) e a resposta do respondente
  # (Ombudsman::ReplyForwarding) — manifestation_id e forwarding_id; sem
  # consumidor.
  it "declares ombudsman.forwarded and ombudsman.forwarding_replied with no consumer" do
    %w[ombudsman.forwarded ombudsman.forwarding_replied].each do |name|
      expect(DomainEvents.registry.keys).to include(name)
      expect(DomainEvents.registry[name]).to be_empty
    end
  end

  # Módulo 33 (ADR 0051; Task 13): a conclusão da manifestação
  # (Ombudsman::FinalResponse; o arquivamento entra na Task 14) —
  # manifestation_id e outcome; sem consumidor.
  it "declares ombudsman.concluded with no consumer" do
    expect(DomainEvents.registry.keys).to include("ombudsman.concluded")
    expect(DomainEvents.registry["ombudsman.concluded"]).to be_empty
  end

  # Módulo 33 (ADR 0051; Task 14): a reabertura (Ombudsman::Reopen, de ofício
  # ou ao aceitar o pedido) — só manifestation_id; sem consumidor.
  it "declares ombudsman.reopened with no consumer" do
    expect(DomainEvents.registry.keys).to include("ombudsman.reopened")
    expect(DomainEvents.registry["ombudsman.reopened"]).to be_empty
  end

  # Módulo 33 (ADR 0051; Task 20, conferência final): o registro tem
  # exatamente os sete eventos do contrato (Ombudsman::Catalog::DOMAIN_EVENTS) e
  # nenhum outro ombudsman.*; só o teto da denúncia anônima tem consumidor.
  it "declares exactly the seven ombudsman events of the contract; only anonymous_cap_reached is consumed" do
    names = DomainEvents.registry.keys.grep(/\Aombudsman\./)
    expect(names).to match_array(Ombudsman::Catalog::DOMAIN_EVENTS)
    expect(names.size).to eq(7)
    consumed = names.reject { |name| DomainEvents.registry[name].empty? }
    expect(consumed).to eq([ "ombudsman.anonymous_cap_reached" ])
    expect(DomainEvents.registry["ombudsman.anonymous_cap_reached"].map(&:job)).to eq([ "Ombudsman::CapAlertJob" ])
  end
end

# Módulo 24b (ADR 0052; contrato §1; Task 6): a atribuição de microárea, só ids.
RSpec.describe "home visit bindings (ADR 0052)" do
  it "declares micro_area.field_assignment_changed with no consumer" do
    expect(DomainEvents.registry.keys).to include("micro_area.field_assignment_changed")
    expect(DomainEvents.registry["micro_area.field_assignment_changed"]).to be_empty
  end

  # Task 10: a retirada (home_visit_id, home_visit_day_id, user_id) e o
  # fechamento da folha (home_visit_day_id, closed_by) — só ids, nunca o motivo.
  it "declares home_visit.withdrawn and home_visit_day.closed with no consumer" do
    names = %w[home_visit.withdrawn home_visit_day.closed]
    expect(DomainEvents.registry.keys).to include(*names)
    expect(names.flat_map { |name| DomainEvents.registry[name] }).to be_empty
  end

  # Task 8: o registro da visita (HomeVisits::Record) — home_visit_id,
  # home_visit_day_id e user_id, nunca motivo, medida, observação ou pessoa.
  it "declares home_visit.recorded with no consumer" do
    expect(DomainEvents.registry.keys).to include("home_visit.recorded")
    expect(DomainEvents.registry["home_visit.recorded"]).to be_empty
  end

  # Task 19: o cadastro (FieldDevices::Register: field_device_id, user_id) e a
  # revogação do aparelho de campo (FieldDevices::Revoke: field_device_id,
  # user_id, reason) — nunca o token, o digest nem o nome do aparelho.
  it "declares field_device.registered and field_device.revoked with no consumer" do
    names = %w[field_device.registered field_device.revoked]
    expect(HomeVisits::Catalog::DOMAIN_EVENTS).to include(*names)
    expect(DomainEvents.registry.keys).to include(*names)
    expect(names.flat_map { |name| DomainEvents.registry[name] }).to be_empty
  end

  # Task 13: a gravação da atividade coletiva (CollectiveActivities::Record) e
  # o "registrada por engano" (CollectiveActivities::MarkMistaken) —
  # collective_activity_id e user_id, nunca tema, público, prática, motivo ou
  # pessoa.
  it "declares collective_activity.recorded and collective_activity.marked_mistaken with no consumer" do
    names = CollectiveActivities::Catalog::DOMAIN_EVENTS
    expect(names).to eq(%w[collective_activity.recorded collective_activity.marked_mistaken])
    expect(DomainEvents.registry.keys).to include(*names)
    expect(names.flat_map { |name| DomainEvents.registry[name] }).to be_empty
  end

  # Task 25 (conferência final, contrato §1 e Q30): os oito eventos do 24b, nem
  # um a mais com os prefixos do módulo (field_sync.* não existe), nenhum com
  # consumidor; os dois catálogos somam exatamente os oito.
  it "declares exactly the eight 24b events of the contract, none consumed" do
    contract = %w[home_visit.recorded home_visit.withdrawn home_visit_day.closed collective_activity.recorded
                  collective_activity.marked_mistaken field_device.registered field_device.revoked
                  micro_area.field_assignment_changed]
    names = DomainEvents.registry.keys.select do |name|
      name.match?(/\A(home_visit|home_visit_day|collective_activity|field_device|field_sync)\./) ||
        name == "micro_area.field_assignment_changed"
    end
    expect(names).to match_array(contract)
    expect(HomeVisits::Catalog::DOMAIN_EVENTS + CollectiveActivities::Catalog::DOMAIN_EVENTS).to match_array(contract)
    expect(names.flat_map { |name| DomainEvents.registry[name] }).to be_empty
  end

  # Módulo 35a (contrato §17; Task 2; Q26(2)): os 20 eventos da vigilância ambiental,
  # na ordem da tabela, todos sem consumidor (nenhum módulo consome o
  # transmission_block.*; a Task 11 liga o consumidor do 25).
  it "declares the twenty 35a events of the contract with no consumer" do
    contract = %w[city_block.changed household_vector_profile.changed vector_stock.shortfall_recorded
                  vector_stock.shortfall_reconciled ovitrap.installed ovitrap.collected ovitrap_reading.counted
                  vector_task.opened vector_task.closed liraa_survey.drawn liraa_survey.closed
                  transmission_block.proposed transmission_block.confirmed transmission_block.dismissed
                  transmission_block.closed transmission_block_case.address_viewed vector_sample.result_recorded
                  vector_parameters.changed vector_product.changed transmission_block_case.moved]
    expect(VectorControl::Catalog::DOMAIN_EVENTS).to eq(contract)
    expect(DomainEvents.registry.keys).to include(*contract)
    expect(contract.flat_map { |name| DomainEvents.registry[name] }).to be_empty
  end

  # Módulo 35b (contrato §16 e Q26; plano, Task 2, Desvio 3): os 20 eventos do
  # centro de zoonoses, na ordem da lista, mais as duas trilhas (21 e 22),
  # todos sem consumidor (o OpenObservationJob, Task 12, consome os do 25).
  it "declares the twenty-two 35b events of the contract with no consumer" do
    contract = %w[animal.registered animal.changed rabies_campaign.changed rabies_vaccination.recorded
                  rabies_vaccination.cancelled zoonoses_demand.opened zoonoses_demand.changed bite_observation.opened
                  bite_observation.closed bite_observation.contact_viewed leish_survey.changed leish_test.recorded
                  leish_dog_outcome.recorded collar.placed collar.removed shelter_stay.opened shelter_stay.closed
                  neutering.recorded euthanasia.recorded zoonoses_parameters.changed animal.viewed zoonoses_demand.viewed]
    expect(Zoonoses::Catalog::DOMAIN_EVENTS).to eq(contract)
    expect(DomainEvents.registry.keys).to include(*contract)
    expect(contract.flat_map { |name| DomainEvents.registry[name] }).to be_empty
  end

  # Módulo 27b, Task 5: complemento BNAFAR do lote; só ids (stock_lot_id, user_id).
  it "declares stock_lot.bnafar_completed with no consumer" do
    expect(DomainEvents.registry.keys).to include("stock_lot.bnafar_completed")
    expect(DomainEvents.registry["stock_lot.bnafar_completed"]).to be_empty
  end

  # Módulo 27b, Task 9: saída externa gravada; só ids (stock_external_exit_id, user_id).
  it "declares stock_external_exit.recorded with no consumer" do
    expect(DomainEvents.registry.keys).to include("stock_external_exit.recorded")
    expect(DomainEvents.registry["stock_external_exit.recorded"]).to be_empty
  end

  # Módulo 27b, Task 14: importação do saldo inicial aplicada e desfeita; só ids (opening_import_id, user_id).
  it "declares opening_import.applied and opening_import.reverted with no consumer" do
    %w[opening_import.applied opening_import.reverted].each do |name|
      expect(DomainEvents.registry.keys).to include(name)
      expect(DomainEvents.registry[name]).to be_empty
    end
  end

  # Módulo 27b, Task 11: remessas e registros do envio ao SI-BNAFAR; só ids.
  it "declares the bnafar submission and record events with no consumer" do
    %w[bnafar_submission.queued bnafar_submission.finished bnafar_submission.lost bnafar_record.rejected bnafar_record.deleted bnafar_record.corrected].each do |name|
      expect(DomainEvents.registry.keys).to include(name)
      expect(DomainEvents.registry[name]).to be_empty
    end
  end

  # Módulo 27 insumos, Task 9 (contrato §9): inscrição aberta, renovada e
  # encerrada na consulta; só ids (supply_enrollment_id, consultation_id, user_id).
  it "declares supply_enrollment.opened, renewed, closed and inactivated with no consumer" do
    %w[supply_enrollment.opened supply_enrollment.renewed supply_enrollment.closed supply_enrollment.inactivated].each do |name|
      expect(Supplies::Catalog::DOMAIN_EVENTS).to include(name)
      expect(DomainEvents.registry.keys).to include(name)
      expect(DomainEvents.registry[name]).to be_empty
    end
  end

  # Módulo 27 insumos, Task 14 (contrato §9): o andamento do comodato
  # (emprestado, devolvido, trocado, perdido); só ids (device_loan_id, status,
  # user_id), nunca o boletim.
  it "declares device_loan.changed with no consumer" do
    expect(Supplies::Catalog::DOMAIN_EVENTS).to include("device_loan.changed")
    expect(DomainEvents.registry.keys).to include("device_loan.changed")
    expect(DomainEvents.registry["device_loan.changed"]).to be_empty
  end

  # Módulo 27 insumos, Task 16 (contrato §9; Q12): a importação dos pacientes
  # atuais aplicada; só ids (supply_enrollment_import_id, user_id).
  it "declares supply_enrollment_import.applied with no consumer" do
    expect(Supplies::Catalog::DOMAIN_EVENTS).to include("supply_enrollment_import.applied")
    expect(DomainEvents.registry.keys).to include("supply_enrollment_import.applied")
    expect(DomainEvents.registry["supply_enrollment_import.applied"]).to be_empty
  end
end
