# ReencryptionJob: conta as linhas ITERADAS por target, prova a re-encriptação
# real sob rotação de chave (R41) e, pelo EachCityJob, que o ciphertext muda no
# banco de CADA cidade ativa — e não no de uma cidade não ativa.
require "rails_helper"

RSpec.describe ReencryptionJob do
  let(:city_a) { create(:city, database_url: city_database_url(TEST_CITY_A_DATABASE)) }

  # ReencryptionJob prepends EachCityJob, cujo #perform não devolve o stats
  # hash do job (só agrega falhas ou levanta) — para inspecionar `stats` por
  # cidade, chamamos o corpo do job direto na conexão que o harness já abriu,
  # como 5b já fez para rebuild_dashboard_metrics_job_spec/reconcile_consents_job_spec.
  def call_body(**kwargs)
    described_class.instance_method(:perform).super_method.bind_call(described_class.new, **kwargs)
  end

  # Pedidos de exclusão já decididos (ADR 0026): o trigger só os deixa re-cifrar o cpf.
  def decided_erasure_requests!
    verifier = User.create!(email_address: "v-#{SecureRandom.hex(3)}@x.com", password: "secret123")
    admin = User.create!(email_address: "a-#{SecureRandom.hex(3)}@x.com", password: "secret123")
    mk = lambda do |cpf, status, **attrs|
      citizen = Citizen.create!(cpf: cpf, phone: "+55419#{rand(10_000_000..99_999_999)}")
      CitizenErasureRequest.create!(cpf: cpf, presented_citizen: citizen, requested_by_user: verifier,
                                    document_checked: true, status: status, **attrs)
    end
    confirmed = mk.call("52998224725", "pending")
    confirmed.update_columns(status: "confirmed", cpf: "erased:#{SecureRandom.uuid}", decided_by_user_id: admin.id, decided_at: Time.current)
    rejected = mk.call("11144477735", "pending")
    rejected.update_columns(status: "rejected", cpf: "erased:#{SecureRandom.uuid}", decided_by_user_id: admin.id,
                            decided_at: Time.current, reject_reason: "documento não confere")
    retained = mk.call("39053344705", "retained", decided_at: Time.current)
    [confirmed, rejected, retained]
  end

  def decision_columns(request)
    request.reload.attributes.slice("status", "decided_by_user_id", "decided_at", "reject_reason",
                                    "requested_by_user_id", "presented_citizen_id", "document_checked")
  end

  it "re-cifra o cpf de pedidos de exclusão já decididos sem tocar na decisão" do
    reqs = decided_erasure_requests!
    confirmed, _rejected, retained = reqs
    before = reqs.map { |r| decision_columns(r) }
    cpfs = reqs.map { |r| r.reload.cpf }

    expect { call_body(only: [:citizen_erasure_request]) }.not_to raise_error

    expect(reqs.map { |r| decision_columns(r) }).to eq(before)
    expect(reqs.map { |r| r.reload.cpf }).to eq(cpfs)
    expect(retained.cpf).to eq("39053344705")
    expect(confirmed.cpf).to start_with("erased:")
  end

  it "executa sem levantar e conta as linhas ITERADAS por target (sem MunicipalityChannel, D9)" do
    User.create!(email_address: "rotate@example.org", password: "secret123", otp_secret: "S3CR3T")
    Conversation.create!(phone: "+551199999", state: :greeting)

    stats = call_body

    expect(stats.keys).to match_array(%w[User Conversation InboundMessage OutboundMessage Consent Author Citizen CitizenErasureRequest
                                         CitizenSession OtpChallenge Professional IntegrationCredential LediOutboxEntry Patient
                                         Consultation ConsultationAddendum ClinicalRecordOpening ConsultationDraftAction
                                         SignerCertificate SignatureSession SignatureOauthState SignatureRequest Signature
                                         ClinicalDocument PrescriptionItem PatientMedication PatientMedicationEvent
                                         PecSetting ExamOrder ExamOrderEvent ExamResult ExamFile
                                         LabRequisition LabResult LabHl7Receipt LabReport LabCriticalNotice
                                         LabQcException LabQcReviewItem
                                         PerformedProcedure BillingPeriod BillingExport
                                         CareLineEnrollment CareLineSuggestion CareOutreachContact CitizenDeclaredCondition
                                         HouseholdVersion Family IndividualRegistration IndividualRegistrationVersion
                                         DiseaseNotification DiseaseNotificationEvent
                                         RegulationRequest RegulationRequestEvent RegulationAuthorization
                                         StockMovement StockTransferItem StockAdjustment StockExternalExit BnafarRecord OpeningImport ExternalPrescription
                                         ExternalPrescriptionItem Dispensation DispensationItem SupplyEnrollment DeviceLoan SupplyEnrollmentImport
                                         DentalTreatmentPlan DentalTreatmentPlanItem DentalProsthesisStage
                                         Immunization RndsOutboxEntry VialOpening StockLotBlock
                                         TransportDriver TransportSeries TransportTrip TransportTripPassenger
                                         TransportAttendanceCorrection TfdCase TfdCaseEvent TfdAccountability
                                         PsychosocialReferral PsychosocialReception PsychosocialEnrollment PsychosocialCarePlan
                                         PsychosocialAction PsychosocialActionParticipant PsychosocialMonthlyRecord
                                         PsychosocialMonthClosure PsychosocialRaasExport PsychosocialMatrixSupport
                                         PsychosocialMatrixCase PsychosocialNightStay
                                         UrgencyClassification UrgencyOutcome UrgencyPrescription UrgencyPrescriptionItem
                                         UrgencyAdministration UrgencyStockShortfall
                                         OmbudsmanManifestation OmbudsmanEvent OmbudsmanForwarding OmbudsmanIdentityAccess
                                         OmbudsmanAttachment OmbudsmanReopenRequest
                                         HomeVisit CollectiveActivity CollectiveActivityParticipant
                                         VectorSample VectorStockShortfall OvitrapReading VectorTask TransmissionBlock
                                         Animal RabiesVaccination ZoonosesDemand BiteObservation LeishDogOutcome
                                         Euthanasia RegulationRndsDelivery RegulationLaudo ApacExport OciQueueExport])
    expect(stats["User"]).to be >= 1
    expect(stats["Conversation"]).to be >= 1
  end

  # ADR 0037: as linhas do laboratório municipal só crescem (triggers), mas
  # aceitam a regravação do texto cifrado sob a marca da re-cifra.
  it "re-cifra as linhas do laboratório municipal sem esbarrar nos triggers de imutabilidade" do
    lab_city!
    provider = lab_provider!
    version = lab_exam!(provider: provider).current_version
    req = lab_requisition_row!(provider: provider, version: version)
    req.update!(clinical_info: "gestante")
    result = LabResult.create!(lab_requisition_item: req.items.first, analyte_key: "glicose", value: "450", unit: "mg/dL",
                               flag: "critical_high", source: "typed", entered_by_user: lab_staff!, entered_at: Time.current)
    token = LabMiddlewareToken.create!(exam_provider: provider, token_digest: LabMiddlewareToken.digest(SecureRandom.hex(20)))
    receipt = LabHl7Receipt.create!(lab_middleware_token: token, control_id: "C1", message_type: "OUL^R22", raw: "MSH|^~\\&|")
    report = LabReport.create!(lab_requisition: req, exam_provider: provider, version: 1, partial: false, status: "pending_signature",
                               signature_kind: "icp", released_by_user: lab_releaser!(provider), content: { "a" => 1 }.to_json,
                               content_sha256: "a" * 64, verification_token: ClinicalDocuments::Codes.token,
                               short_code: ClinicalDocuments::Codes.short_code)
    notice = LabCriticalNotice.create!(lab_result: result, notified_person: "Dra. Ana", notified_role: "médica", channel: "telefone",
                                       notified_at: Time.current, recorded_by_user: lab_staff!)
    raw = ->(table, column, id) { ApplicationRecord.connection.select_value("SELECT #{column} FROM #{table} WHERE id = #{ApplicationRecord.connection.quote(id)}") }
    cells = [ [ "lab_requisitions", "mother_name", req.id ], [ "lab_results", "value", result.id ], [ "lab_hl7_receipts", "raw", receipt.id ],
              [ "lab_reports", "content", report.id ], [ "lab_critical_notices", "notified_person", notice.id ] ]
    before = cells.map { |cell| raw.call(*cell) }

    stats = call_body(only: %i[lab_requisition lab_result lab_hl7_receipt lab_report lab_critical_notice])

    expect(stats).to eq("LabRequisition" => 1, "LabResult" => 1, "LabHl7Receipt" => 1, "LabReport" => 1, "LabCriticalNotice" => 1)
    cells.zip(before).each do |cell, old|
      now = raw.call(*cell)
      expect(now).to be_present
      expect(now).not_to eq(old), "#{cell[0]}.#{cell[1]} não foi re-cifrado"
    end
    expect([ req.reload.mother_name, result.reload.value, receipt.reload.raw, report.reload.content_data, notice.reload.notified_person ])
      .to eq([ "Joana", "450", "MSH|^~\\&|", { "a" => 1 }, "Dra. Ana" ])
  end

  # Módulo 26b (Task 3; Q17, pré-voo B2, B6): o laudo (sem trigger de linha),
  # o motivo de passar do teto (guarda da autorização) e as duas remessas (só
  # acréscimo) aceitam a regravação do texto cifrado sob a marca da re-cifra.
  it "re-cifra o laudo, o motivo do teto e as remessas da regulação por laudo sem esbarrar nos triggers" do
    regulation_city!
    unit = create_unit("UBS Laudo Re-cifra")
    doctor = doctor!(unit)
    consultation = started_consultation!(unit: unit, doctor: doctor, citizen: verified_citizen!(7))
    request = RegulationRequest.create!(patient: consultation.patient, consultation: consultation, requester_user: doctor, requester_cbo: "225125",
                                        requester_unit: unit, target_type: "procedure", target_code: "0305010107", target_name: "HEMODIÁLISE",
                                        cid10: "N180", justification: "Doença renal crônica", suggested_color: "yellow", status: "pending",
                                        requested_at: Time.current, due_on: Date.current + 30, authorization_kind: "apac")
    laudo = RegulationLaudo.create!(regulation_request: request, clinical_summary: "Paciente em hemodiálise há dois anos",
                                    cid_principal: "N180", clinic: "03")
    admin = regulation_admin!
    provider = external_provider!
    offer = offer!(provider: provider, target_type: "procedure", target_code: "0305010107")
    line = FpoLine.create!(competence: "202612", care_provider: provider, level: "procedure", code: "0305010107", financing: "mac",
                           quantity: 10, amount_cents: 100_000, created_by_user: admin, updated_by_user: admin)
    auth = RegulationAuthorization.create!(regulation_request: request, care_offer: offer, month: offer.month, authorized_by_user: care_regulator!,
                                           authorization_kind: "apac", stage: "issued", number: "4126200000017", fpo_line: line,
                                           reserved_cents: 15_000, ceiling_override_reason: "Paciente sem alternativa")
    apac = ApacExport.create!(competence: "202612", health_unit: unit, file: "APAC 52998224725", sha256: "a" * 64, layout_version: "2026-07-08",
                              apacs: 1, version: 1, generated_by_user: admin, generated_at: Time.current)
    queue = OciQueueExport.create!(competence: "202612", file: "cpf;nome", sha256: "b" * 64, rows: 1, version: 1, generated_at: Time.current)
    raw = ->(table, column, id) { ApplicationRecord.connection.select_value("SELECT #{column} FROM #{table} WHERE id = #{ApplicationRecord.connection.quote(id)}") }
    cells = [ [ "regulation_laudos", "clinical_summary", laudo.id ], [ "regulation_laudos", "clinic", laudo.id ],
              [ "regulation_authorizations", "ceiling_override_reason", auth.id ], [ "apac_exports", "file", apac.id ],
              [ "oci_queue_exports", "file", queue.id ] ]
    before = cells.map { |cell| raw.call(*cell) }

    stats = call_body(only: %i[regulation_laudo regulation_authorization apac_export oci_queue_export])

    expect(stats).to eq("RegulationLaudo" => 1, "RegulationAuthorization" => 1, "ApacExport" => 1, "OciQueueExport" => 1)
    cells.zip(before).each { |cell, old| expect(raw.call(*cell)).not_to eq(old), "#{cell[0]}.#{cell[1]} não foi re-cifrado" }
    expect([ laudo.reload.clinical_summary, laudo.clinic, auth.reload.ceiling_override_reason, apac.reload.file, queue.reload.file ])
      .to eq([ "Paciente em hemodiálise há dois anos", "03", "Paciente sem alternativa", "APAC 52998224725", "cpf;nome" ])
    expect(auth).to have_attributes(number: "4126200000017", stage: "issued", reserved_cents: 15_000)
  end

  # Módulo 28 (ADR 0046): plano, item e etapa da prótese cancelados só mudam
  # uma vez (triggers), mas aceitam a regravação do motivo sob a marca da
  # re-cifra.
  it "re-cifra os motivos do plano, do item e da etapa da prótese sem esbarrar nos triggers" do
    dental_city!
    unit = create_unit("UBS Sorriso #{SecureRandom.hex(2)}")
    dentist = dentist!(unit)
    consultation = dental_draft_row!(unit: unit, by: dentist, citizen: verified_citizen!(1, full_name: "Ana Paula Ribeiro"))
    plan = DentalTreatmentPlan.create!(patient: consultation.patient, health_unit: unit, status: "open", opened_in_consultation: consultation)
    item = DentalTreatmentPlanItem.create!(dental_treatment_plan: plan, procedure_code: "0307010031", location_kind: "tooth", tooth: 11,
                                           status: "planned", added_in_consultation: consultation)
    item.update!(status: "cancelled", cancelled_in_consultation: consultation, cancel_reason: "Dente extraído antes da restauração")
    plan.update!(status: "cancelled", closed_at: Time.current, closed_by_user: dentist, cancel_reason: "Paciente mudou de cidade")
    order = DentalProsthesisOrder.create!(patient: consultation.patient, health_unit: unit, consultation: consultation, procedure_code: "0701070129",
                                          stage: "impression", laboratory_name: "Laboratório Sorriso", created_by_user: dentist)
    stage = DentalProsthesisStage.create!(dental_prosthesis_order: order, stage: "cancelled", by_user: dentist, reason: "Paciente desistiu da prótese")
    raw = ->(table, column, id) { ApplicationRecord.connection.select_value("SELECT #{column} FROM #{table} WHERE id = #{ApplicationRecord.connection.quote(id)}") }
    cells = [ [ "dental_treatment_plans", "cancel_reason", plan.id ], [ "dental_treatment_plan_items", "cancel_reason", item.id ],
              [ "dental_prosthesis_stages", "reason", stage.id ] ]
    before = cells.map { |cell| raw.call(*cell) }

    stats = call_body(only: %i[dental_treatment_plan dental_treatment_plan_item dental_prosthesis_stage])

    expect(stats).to eq("DentalTreatmentPlan" => 1, "DentalTreatmentPlanItem" => 1, "DentalProsthesisStage" => 1)
    cells.zip(before).each { |cell, old| expect(raw.call(*cell)).not_to eq(old), "#{cell[0]}.#{cell[1]} não foi re-cifrado" }
    expect([ plan.reload.cancel_reason, item.reload.cancel_reason, stage.reload.reason ])
      .to eq([ "Paciente mudou de cidade", "Dente extraído antes da restauração", "Paciente desistiu da prótese" ])
  end

  # Módulo 27 insumos (Task 7; pré-voo A10, A16): a inscrição (guarda da
  # versão), a dispensação e o item dispensado (re-cifra só do cifrado) aceitam
  # a regravação das 7 colunas novas sob a marca da re-cifra, sem subir a versão.
  it "re-cifra a inscrição, quem retira e o motivo da exceção de cota sem esbarrar nos triggers" do
    supplies_city!
    location = unit_location!
    keeper = pharmacy_admin!
    strip = supply_item!(group: "glucose_strip")
    lot = supply_lot!(location, item: strip)
    report = { "professional_name" => "Dra. Beltrana", "council" => "CRM", "council_state" => "PR", "council_number" => "12345",
               "issued_on" => Time.zone.today.iso8601 }
    enrollment = supply_enrollment!(patient: registry_patient!, program: "diabetes", quotas: [], origin: "external_report", external_report: report,
                                    cid10: "E119", override_reason: "Hipoglicemias noturnas frequentes")
    enrollment.update!(status: "closed", version: 2)
    dispensation = Dispensation.create!(stock_location: location, patient: enrollment.patient, supply_enrollment: enrollment, dispensed_by_user: keeper,
                                        dispensed_by_role: "pharmacist", dispensed_at: Time.current, collector_name: "Rita Ribeiro",
                                        collector_document: "12.345.678-9")
    line = DispensationItem.create!(dispensation: dispensation, stock_lot: lot, supply_catalog_item_id: strip.id, supply_group: "glucose_strip",
                                    quantity: 10, quota_override_reason: "Viagem de 60 dias", override_by_user: keeper)
    raw = ->(table, column, id) { ApplicationRecord.connection.select_value("SELECT #{column} FROM #{table} WHERE id = #{ApplicationRecord.connection.quote(id)}") }
    cells = [ [ "supply_enrollments", "cid10", enrollment.id ], [ "supply_enrollments", "profile", enrollment.id ],
              [ "supply_enrollments", "override_reason", enrollment.id ], [ "supply_enrollments", "external_report", enrollment.id ],
              [ "dispensations", "collector_name", dispensation.id ], [ "dispensations", "collector_document", dispensation.id ],
              [ "dispensation_items", "quota_override_reason", line.id ] ]
    before = cells.map { |cell| raw.call(*cell) }

    stats = call_body(only: %i[supply_enrollment dispensation dispensation_item])

    expect(stats).to eq("SupplyEnrollment" => 1, "Dispensation" => 1, "DispensationItem" => 1)
    cells.zip(before).each { |cell, old| expect(raw.call(*cell)).not_to eq(old), "#{cell[0]}.#{cell[1]} não foi re-cifrado" }
    enrollment.reload
    expect([ enrollment.cid10, enrollment.profile, enrollment.override_reason, enrollment.external_report, enrollment.version ])
      .to eq([ "E119", SuppliesHelpers::SUPPLY_PROFILES["diabetes"], "Hipoglicemias noturnas frequentes", report, 2 ])
    expect([ dispensation.reload.collector_name, dispensation.collector_document, line.reload.quota_override_reason ])
      .to eq([ "Rita Ribeiro", "12.345.678-9", "Viagem de 60 dias" ])
  end

  # Módulo 27 insumos (Task 14): o boletim de ocorrência da perda do aparelho.
  # O empréstimo perdido não muda mais (trigger), mas aceita a regravação do
  # boletim sob a marca da re-cifra, sem subir a versão.
  it "re-cifra o boletim do aparelho perdido sem esbarrar no trigger do comodato" do
    supplies_city!
    loan = device_loan!(patient: registry_patient!, health_unit: create_unit("UBS Comodato Re-cifra"))
    loan.update!(status: "lost", police_report_number: "BO-2026/0042", returned_at: Time.current, closed_health_unit: loan.health_unit, version: 2)
    active = device_loan!(patient: registry_patient!, health_unit: loan.health_unit)
    raw = ->(id) { ApplicationRecord.connection.select_value("SELECT police_report_number FROM device_loans WHERE id = #{ApplicationRecord.connection.quote(id)}") }
    before = raw.call(loan.id)

    stats = call_body(only: %i[device_loan])

    expect(stats).to eq("DeviceLoan" => 1)
    expect(raw.call(loan.id)).not_to eq(before)
    expect(loan.reload).to have_attributes(police_report_number: "BO-2026/0042", status: "lost", version: 2)
    expect(active.reload.police_report_number).to be_nil
  end

  # Módulo 24a (ADR 0042): versões só acréscimo e cadastro saído congelado
  # (triggers) aceitam a regravação do texto cifrado sob a marca da re-cifra;
  # o paciente sem CPF re-cifra a justificativa e o CNS.
  it "re-cifra o cadastro territorial (versões, cadastro saído, família e paciente sem CPF) sem esbarrar nos triggers" do
    registry_city!
    household = registry_household!
    registration = registry_registration!(household: household)
    registration.update_columns(exit_reason: "death", exited_on: Time.zone.today, death_on: Time.zone.today, death_certificate: "123456789")
    family = Family.create!(household: household, responsible_patient: registration.patient, income_band: "2", living_since: "2020-03")
    patient = Patient.create!(full_name: "Ana Clara Souza", no_cpf_reason: "3", cns: valid_cns(7))
    raw = ->(table, column, id) { ApplicationRecord.connection.select_value("SELECT #{column} FROM #{table} WHERE id = #{ApplicationRecord.connection.quote(id)}") }
    cells = [ [ "household_versions", "address", household.versions.first.id ], [ "families", "income_band", family.id ],
              [ "individual_registrations", "death_certificate", registration.id ],
              [ "individual_registration_versions", "health_conditions", registration.versions.first.id ],
              [ "patients", "no_cpf_reason", patient.id ] ]
    before = cells.map { |cell| raw.call(*cell) }

    expect { call_body(only: %i[household_version family individual_registration individual_registration_version patient]) }.not_to raise_error

    cells.zip(before).each { |cell, old| expect(raw.call(*cell)).not_to eq(old), "#{cell[0]}.#{cell[1]} não foi re-cifrado" }
    expect([ registration.reload.death_certificate, family.reload.living_since, patient.reload.no_cpf_reason, Patient.find_by(cns: valid_cns(7)) ])
      .to eq([ "123456789", "2020-03", "3", patient ])
    expect(registration.versions.first.health_conditions).to include("status_tem_diabetes" => true)
  end

  # Módulo 16: a fila LEDI guarda o payload cifrado com a chave da cidade
  # (CITY_KEYED_TARGETS); a rotação tem de cobri-la, e linhas aceitas (payload
  # nulo, por CHECK) não podem quebrar o job.
  it "re-cifra o payload da fila LEDI pendente e ignora a aceita (payload nulo)" do
    mk = lambda do |status, **attrs|
      LediOutboxEntry.create!(uuid: "1234567-#{SecureRandom.uuid}", ficha_type: "procedimento", competence: "202610",
                              ledi_version: "8.7.0", source_type: "Attendance", source_id: SecureRandom.uuid,
                              next_attempt_at: Time.current, status: status, **attrs)
    end
    pending = mk.call("pending", bytes: "ficha-binaria".b)
    accepted = mk.call("accepted", accepted_at: Time.current)
    raw = ->(e) { LediOutboxEntry.connection.select_value(LediOutboxEntry.sanitize_sql([ "SELECT payload FROM ledi_outbox WHERE id = ?", e.id ])) }
    raw_before = raw.call(pending)

    stats = nil
    expect { stats = call_body(only: [ :ledi_outbox_entry ]) }.not_to raise_error

    expect(stats).to eq("LediOutboxEntry" => 1)
    expect(raw.call(pending)).not_to eq(raw_before)
    expect(pending.reload.bytes).to eq("ficha-binaria".b)
    expect(accepted.reload.payload).to be_nil
  end

  it "conta apenas as linhas do target selecionado via :only (não prova re-encriptação)" do
    User.create!(email_address: "scoped@example.org", password: "secret123", otp_secret: "X")

    stats = call_body(only: [:user])
    expect(stats.keys).to eq(["User"])
    expect(stats["User"]).to be >= 1
  end

  # A3: User tem DOIS targets em CITY_KEYED_TARGETS (otp_secret,
  # otp_pending_secret), e record.encrypt re-cifra TODOS os atributos
  # encriptados do registro de uma vez (não só o target da vez). Sem
  # deduplicar por modelo, uma linha com os dois atributos presentes era
  # varrida (e contada) duas vezes — uma por target, não uma por linha.
  it "conta uma linha com dois atributos cifrados (otp_secret e otp_pending_secret) uma vez só, não duas" do
    User.create!(email_address: "double-#{SecureRandom.hex(3)}@example.org", password: "secret123",
                 otp_secret: "ATIVO", otp_pending_secret: "PENDENTE")

    stats = call_body(only: [:user])

    expect(stats["User"]).to eq(1)
  end

  # R41: `record[attr] = record[attr]` never dirtied an encrypted attribute, so
  # save! issued no UPDATE and a rotation re-encrypted nothing. The job now calls
  # record.encrypt, which rewrites the ciphertext under the current primary key.
  it "re-encrypts under the new primary key after a rotation" do
    old_only  = ActiveRecord::Encryption::DerivedSecretKeyProvider.new(["r41-old-key"])
    old_and_new = ActiveRecord::Encryption::DerivedSecretKeyProvider.new(["r41-old-key", "r41-new-key"])
    new_only  = ActiveRecord::Encryption::DerivedSecretKeyProvider.new(["r41-new-key"])

    user = ActiveRecord::Encryption.with_encryption_context(key_provider: old_only) do
      User.create!(email_address: "rot@example.org", password: "secret123", otp_secret: "S3CR3T-BEFORE")
    end

    raw_before = User.connection.select_value(
      User.sanitize_sql(["SELECT otp_secret FROM users WHERE id = ?", user.id])
    )

    # Rotation in progress: the job must be able to READ under the old key
    # (still in the list) and WRITE under the new one (last = primary).
    ActiveRecord::Encryption.with_encryption_context(key_provider: old_and_new) do
      call_body(only: [:user])
    end

    raw_after = User.connection.select_value(
      User.sanitize_sql(["SELECT otp_secret FROM users WHERE id = ?", user.id])
    )
    expect(raw_after).not_to eq(raw_before)

    decrypted = ActiveRecord::Encryption.with_encryption_context(key_provider: new_only) do
      User.find(user.id).otp_secret
    end
    expect(decrypted).to eq("S3CR3T-BEFORE")
  end

  # Per-city effect (R41 follow-up): EachCityJob must re-encrypt in EACH active
  # city's own database. city_a/city_b are random-slug Cities — separate
  # sessions (see spec/support/city_test_databases.rb) — so every read goes
  # through that city's own CityConnection.with.
  #
  # Plano 7 (Task 3) retired the "old key / new key via with_encryption_context"
  # setup this block used to simulate a rotation in progress:
  # CityConnection.with now derives key_provider from the city's OWN material,
  # and that context is pushed by EachCityJob's own `CityConnection.with(city)`
  # call INSIDE `perform` — more nested than anything the example wraps around
  # `described_class.new.perform`, so an outer `with_encryption_context`
  # override no longer reaches User#otp_secret; the job's own city context
  # always wins. There is also no way left to hand the job two simultaneous
  # keys for a city (CityEncryption derives exactly one key from the city's
  # current material — simulating an in-progress per-city rotation is
  # CityRekey's job, Task 4, which re-encrypts by switching context between
  # two full passes, not by holding two keys live at once).
  #
  # What these two examples actually assert — EACH active city gets
  # re-encrypted, an inactive one does not — never needed a real key change:
  # `record.encrypt` (ADR/R41) always writes a fresh ciphertext because the
  # cipher's IV is random on every call, even under the SAME key (see the
  # file-level comment above). So a plain create, under the city's real
  # current context, already gives a before/after ciphertext diff to assert on.
  describe "per city (EachCityJob)" do
    def create_user(city, email)
      CityConnection.with(city) do
        User.create!(email_address: email, password: "secret123", otp_secret: "S3CR3T-#{email}")
      end
    end

    def raw_otp_secret(city, user)
      CityConnection.with(city) do
        User.connection.select_value(User.sanitize_sql(["SELECT otp_secret FROM users WHERE id = ?", user.id]))
      end
    end

    def decrypted_otp_secret(city, user)
      CityConnection.with(city) { User.find(user.id).otp_secret }
    end

    it "re-encrypts in the database of EVERY active city" do
      city_b = create(:city, database_url: city_database_url(TEST_CITY_B_DATABASE), status: "active")
      user_a = create_user(city_a, "a@example.org")
      user_b = create_user(city_b, "b@example.org")
      raw_a_before = raw_otp_secret(city_a, user_a)
      raw_b_before = raw_otp_secret(city_b, user_b)

      described_class.new.perform(only: [:user])

      expect(raw_otp_secret(city_a, user_a)).not_to eq(raw_a_before)
      expect(raw_otp_secret(city_b, user_b)).not_to eq(raw_b_before)
      expect(decrypted_otp_secret(city_a, user_a)).to eq("S3CR3T-a@example.org")
      expect(decrypted_otp_secret(city_b, user_b)).to eq("S3CR3T-b@example.org")
    end

    it "does not touch the database of a city that is not active" do
      suspended = create(:city, database_url: city_database_url(TEST_CITY_B_DATABASE), status: "suspended")
      user_a = create_user(city_a, "a@example.org")
      user_s = create_user(suspended, "s@example.org")
      raw_a_before = raw_otp_secret(city_a, user_a)
      raw_s_before = raw_otp_secret(suspended, user_s)

      described_class.new.perform(only: [:user])

      expect(raw_otp_secret(city_a, user_a)).not_to eq(raw_a_before)
      expect(raw_otp_secret(suspended, user_s)).to eq(raw_s_before)
    end
  end
end
