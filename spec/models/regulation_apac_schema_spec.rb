require "rails_helper"
require Rails.root.join("db/city_migrate/20261130900001_add_regulation_apac.rb").to_s
require Rails.root.join("db/city_migrate/20261201900002_add_apac_export_links.rb").to_s
require Rails.root.join("db/city_migrate/20261201900003_guard_performed_requested_procedures.rb").to_s

# Módulo 26b (plano do api, Task 3; contrato §3–§8; Q7–Q10, Q16, Q17; pré-voo
# B1, B2, B6, B7, A-c10, A-c11, A-n3): o banco da regulação por laudo. Os
# CHECKs seguram o formato e os catálogos; os triggers (db/city_triggers.sql,
# bloco "Módulo 26b") seguram o que o código não pode quebrar.
RSpec.describe "Esquema da regulação por laudo (módulo 26b)", type: :model do
  # let!: nunca nasce dentro do savepoint de um `refused` (seria desfeita e ficaria memoizada).
  let!(:city) { regulation_city! }
  let!(:unit) { HealthUnit.create!(name: "UBS Laudo #{SecureRandom.hex(2)}", kind: "ubs") }
  let!(:doctor) { doctor!(unit) }
  let!(:consultation) { started_consultation!(unit: unit, doctor: doctor, citizen: verified_citizen!(7)) }
  let!(:regulator) { care_regulator! }
  let!(:admin) { regulation_admin! }
  let!(:provider) { external_provider! }

  def request_row(kind: "apac", status: "pending", **over)
    attrs = { patient: consultation.patient, consultation: consultation, requester_user: doctor, requester_cbo: "225125",
              requester_unit: unit, target_type: "procedure", target_code: "0305010107", target_name: "HEMODIÁLISE",
              cid10: "N180", justification: "Doença renal crônica em estágio 5", suggested_color: "yellow", status: status,
              authorization_kind: kind }
    attrs.merge!(requested_at: Time.current, due_on: Date.current + 30) unless status == "draft"
    RegulationRequest.create!(attrs.merge(over))
  end

  def laudo!(request, **over)
    RegulationLaudo.create!({ regulation_request: request, clinical_summary: "Paciente em hemodiálise há dois anos, sem acesso definitivo",
                              cid_principal: "N180", cid_secondary: "I10", findings: "Creatinina 8,2 mg/dL", character: "elective",
                              clinic: "03" }.merge(over))
  end

  def procedure!(request, **over)
    RegulationRequestedProcedure.create!({ regulation_request: request, sigtap_code: "0305010107", role: "principal", quantity: 1 }.merge(over))
  end

  def authorization!(request: request_row, **over)
    offer = offer!(provider: external_provider!, target_type: "procedure", target_code: request.target_code)
    RegulationAuthorization.create!({ regulation_request: request, care_offer: offer, month: offer.month, authorized_by_user: regulator,
                                      authorization_kind: request.authorization_kind }.merge(over))
  end

  def range!(**over)
    AuthorizationNumberRange.create!({ kind: "apac", fifth_digit: "2", year: 2026, first_number: 1, last_number: 100, next_number: 1,
                                       created_by_user: admin }.merge(over))
  end

  def fpo_line!(**over)
    FpoLine.create!({ competence: "202612", care_provider: provider, level: "procedure", code: "0305010107", financing: "mac",
                      quantity: 10, amount_cents: 100_000, created_by_user: admin, updated_by_user: admin }.merge(over))
  end

  def reservation!(line, authorization, **over)
    FpoReservation.create!({ fpo_line: line, regulation_authorization: authorization, competence: line.competence, cents: 15_000,
                             quantity: 1 }.merge(over))
  end

  def apac_export!(**over)
    ApacExport.create!({ competence: "202612", health_unit: unit, file: "APAC 52998224725", sha256: "a" * 64, layout_version: "2026-07-08",
                         apacs: 1, version: 1, generated_by_user: admin, generated_at: Time.current }.merge(over))
  end

  def oci_queue_export!(**over)
    OciQueueExport.create!({ competence: "202612", file: "cpf;nome\n52998224725;Maria", sha256: "b" * 64, rows: 1, version: 1,
                             generated_at: Time.current }.merge(over))
  end

  def raw(table, column, id)
    ApplicationRecord.connection.select_value(ApplicationRecord.sanitize_sql([ "SELECT #{column} FROM #{table} WHERE id = ?", id ]))
  end

  # Escrita crua (delete, update_columns, SQL) que o banco recusa: sem savepoint,
  # a recusa aborta a transação do exemplo.
  def refused(pattern = nil, &block)
    expect { ApplicationRecord.transaction(requires_new: true, &block) }.to raise_error(ActiveRecord::StatementInvalid, pattern)
  end

  it "a migração espelha Regulation::ApacCatalog e o andamento do 26a + review_denied; irreversível" do
    catalog = Regulation::ApacCatalog
    expect([ AddRegulationApac::KINDS, AddRegulationApac::OCI_OUTCOMES, AddRegulationApac::ROLES, AddRegulationApac::PERFORMED_SOURCES,
             AddRegulationApac::FIFTH_DIGITS, AddRegulationApac::STAGES, AddRegulationApac::FINANCINGS, AddRegulationApac::CEILING_FINANCINGS,
             AddRegulationApac::BUDGET_SOURCES, AddRegulationApac::FPO_LEVELS, AddRegulationApac::MOMENTS,
             AddRegulationApac::PROCEDURE_QUANTITY ])
      .to eq([ catalog::KINDS, catalog::OCI_OUTCOMES, catalog::ROLES, catalog::PERFORMED_SOURCES, catalog::FIFTH_DIGITS, catalog::STAGES,
               catalog::FINANCINGS, catalog::CEILING_FINANCINGS, catalog::BUDGET_SOURCES, catalog::FPO_LEVELS, catalog::MOMENTS,
               catalog::PROCEDURE_QUANTITY ])
    expect(AddRegulationApac::EVENT_STATUSES).to eq((CareRegulation::Catalog::STATUSES - %w[draft]) + %w[review_denied])
    expect { AddRegulationApac.new.down }.to raise_error(ActiveRecord::IrreversibleMigration)
  end

  describe "regulation_requests" do
    it "pedido por laudo só com alvo de procedimento; o BPA segue com especialidade" do
      expect { request_row(target_type: "specialty", target_code: "225120") }
        .to raise_error(ActiveRecord::StatementInvalid, /ck_regulation_requests_kind_target/)
      expect { request_row(kind: "lab") }.to raise_error(ActiveRecord::StatementInvalid, /ck_regulation_requests_authorization_kind/)
      expect(request_row(kind: "bpa", target_type: "specialty", target_code: "225120").authorization_kind).to eq("bpa")
      bare = RegulationRequest.create!(patient: consultation.patient, consultation: consultation, requester_user: doctor, requester_cbo: "225125",
                                       requester_unit: unit, target_type: "specialty", target_code: "225120", target_name: "Cardiologista",
                                       justification: "Hipertensão resistente", suggested_color: "yellow", status: "draft")
      expect(bare.reload.authorization_kind).to eq("bpa")
    end

    it "o tipo não muda fora do rascunho (A-c10); no rascunho muda" do
      draft = request_row(status: "draft")
      expect { draft.update_columns(authorization_kind: "oci") }.not_to raise_error
      live = request_row
      refused(/never change/) { live.update_columns(authorization_kind: "bpa") }
    end

    it "encerramento da OCI: os três juntos, só na OCI (Q7)" do
      closed = { oci_outcome: "concluded", oci_exit_reason: "1.2", oci_closed_at: Time.current }
      expect { request_row(**closed) }.to raise_error(ActiveRecord::StatementInvalid, /ck_regulation_requests_oci_close/)
      expect { request_row(kind: "oci", oci_outcome: "concluded") }.to raise_error(ActiveRecord::StatementInvalid, /ck_regulation_requests_oci_close/)
      expect { request_row(kind: "oci", **closed, oci_outcome: "partial") }
        .to raise_error(ActiveRecord::StatementInvalid, /ck_regulation_requests_oci_outcome/)
      oci = request_row(kind: "oci", target_code: "0901010014")
      expect { oci.update!(**closed) }.not_to raise_error
    end
  end

  describe "regulation_laudos" do
    it "um laudo por pedido; sem cascade (Q16): o pedido com laudo não some pelo banco" do
      draft = request_row(status: "draft")
      laudo!(draft)
      expect { laudo!(draft) }.to raise_error(ActiveRecord::StatementInvalid, /idx_regulation_laudos_request/)
      refused(/foreign key/) { draft.delete }
    end

    it "cifrado com a chave da cidade; re-cifra passa; inspect só com id e versão; autor e consulta são os do pedido" do
      request = request_row
      laudo = laudo!(request)
      stored = %w[clinical_summary cid_principal cid_secondary findings character clinic].map { |column| raw("regulation_laudos", column, laudo.id) }
      expect(stored.join).not_to include("hemodiálise", "N180", "I10", "Creatinina", "elective")
      other = create(:city)
      expect {
        ActiveRecord::Encryption.with_encryption_context(**CityEncryption.context_properties(other)) do
          ActiveRecord::Encryption.encryptor.decrypt(stored.first)
        end
      }.to raise_error(ActiveRecord::Encryption::Errors::Decryption)
      expect { CityEncryption.allowing_reencryption { laudo.encrypt } }.not_to raise_error
      expect(laudo.reload).to have_attributes(cid_principal: "N180", clinic: "03", version: 1)
      expect([ laudo.inspect, laudo.to_s, laudo.as_json.to_s ].join).not_to include("N180", "I10", "hemodiálise", "Creatinina")
      expect(laudo.inspect).to eq("#<RegulationLaudo id=#{laudo.id} version=1>")
      expect([ laudo.author_user_id, laudo.consultation_id ]).to eq([ doctor.id, consultation.id ])
      expect(CityEncryption::CITY_KEYED_TARGETS).to include(
        *%i[clinical_summary cid_principal cid_secondary findings character clinic].map { |a| [ RegulationLaudo, a ] }
      )
    end
  end

  describe "regulation_requested_procedures" do
    it "um principal e um código por pedido; realizado com data e origem juntos; catálogos e quantidade" do
      request = request_row(kind: "oci", target_code: "0901010014")
      procedure!(request, sigtap_code: "0901010014")
      expect { procedure!(request, sigtap_code: "0211060020") }
        .to raise_error(ActiveRecord::StatementInvalid, /idx_regulation_requested_procedures_principal/)
      procedure!(request, sigtap_code: "0211060020", role: "secondary")
      expect { procedure!(request, sigtap_code: "0211060020", role: "secondary") }
        .to raise_error(ActiveRecord::StatementInvalid, /idx_regulation_requested_procedures_code/)
      expect { procedure!(request, sigtap_code: "0301010072", role: "secondary", performed_source: "manual") }
        .to raise_error(ActiveRecord::StatementInvalid, /ck_regulation_requested_procedures_performed/)
      expect { procedure!(request, sigtap_code: "0301010072", role: "secondary", performed_at: Date.current, performed_source: "performed_procedure") }
        .to raise_error(ActiveRecord::StatementInvalid, /ck_regulation_requested_procedures_performed/)
      expect { procedure!(request, sigtap_code: "0301010072", role: "other") }
        .to raise_error(ActiveRecord::StatementInvalid, /ck_regulation_requested_procedures_role/)
      expect { procedure!(request, sigtap_code: "0301010072", role: "secondary", quantity: 1000) }
        .to raise_error(ActiveRecord::StatementInvalid, /ck_regulation_requested_procedures_quantity/)
      manual = procedure!(request, sigtap_code: "0301010072", role: "secondary", performed_at: Date.current, performed_source: "manual",
                                   performed_by_user: regulator)
      expect(manual.reload.performed_source).to eq("manual")
      expect { procedure!(request_row(status: "draft")).regulation_request.delete }.to raise_error(ActiveRecord::InvalidForeignKey)
    end

    # Onda final (item 1; migração 20261201900003, só reaplica os triggers):
    # o solicitado realizado não some e não perde a marca; o não realizado sai
    # (descarte do rascunho, Q16, e o complemento que o tira da lista).
    it "realizado: DELETE e UPDATE que limpa a marca recusados; não realizado sai; irreversível" do
      request = request_row(kind: "oci", target_code: "0901010014")
      manual = procedure!(request, sigtap_code: "0301010072", role: "secondary", performed_at: Date.current, performed_source: "manual",
                                   performed_by_user: regulator)
      refused(/DELETE refused \(performed\)/) { manual.delete }
      refused(/performed_at is never cleared/) { manual.update_columns(performed_at: nil, performed_source: nil, performed_by_user_id: nil) }
      refused(/DELETE refused \(performed\)/) { RegulationRequestedProcedure.where(regulation_request_id: request.id).delete_all }
      expect { manual.update_columns(quantity: 2) }.not_to raise_error
      open = procedure!(request, sigtap_code: "0211060020", role: "secondary")
      expect { open.delete }.not_to raise_error
      expect { GuardPerformedRequestedProcedures.new.down }.to raise_error(ActiveRecord::IrreversibleMigration)
    end
  end

  describe "authorization_number_ranges" do
    it "par tipo × quinto dígito, limites e ano pelos CHECKs" do
      expect { range!(fifth_digit: "5") }.to raise_error(ActiveRecord::StatementInvalid, /ck_authorization_number_ranges_fifth_digit/)
      expect { range!(kind: "aih", fifth_digit: "2") }.to raise_error(ActiveRecord::StatementInvalid, /ck_authorization_number_ranges_fifth_digit/)
      expect { range!(first_number: 0) }.to raise_error(ActiveRecord::StatementInvalid, /ck_authorization_number_ranges_numbers/)
      expect { range!(first_number: 10, last_number: 5, next_number: 10) }
        .to raise_error(ActiveRecord::StatementInvalid, /ck_authorization_number_ranges_numbers/)
      expect { range!(last_number: 10_000_000) }.to raise_error(ActiveRecord::StatementInvalid, /ck_authorization_number_ranges_numbers/)
      expect { range!(next_number: 102) }.to raise_error(ActiveRecord::StatementInvalid, /ck_authorization_number_ranges_numbers/)
      expect { range!(year: 1999) }.to raise_error(ActiveRecord::StatementInvalid, /ck_authorization_number_ranges_year/)
      expect { range!(kind: "aih", fifth_digit: "8", next_number: 101) }.not_to raise_error
    end

    it "faixas sobrepostas do mesmo tipo, dígito e ano → exclusão; vizinhas e de outro ano passam" do
      range!
      expect { range!(first_number: 50, last_number: 150, next_number: 50) }
        .to raise_error(ActiveRecord::StatementInvalid, /excl_authorization_number_ranges_overlap/)
      expect { range!(first_number: 101, last_number: 200, next_number: 101) }.not_to raise_error
      expect { range!(year: 2027) }.not_to raise_error
      expect { range!(fifth_digit: "7") }.not_to raise_error
    end

    it "nunca some; next_number só sobe; active troca; o resto nunca muda" do
      range = range!
      range.update!(next_number: 5)
      range.update!(active: false)
      refused(/next_number never goes back/) { range.update_columns(next_number: 4) }
      refused(/only next_number and active change/) { range.update_columns(last_number: 90) }
      refused(/DELETE refused/) { range.delete }
    end
  end

  describe "regulation_authorizations" do
    it "número de 13 dígitos e único; estágio e número fora do BPA; número só emitido" do
      authorization!(authorization_kind: "apac", stage: "issued", number: "4126200000017")
      expect { authorization!(stage: "issued", number: "4126200000017") }
        .to raise_error(ActiveRecord::StatementInvalid, /idx_regulation_authorizations_number/)
      expect { authorization!(stage: "issued", number: "41262") }.to raise_error(ActiveRecord::StatementInvalid, /ck_regulation_authorizations_number/)
      expect { authorization!(request: request_row(kind: "bpa"), stage: "issued") }
        .to raise_error(ActiveRecord::StatementInvalid, /ck_regulation_authorizations_bpa/)
      expect { authorization!(stage: "awaiting_review", number: "4126200000025") }
        .to raise_error(ActiveRecord::StatementInvalid, /ck_regulation_authorizations_issued/)
      expect { authorization!(stage: "pending") }.to raise_error(ActiveRecord::StatementInvalid, /ck_regulation_authorizations_stage/)
      expect { authorization!(authorization_kind: "lab") }.to raise_error(ActiveRecord::StatementInvalid, /ck_regulation_authorizations_authorization_kind/)
    end

    it "financiamento: créditos ⇔ fonte orçamentária; FAEC com programa; reserva com valor (Q9, A-n3)" do
      expect { authorization!(financing: "credits") }.to raise_error(ActiveRecord::StatementInvalid, /ck_regulation_authorizations_budget_source/)
      expect { authorization!(financing: "mac", budget_source: "01") }
        .to raise_error(ActiveRecord::StatementInvalid, /ck_regulation_authorizations_budget_source/)
      expect { authorization!(financing: "credits", budget_source: "09") }
        .to raise_error(ActiveRecord::StatementInvalid, /ck_regulation_authorizations_budget_source/)
      expect { authorization!(financing: "faec") }.to raise_error(ActiveRecord::StatementInvalid, /ck_regulation_authorizations_faec_program/)
      expect { authorization!(financing: "sus") }.to raise_error(ActiveRecord::StatementInvalid, /ck_regulation_authorizations_financing/)
      expect { authorization!(fpo_line: fpo_line!) }.to raise_error(ActiveRecord::StatementInvalid, /ck_regulation_authorizations_reservation/)
      expect { authorization!(valid_from_competence: "202613") }
        .to raise_error(ActiveRecord::StatementInvalid, /ck_regulation_authorizations_competences/)
      expect { authorization!(financing: "credits", budget_source: "01") }.not_to raise_error
      expect { authorization!(financing: "faec", faec_program: "040086") }.not_to raise_error
    end

    describe "guarda (Q17, pré-voo B2)" do
      let!(:line) { fpo_line! }

      it "liberação uma vez, como no 26a" do
        auth = authorization!(stage: "issued", number: "4126200000033", fpo_line: line, reserved_cents: 15_000)
        auth.update!(released_at: Time.current, release_reason: "cancelled")
        refused(/already released/) { auth.update_columns(released_at: nil, release_reason: nil) }
      end

      it "o número sai da revisão: nulo → valor com awaiting_review → issued; nunca sozinho nem de novo" do
        auth = authorization!(stage: "awaiting_review", fpo_line: line, reserved_cents: 15_000)
        refused(/number only/) { auth.update_columns(number: "4126200000041") }
        auth.reload.update!(stage: "issued", number: "4126200000041")
        refused(/number only/) { auth.update_columns(number: "4126200000058") }
        refused(/stage only/) { auth.update_columns(stage: "review_denied") }
      end

      it "a revisão nega: awaiting_review → review_denied, sem número; negada não volta" do
        auth = authorization!(stage: "awaiting_review")
        auth.update!(stage: "review_denied")
        refused(/number only/) { auth.update_columns(stage: "issued", number: "4126200000066") }
        refused(/stage only/) { auth.update_columns(stage: "awaiting_review") }
        refused(/number only/) { authorization!(stage: "issued", number: "4126200000074").update_columns(stage: "awaiting_review", number: nil) }
      end

      it "sem estágio (ppi: tipo por laudo sem número nem estágio) não há transição de número nem de estágio" do
        auth = authorization!(financing: "mac")
        expect([ auth.authorization_kind, auth.stage, auth.number ]).to eq([ "apac", nil, nil ])
        refused(/number only/) { auth.update_columns(stage: "issued", number: "4126200000120") }
        auth.reload
        refused(/stage only/) { auth.update_columns(stage: "review_denied") }
        auth.reload
        refused(/stage only/) { auth.update_columns(stage: "awaiting_review") }
        expect(auth.reload).to have_attributes(stage: nil, number: nil)
      end

      it "valid_until_competence de nulo a valor só na AIH (close_aih!)" do
        aih = authorization!(request: request_row(kind: "aih", target_code: "0407030026"), stage: "issued", number: "4126100000016",
                             valid_from_competence: "202612")
        aih.update!(valid_until_competence: "202703")
        refused(/valid_until_competence only/) { aih.update_columns(valid_until_competence: "202704") }
        apac = authorization!(stage: "issued", number: "4126200000082", valid_from_competence: "202612")
        refused(/valid_until_competence only/) { apac.update_columns(valid_until_competence: "202701") }
      end

      it "a re-cifra regrava o motivo do teto e o de pular; outra coluna continua recusada" do
        auth = authorization!(stage: "issued", number: "4126200000090", fpo_line: line, reserved_cents: 15_000,
                              ceiling_override_reason: "Paciente oncológico sem alternativa", skip_reason: "Caso mais grave")
        stored = raw("regulation_authorizations", "ceiling_override_reason", auth.id)
        expect(stored).not_to include("oncológico")
        expect { CityEncryption.allowing_reencryption { auth.encrypt } }.not_to raise_error
        expect(raw("regulation_authorizations", "ceiling_override_reason", auth.id)).not_to eq(stored)
        expect(auth.reload.ceiling_override_reason).to eq("Paciente oncológico sem alternativa")
        refused(/only released_at and release_reason change/) do
          CityEncryption.allowing_reencryption { auth.update_columns(ceiling_override_reason: "outro", financing: "mac") }
        end
        expect([ auth.inspect, auth.to_s, auth.as_json.to_s ].join).not_to include("oncológico")
        expect(CityEncryption::CITY_KEYED_TARGETS).to include([ RegulationAuthorization, :ceiling_override_reason ])
      end

      it "a reserva e o resto ficam fixos desde o INSERT; nunca some" do
        auth = authorization!(stage: "issued", number: "4126200000104", fpo_line: line, reserved_cents: 15_000, financing: "mac")
        refused(/only released_at and release_reason change/) { auth.update_columns(fpo_line_id: fpo_line!(code: "0305010115").id) }
        refused(/only released_at and release_reason change/) { auth.update_columns(reserved_cents: 1) }
        refused(/only released_at and release_reason change/) { auth.update_columns(financing: "other") }
        refused(/only released_at and release_reason change/) { auth.update_columns(ceiling_override_reason: "Sem marca da re-cifra") }
        refused(/DELETE refused/) { auth.delete }
      end
    end
  end

  describe "fpo_lines" do
    it "código do tamanho do nível; FAEC só por procedimento e com programa; sem a linha other; valores não negativos" do
      expect { fpo_line!(level: "group", code: "04", financing: "faec", faec_program: "040086") }
        .to raise_error(ActiveRecord::StatementInvalid, /ck_fpo_lines_faec_level/)
      expect { fpo_line!(financing: "other") }.to raise_error(ActiveRecord::StatementInvalid, /ck_fpo_lines_financing/)
      expect { fpo_line!(financing: "faec") }.to raise_error(ActiveRecord::StatementInvalid, /ck_fpo_lines_faec_program/)
      expect { fpo_line!(faec_program: "040086") }.to raise_error(ActiveRecord::StatementInvalid, /ck_fpo_lines_faec_program/)
      expect { fpo_line!(level: "subgroup", code: "030501") }.to raise_error(ActiveRecord::StatementInvalid, /ck_fpo_lines_code/)
      expect { fpo_line!(level: "group", code: "0A") }.to raise_error(ActiveRecord::StatementInvalid, /ck_fpo_lines_code/)
      expect { fpo_line!(competence: "202613") }.to raise_error(ActiveRecord::StatementInvalid, /ck_fpo_lines_competence/)
      expect { fpo_line!(amount_cents: -1) }.to raise_error(ActiveRecord::StatementInvalid, /ck_fpo_lines_amounts/)
      expect { fpo_line!(complement_cents_per_unit: -1) }.to raise_error(ActiveRecord::StatementInvalid, /ck_fpo_lines_amounts/)
      expect { fpo_line!(level: "organization_form", code: "030501") }.not_to raise_error
      expect(fpo_line!(financing: "faec", faec_program: "040086")).to have_attributes(complement_cents_per_unit: 0, version: 1)
    end

    it "linha duplicada com programa nulo → índice; editável; nunca some" do
      line = fpo_line!
      expect { fpo_line! }.to raise_error(ActiveRecord::StatementInvalid, /idx_fpo_lines_unique/)
      expect { fpo_line!(level: "group", code: "03") }.not_to raise_error
      line.update!(quantity: 12, amount_cents: 120_000, version: 2)
      refused(/DELETE refused/) { line.delete }
    end
  end

  describe "fpo_reservations" do
    it "liberada ou movida uma vez; o resto nunca muda; nunca some" do
      line = fpo_line!
      auth = authorization!(stage: "issued", number: "4126200000112", fpo_line: line, reserved_cents: 15_000)
      released = reservation!(line, auth)
      released.update!(released_at: Time.current)
      refused(/released or moved once/) { released.update_columns(released_at: Time.current + 1.minute) }
      moved = reservation!(line, auth)
      target = reservation!(line, auth, competence: "202701")
      moved.update!(moved_to_reservation_id: target.id)
      refused(/released or moved once/) { moved.update_columns(released_at: Time.current) }
      refused(/only released_at or moved_to_reservation_id change/) { target.update_columns(cents: 1) }
      refused(/DELETE refused/) { target.delete }
      expect { reservation!(line, auth, cents: -1) }.to raise_error(ActiveRecord::StatementInvalid, /ck_fpo_reservations_values/)
    end
  end

  describe "regulation_apac_settings" do
    it "ensure_defaults! cria a linha que falta e nunca sobrescreve a gravada" do
      expect(RegulationApacSetting.exists?(1)).to be(false)
      expect(RegulationApacSetting.ensure_defaults!).to be(true)
      expect(RegulationApacSetting.find(1)).to have_attributes(authorization_moment: "before", version: 1)
      RegulationApacSetting.find(1).update!(authorization_moment: "after", version: 2, updated_by_user: admin)
      expect(RegulationApacSetting.ensure_defaults!).to be(true)
      expect(RegulationApacSetting.current).to have_attributes(authorization_moment: "after", version: 2, updated_by_user_id: admin.id)
      expect(RegulationApacSetting.count).to eq(1)
    end

    it "RegulationApacSetting.current nasce before, na versão 1; linha única; momento no catálogo; nunca some" do
      setting = RegulationApacSetting.current
      expect(setting).to have_attributes(id: 1, authorization_moment: "before", version: 1, updated_by_user_id: nil)
      expect(RegulationApacSetting.current).to eq(setting)
      expect { RegulationApacSetting.create!(id: 2, updated_at: Time.current) }
        .to raise_error(ActiveRecord::StatementInvalid, /ck_regulation_apac_settings_singleton/)
      refused(/ck_regulation_apac_settings_moment/) { setting.update_columns(authorization_moment: "never") }
      setting.update!(authorization_moment: "after", version: 2, updated_by_user: admin)
      refused(/DELETE refused/) { setting.delete }
    end
  end

  describe "fpo_imports" do
    def import!(**over)
      FpoImport.create!({ file_sha256: "c" * 64, rows: [ { "competence" => "202612", "code" => "0305010107" } ], report: { "valid" => 1 },
                          uploaded_by_user: admin }.merge(over))
    end

    it "nasce validated na versão 1; validated → applied | discarded, uma vez; nunca some" do
      expect { import!(status: "applied") }.to raise_error(ActiveRecord::StatementInvalid, /born validated/)
      applied = import!
      applied.update!(status: "applied", applied_at: Time.current, applied_by_user: admin, version: 2)
      refused(/status applied -> discarded refused/) { applied.update_columns(status: "discarded", version: 3) }
      discarded = import!
      refused(/version must rise by 1/) { discarded.update_columns(status: "discarded") }
      discarded.reload.update!(status: "discarded", version: 2)
      refused(/only the columns/) { import!.update_columns(status: "discarded", version: 2, rows: []) }
      refused(/DELETE refused/) { discarded.delete }
    end
  end

  describe "remessas (B6)" do
    it "nunca somem nem mudam; únicas por versão; o arquivo é cifrado e a re-cifra passa" do
      apac = apac_export!
      queue = oci_queue_export!
      expect { apac_export! }.to raise_error(ActiveRecord::StatementInvalid, /idx_apac_exports_version/)
      expect { oci_queue_export! }.to raise_error(ActiveRecord::StatementInvalid, /idx_oci_queue_exports_version/)
      expect([ raw("apac_exports", "file", apac.id), raw("oci_queue_exports", "file", queue.id) ].join).not_to include("52998224725")
      expect { CityEncryption.allowing_reencryption { apac.encrypt; queue.encrypt } }.not_to raise_error
      expect([ apac.reload.file, queue.reload.file ]).to eq([ "APAC 52998224725", "cpf;nome\n52998224725;Maria" ])
      expect([ apac.inspect, queue.inspect ].join).not_to include("52998224725")
      refused(/append-only/) { apac.update_columns(apacs: 2) }
      refused(/append-only/) { queue.update_columns(rows: 2) }
      refused(/append-only/) { apac.delete }
      refused(/append-only/) { queue.delete }
      expect(CityEncryption::CITY_KEYED_TARGETS).to include([ ApacExport, :file ], [ OciQueueExport, :file ])
    end
  end

  it "o laudo é assinável, sempre com a consulta" do
    laudo = laudo!(request_row)
    expect { SignatureRequest.create!(document_type: "RegulationLaudo", document_id: laudo.id, author_user: doctor) }
      .to raise_error(ActiveRecord::StatementInvalid, /ck_signature_requests_consultation/)
    expect { SignatureRequest.create!(document_type: "RegulationLaudo", document_id: laudo.id, author_user: doctor, consultation_id: consultation.id) }
      .not_to raise_error
  end

  # Task 15 (migração 20261201900001): a assinatura gravada do laudo cabe na trava de signatures.
  it "a assinatura gravada aceita o RegulationLaudo (ck_signatures_document_type)" do
    laudo = laudo!(request_row)
    request = SignatureRequest.create!(document_type: "RegulationLaudo", document_id: laudo.id, author_user: doctor,
                                       consultation_id: consultation.id)
    certificate = linked_certificate!(doctor.tap { |user| user.professional.update!(cpf: SignatureHelpers::DOCTOR_CPF) })
    expect { signature_row!(request, certificate: certificate) }.not_to raise_error
  end

  it "o andamento aceita review_denied (B7); o procedimento realizado liga à autorização" do
    request = request_row
    expect { RegulationRequestEvent.create!(regulation_request: request, status: "review_denied", reason: "Laudo incompleto") }.not_to raise_error
    expect(PerformedProcedure.column_names).to include("regulation_authorization_id")
    expect(PerformedProcedure.reflect_on_association(:regulation_authorization).options).to include(optional: true)
  end

  # Q52 (migração 20261201900002): a ligação remessa × autorização × realizado.
  it "apac_export_links: só ids e unidades, únicas por remessa × autorização × realizado; irreversível" do
    expect(ApacExportLink.columns.to_h { |c| [ c.name, c.type ] })
      .to eq("id" => :uuid, "apac_export_id" => :uuid, "regulation_authorization_id" => :uuid, "performed_procedure_id" => :uuid,
             "units" => :integer)
    expect(ApplicationRecord.connection.indexes("apac_export_links").find { |i| i.name == "idx_apac_export_links_unique" })
      .to have_attributes(unique: true, columns: %w[apac_export_id regulation_authorization_id performed_procedure_id])
    expect { AddApacExportLinks.new.down }.to raise_error(ActiveRecord::IrreversibleMigration)
  end

  it "TRUNCATE recusado nas tabelas novas" do
    %w[regulation_laudos regulation_requested_procedures authorization_number_ranges fpo_lines fpo_reservations regulation_apac_settings
       fpo_imports apac_exports oci_queue_exports apac_export_links].each do |table|
      refused(/append-only/) { ApplicationRecord.connection.execute("TRUNCATE #{table} CASCADE") }
    end
  end
end
