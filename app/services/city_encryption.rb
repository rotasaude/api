# Material de cifra de uma cidade (Plano 7, spec §6).
#
# A chave efetiva é DERIVADA de (chave da plataforma + cities.encryption_key):
# não há cofre novo, o segredo raiz continua sendo o da plataforma. O que a
# derivação compra é separação entre cidades; o que ela não compra é isolamento
# contra quem tem a chave da plataforma.
#
# Dois provedores, porque o Rails trata os casos de formas diferentes:
#   - não-determinístico: entra por contexto (CityConnection.with);
#   - determinístico: o Scheme resolve `DeterministicKeyProvider` direto de
#     config.deterministic_key e NUNCA olha o contexto — só o `key_provider:`
#     passado no `encrypts` vence isso (ver CityDeterministicKeyProvider).
module CityEncryption
  class MissingKey < StandardError; end

  # Os atributos cifrados que moram no banco DA CIDADE e usam material
  # DERIVADO por cidade (via key_provider: CityDeterministicKeyProvider.new ou
  # a ausência de key_provider:, que cai no contexto de CityConnection.with) —
  # não os de plataforma, que ficam fixos em PlatformKeyProvider
  # (City#database_url, City#encryption_key, CityChannel#access_token,
  # Operator#otp_secret) e por isso nunca entram aqui.
  #
  # `spec/architecture/city_encrypted_attributes_guard_spec.rb` prova que esta
  # lista é EXAUSTIVA: todo `encrypts` de um modelo de cidade (ApplicationRecord)
  # precisa ter uma entrada aqui, ou a spec falha (achado real, Task 1 do
  # autenticador pendente: User#otp_pending_secret ganhou `encrypts` sem entrar
  # nesta lista — city:rotate_key/ReencryptionJob iam pular o atributo em
  # silêncio).
  #
  # Fonte única (fix F6, rodada final de revisão): CityRekey::TARGETS
  # (migração/rotação, app/commands/city_rekey.rb) e ReencryptionJob::TARGETS
  # (re-cifra sob a chave atual, app/jobs/reencryption_job.rb) apontavam para
  # duas cópias literais desta mesma lista, mantidas em sincronia à mão. Os
  # dois agora apontam para ISTO, para que um `encrypts` novo não possa entrar
  # num registro e ficar esquecido no outro.
  CITY_KEYED_TARGETS = [
    [ User,           :otp_secret ],
    [ User,           :otp_pending_secret ],
    [ Conversation,   :phone ],
    [ InboundMessage, :raw ],
    [ InboundMessage, :from ],
    [ OutboundMessage, :to ],
    [ Consent,        :evidence ],
    [ Author,         :token ],
    [ Citizen,        :cpf ],
    [ Citizen,        :phone ],
    [ Citizen,        :birth_date ],
    [ Citizen,        :sex ],
    [ Citizen,        :gender_identity ],
    [ CitizenErasureRequest, :cpf ],
    [ CitizenSession, :phone ],
    [ OtpChallenge,   :phone ],
    [ Professional,   :cns ],
    [ Professional,   :cpf ],
    [ Citizen,        :cns ],
    [ Citizen,        :cadsus_pending_cns ],
    [ IntegrationCredential, :secret ],
    [ Professional,   :phone ],
    [ Professional,   :contact_email ],
    [ Professional,   :prescriber_address ],
    [ LediOutboxEntry, :payload ],
    # ADR 0031: nome no par e o paciente.
    [ Citizen,        :full_name ],
    [ Citizen,        :social_name ],
    [ Citizen,        :mother_name ],
    [ Patient,        :cpf ],
    [ Patient,        :full_name ],
    [ Patient,        :social_name ],
    [ Patient,        :mother_name ],
    [ Patient,        :birth_date ],
    [ Patient,        :sex ],
    # ADR 0031: texto clínico (imutável; a re-cifra passa pela marca abaixo).
    [ Consultation,   :subjective ],
    [ Consultation,   :objective ],
    [ Consultation,   :assessment ],
    [ Consultation,   :plan ],
    [ ConsultationAddendum, :text ],
    [ ClinicalRecordOpening, :reason_note ],
    # Card api#51: motivo do descarte/designação do rascunho órfão.
    [ ConsultationDraftAction, :reason ],
    # ADR 0032: assinatura digital.
    [ SignerCertificate, :subject_cpf ],
    [ SignerCertificate, :certificate_der ],
    [ SignatureSession, :access_token ],
    [ SignatureOauthState, :code_verifier ],
    [ SignatureRequest, :return_note ],
    [ Signature, :canonical_json ],
    [ Signature, :cades ],
    [ Signature, :signed_pdf ],
    [ Signature, :validation_material ],
    [ Signature, :signer_cpf ],
    # ADR 0033: documentos clínicos e lista de medicamentos.
    [ ClinicalDocument, :content ],
    [ ClinicalDocument, :cancel_reason ],
    [ PrescriptionItem, :free_text ],
    [ PrescriptionItem, :printed_description ],
    [ PrescriptionItem, :dosage_instructions ],
    [ PatientMedication, :free_text ],
    [ PatientMedication, :label ],
    [ PatientMedication, :dosage_summary ],
    [ PatientMedicationEvent, :dosage_summary ],
    # ADR 0035: chave HMAC dos "sistemas externos" do PEC.
    [ PecSetting, :hmac_key ],
    # ADR 0036: rastreamento do exame.
    [ ExamOrder,      :requester_name ],
    [ ExamOrder,      :requester_cns ],
    [ ExamOrderEvent, :reason ],
    [ ExamResult,     :values ],
    [ ExamFile,       :data ],
    # ADR 0037: laboratório municipal.
    [ LabRequisition, :mother_name ],
    [ LabRequisition, :clinical_info ],
    [ LabRequisition, :delivered_to ],
    [ LabResult, :value ],
    [ LabHl7Receipt, :raw ],
    [ LabReport, :content ],
    [ LabReport, :rectification_reason ],
    [ LabReport, :rectification_contacts ],
    [ LabCriticalNotice, :notified_person ],
    [ LabQcException, :justification ],
    [ LabQcReviewItem, :note ],
    # ADR 0039: faturamento e dados do paciente para o BPA-I.
    [ PerformedProcedure, :cancel_reason ],
    [ BillingPeriod, :reopened_reason ],
    [ BillingExport, :file ],
    [ Patient, :race_color ], [ Patient, :ethnicity ], [ Patient, :address_zip ], [ Patient, :address_street ],
    [ Patient, :address_number ], [ Patient, :address_complement ], [ Patient, :address_district ],
    # ADR 0040: DUM, notas e motivos das linhas de cuidado; condição declarada.
    [ CareLineEnrollment, :anchor_date ],
    [ CareLineEnrollment, :ended_note ],
    [ CareLineSuggestion, :dismiss_reason ],
    [ CareOutreachContact, :note ],
    [ CitizenDeclaredCondition, :condition ],
    # ADR 0042: cadastro territorial (paciente sem CPF, CNS, chave de
    # duplicados; versões de domicílio e de cadastro; família; recusa e DO).
    [ Patient, :no_cpf_reason ], [ Patient, :cns ], [ Patient, :match_key ],
    [ HouseholdVersion, :address ], [ HouseholdVersion, :living_conditions ], [ HouseholdVersion, :contact_phone ],
    [ HouseholdVersion, :refused ], [ HouseholdVersion, :families_snapshot ],
    [ Family, :income_band ], [ Family, :living_since ],
    [ IndividualRegistration, :refused ], [ IndividualRegistration, :death_certificate ],
    [ IndividualRegistrationVersion, :identity ], [ IndividualRegistrationVersion, :identification ],
    [ IndividualRegistrationVersion, :sociodemographic ], [ IndividualRegistrationVersion, :health_conditions ],
    [ IndividualRegistrationVersion, :street_situation ], [ IndividualRegistrationVersion, :refused ],
    [ IndividualRegistrationVersion, :death_certificate ],
    # ADR 0043: ficha da notificação compulsória e motivo do andamento.
    [ DiseaseNotification, :form ],
    [ DiseaseNotificationEvent, :reason ],
    # ADR 0044: diagnóstico, justificativa, motivos e observação da regulação.
    [ RegulationRequest, :cid10 ], [ RegulationRequest, :ciap2 ], [ RegulationRequest, :justification ],
    [ RegulationRequest, :color_reason ], [ RegulationRequest, :schedule_notes ],
    [ RegulationRequestEvent, :reason ],
    [ RegulationAuthorization, :skip_reason ],
    # ADR 0045: motivos de estoque, número da notificação retida e posologia
    # da receita externa.
    [ StockMovement, :reason ], [ StockTransferItem, :difference_reason ],
    [ StockAdjustment, :reason ], [ StockAdjustment, :decision_reason ],
    # Módulo 27b: motivo da saída externa do estoque, o corpo enviado à
    # BNAFAR (apagado em 30 dias) e a planilha do saldo inicial (apagada ao
    # aplicar ou descartar).
    [ StockExternalExit, :reason ], [ BnafarRecord, :payload ], [ OpeningImport, :file_data ],
    [ ExternalPrescription, :notification_number ], [ ExternalPrescriptionItem, :dosage_instructions ],
    [ Dispensation, :notification_number ],
    # ADR 0046: motivos de cancelamento do plano, do item e da prótese.
    [ DentalTreatmentPlan, :cancel_reason ], [ DentalTreatmentPlanItem, :cancel_reason ],
    [ DentalProsthesisStage, :reason ],
    # ADR 0047: lote, fabricante e local da transcrição, justificativa do aviso
    # e motivo do cancelamento da dose; o Bundle da fila RNDS; o motivo do
    # descarte do frasco; o motivo da conduta da excursão de temperatura.
    [ Immunization, :lot_number_text ], [ Immunization, :manufacturer_text ], [ Immunization, :place_text ],
    [ Immunization, :override_reason ], [ Immunization, :cancel_reason ],
    [ RndsOutboxEntry, :payload ],
    [ VialOpening, :close_reason ], [ StockLotBlock, :decision_reason ],
    # ADR 0048: CNH do motorista; prestador, endereço e acompanhante da série e
    # do passageiro; motivos (suspensão, cancelamento, exceção, retirada,
    # correção, andamento do TFD); o laudo do TFD e o nome do comprovante.
    [ TransportDriver, :license_number ],
    [ TransportSeries, :provider_name ], [ TransportSeries, :address ], [ TransportSeries, :companion_name ],
    [ TransportSeries, :companion_document ], [ TransportSeries, :companion_reason ], [ TransportSeries, :suspend_reason ],
    [ TransportTrip, :cancel_reason ],
    [ TransportTripPassenger, :provider_name ], [ TransportTripPassenger, :address ], [ TransportTripPassenger, :companion_name ],
    [ TransportTripPassenger, :companion_document ], [ TransportTripPassenger, :companion_reason ],
    [ TransportTripPassenger, :exception_note ], [ TransportTripPassenger, :remove_reason ],
    [ TransportAttendanceCorrection, :reason ],
    [ TfdCase, :report ], [ TfdCaseEvent, :reason ], [ TfdAccountability, :filename ],
    # ADR 0049: CAPS — motivo do encaminhamento, registro do acolhimento, CID,
    # CIDs secundários e substâncias da matrícula, necessidades e objetivos do
    # PTS, evolução e motivo do cancelamento da ação, nome do familiar, a foto
    # da RAAS do mês, o motivo da reabertura, o arquivo da remessa, o tema e os
    # casos do matriciamento e os motivos da permanência no leito.
    [ PsychosocialReferral, :reason ], [ PsychosocialReception, :notes ],
    [ PsychosocialEnrollment, :cid_main ], [ PsychosocialEnrollment, :cid_secondary ], [ PsychosocialEnrollment, :substances ],
    [ PsychosocialCarePlan, :needs ], [ PsychosocialCarePlan, :goals ],
    [ PsychosocialAction, :notes ], [ PsychosocialAction, :cancel_reason ], [ PsychosocialActionParticipant, :family_name ],
    [ PsychosocialMonthlyRecord, :snapshot ], [ PsychosocialMonthClosure, :reopen_reason ], [ PsychosocialRaasExport, :file_data ],
    [ PsychosocialMatrixSupport, :topic ], [ PsychosocialMatrixCase, :shared_text ],
    [ PsychosocialNightStay, :end_reason ], [ PsychosocialNightStay, :reassessment_reason ],
    # ADR 0050 (módulo 32a): a descrição do paciente não identificado; a
    # queixa, os sinais, o critério e a justificativa da classificação; o
    # destino, o pedido de vaga e os motivos (retorno, registro por engano) do desfecho.
    [ Patient, :unidentified_description ],
    [ UrgencyClassification, :complaint ], [ UrgencyClassification, :vital_signs ], [ UrgencyClassification, :criterion ],
    [ UrgencyClassification, :justification ],
    [ UrgencyOutcome, :destination ], [ UrgencyOutcome, :vacancy_request ], [ UrgencyOutcome, :return_reason ],
    [ UrgencyOutcome, :error_reason ],
    # Módulo 32b: o motivo da suspensão da prescrição, as instruções do item e o
    # motivo da checagem não feita ou recusada.
    [ UrgencyPrescription, :suspension_reason ], [ UrgencyPrescriptionItem, :instructions ], [ UrgencyAdministration, :reason ],
    # Módulo 32b: a nota da conciliação da falta de estoque.
    [ UrgencyStockShortfall, :reconciliation_note ],
    # ADR 0051 (módulo 33): nome, contato, CPF e telefone (§16 Q57) de quem se
    # manifestou, o texto e o motivo da prorrogação da manifestação; o texto da
    # linha do tempo; o extrato, o motivo da prorrogação e a resposta do
    # encaminhamento; a justificativa do acesso à identidade; o nome do anexo;
    # o motivo e a decisão do pedido de reabertura.
    [ OmbudsmanManifestation, :manifestant_name ], [ OmbudsmanManifestation, :manifestant_contact ],
    [ OmbudsmanManifestation, :manifestant_cpf ], [ OmbudsmanManifestation, :manifestant_phone ],
    [ OmbudsmanManifestation, :body ], [ OmbudsmanManifestation, :extension_reason ],
    [ OmbudsmanEvent, :text ],
    [ OmbudsmanForwarding, :extract ], [ OmbudsmanForwarding, :extension_reason ], [ OmbudsmanForwarding, :reply ],
    [ OmbudsmanIdentityAccess, :justification ],
    [ OmbudsmanAttachment, :filename ],
    [ OmbudsmanReopenRequest, :reason ], [ OmbudsmanReopenRequest, :decision_text ],
    # ADR 0052 (módulo 24b): motivos, medidas, observação e motivo da retirada da visita.
    [ HomeVisit, :reasons ], [ HomeVisit, :measurements ], [ HomeVisit, :note ], [ HomeVisit, :withdrawal_reason ],
    # ADR 0053 (módulo 24c): coordenada do domicílio e da visita.
    [ HouseholdVersion, :location ], [ HomeVisit, :location ],
    # ADR 0052 (módulo 24b): temas, públicos, práticas, procedimento e motivo do engano da
    # atividade coletiva; avaliação, medidas e tabagismo do participante.
    [ CollectiveActivity, :meeting_topics ], [ CollectiveActivity, :target_audience ],
    [ CollectiveActivity, :health_topics ], [ CollectiveActivity, :health_practices ],
    [ CollectiveActivity, :procedure_code ], [ CollectiveActivity, :mistaken_reason ],
    [ CollectiveActivityParticipant, :altered_evaluation ], [ CollectiveActivityParticipant, :measurements ],
    [ CollectiveActivityParticipant, :smoking ],
    # ADR 0054 (módulo 35a): a nota de correção do resultado da amostra e a
    # nota da conciliação da falta de estoque do boletim.
    [ VectorSample, :result_note ], [ VectorStockShortfall, :reconciliation_note ],
    # A nota de correção da contagem de ovos, a nota de fechamento da tarefa e
    # o motivo do descarte do bloqueio de transmissão.
    [ OvitrapReading, :count_note ], [ VectorTask, :closed_note ], [ TransmissionBlock, :dismissed_reason ],
    # ADR 0054 (módulo 35b): o microchip do animal (determinístico) e o
    # endereço da ocorrência da demanda de zoonoses.
    [ Animal, :microchip ], [ OmbudsmanManifestation, :place_address ],
    # A nota do evento adverso e o motivo da anulação da dose antirrábica.
    [ RabiesVaccination, :adverse_note ], [ RabiesVaccination, :cancel_reason ],
    # A nota da inspeção da demanda, a do desfecho da observação, a do
    # desfecho do cão reagente e o motivo da eutanásia.
    [ ZoonosesDemand, :inspection_note ], [ BiteObservation, :outcome_note ],
    [ LeishDogOutcome, :note ], [ Euthanasia, :reason_note ],
    # Módulo 26c: o Bundle RIRA enviado à RNDS (apagado em 30 dias, Q17).
    [ RegulationRndsDelivery, :payload ],
    # Módulo 27 insumos (contrato §9): o CID, o perfil, o motivo da exceção e
    # o laudo externo da inscrição; quem retira; o motivo da exceção de cota
    # do item dispensado.
    [ SupplyEnrollment, :cid10 ], [ SupplyEnrollment, :profile ], [ SupplyEnrollment, :override_reason ],
    [ SupplyEnrollment, :external_report ],
    [ Dispensation, :collector_name ], [ Dispensation, :collector_document ], [ DispensationItem, :quota_override_reason ],
    # Módulo 27 insumos (Task 14): o boletim de ocorrência da perda do aparelho em comodato.
    [ DeviceLoan, :police_report_number ],
    # Módulo 27 insumos (Task 16): a planilha dos pacientes atuais (apagada no apply ou no discard).
    [ SupplyEnrollmentImport, :file_data ],
    # Módulo 26b (contrato §11): o laudo inteiro, o motivo de passar do teto e
    # as remessas (APAC e fila nominal da OCI).
    [ RegulationLaudo, :clinical_summary ], [ RegulationLaudo, :cid_principal ], [ RegulationLaudo, :cid_secondary ],
    [ RegulationLaudo, :findings ], [ RegulationLaudo, :character ], [ RegulationLaudo, :clinic ],
    [ RegulationAuthorization, :ceiling_override_reason ],
    [ ApacExport, :file ], [ OciQueueExport, :file ]
  ].freeze

  module_function

  # ADR 0031 (Desvio 4): consulta finalizada, adendo, abertura e o cpf do
  # paciente são imutáveis no banco; a única escrita aceita é regravar as
  # colunas cifradas sob esta marca. Usado por ReencryptionJob e CityRekey.
  #
  # Savepoint próprio (requires_new): na falha, o ROLLBACK TO SAVEPOINT desfaz
  # o SET LOCAL. No sucesso, não: SET LOCAL sobrevive ao RELEASE SAVEPOINT até
  # o fim da transação EXTERNA — por isso a marca volta a 'off' na mão. Só no
  # sucesso (inclusive `return`/`break` do bloco): depois de um erro de SQL a
  # transação está abortada, e o SET levantaria por cima do erro real. Flag
  # local, não `$!`: dentro de um `rescue` do chamador `$!` já vem preenchido.
  def allowing_reencryption
    connection = ApplicationRecord.connection
    ApplicationRecord.transaction(requires_new: true) do
      connection.execute("SET LOCAL rota.reencrypting = 'on'")
      failed = false
      begin
        yield
      rescue Exception # qualquer saída por erro (só marca e relança)
        failed = true
        raise
      ensure
        connection.execute("SET LOCAL rota.reencrypting = 'off'") unless failed
      end
    end
  end

  def context_properties(city)
    { key_provider: key_provider(city) }
  end

  def key_provider(city)
    ActiveRecord::Encryption::DerivedSecretKeyProvider.new([ secret_for(city, platform_primary_key) ])
  end

  def deterministic_key_provider(city)
    ActiveRecord::Encryption::DeterministicKeyProvider.new(secret_for(city, platform_deterministic_key))
  end

  # A chave determinística GLOBAL, sem derivar com material de cidade nenhuma
  # — a mesma que `Scheme#deterministic_key_provider` monta por baixo dos panos
  # quando um `encrypts ..., deterministic: true` não tem `key_provider:` (ver
  # Conversation#phone/Author#token ANTES deste plano). Existe para o rekey de
  # migração (CityRekey, source: :platform, Plano 7 fix round 2): dado
  # pré-migração foi cifrado com ISTO, não com nenhuma chave derivada por
  # cidade.
  def platform_deterministic_key_provider
    ActiveRecord::Encryption::DeterministicKeyProvider.new(platform_deterministic_key)
  end

  # Chave HMAC do token de relatório, por cidade (Plano 8, spec §6). Derivada da
  # chave global de assinatura + material da cidade: a custódia é a mesma da
  # chave de cifra, e um dump de A não permite forjar token de B.
  def report_signing_key(city)
    material = city.respond_to?(:encryption_key) ? city.encryption_key.to_s : ""
    raise MissingKey, "cidade sem encryption_key: não há chave a derivar" if material.blank?

    OpenSSL::HMAC.digest("sha256", legacy_report_signing_key, "report-signing:#{material}")
  end

  # `fetch` de propósito (nunca `[]`): assinatura com chave nil é assinatura que
  # confere contra qualquer coisa. Mas o KeyError cru escapava de todo `rescue
  # MissingKey` rio acima — e como report_signing_key/1 passa por aqui, isso
  # valia para TODA assinatura por cidade, não só pela legada. O chamador que
  # mais sofria era city:rotate_key, cujo ramo de re-sign roda depois de os
  # dados já terem sido reescritos: ali o operador precisa da instrução de
  # recuperação, não de um backtrace.
  def legacy_report_signing_key
    Rails.application.credentials.fetch(:report_signing_key)
  rescue KeyError
    raise MissingKey, "credencial :report_signing_key ausente — não há chave de assinatura de relatório a derivar"
  end

  def secret_for(city, platform_secret)
    material = city.respond_to?(:encryption_key) ? city.encryption_key.to_s : ""
    raise MissingKey, "cidade sem encryption_key: não há chave a derivar" if material.blank?
    raise MissingKey, "chave de plataforma ausente" if platform_secret.to_s.blank?

    "#{platform_secret}:#{material}"
  end

  def platform_primary_key = Rails.application.config.active_record.encryption.primary_key
  def platform_deterministic_key = Rails.application.config.active_record.encryption.deterministic_key

  private_class_method :secret_for, :platform_primary_key, :platform_deterministic_key
end
