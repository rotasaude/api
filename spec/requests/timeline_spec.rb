require "rails_helper"

# Contrato §3 (ADR 0035): a linha do tempo do profissional com as regras de
# leitura do 19a sobre a pessoa, trilha `timeline`, filtros e cursor.
RSpec.describe "Linha do tempo do profissional", type: :request do
  include ActiveSupport::Testing::TimeHelpers

  let(:unit) { create_unit("UBS Centro") }
  let(:doctor) { doctor!(unit) }
  let(:citizen) { verified_citizen!(101, social_name: "Bia") }
  def body = JSON.parse(response.body)
  def status_and_error = [ response.status, body["error"] ]

  context "modo record" do
    before { timeline_city!; ciap2_release!; cid10_release!; sigtap_release! }

    it "em contexto pelo atendimento: entradas, pessoa, trilha timeline" do
      consultation = finalized_consultation!(unit: unit, doctor: doctor, citizen: citizen)
      attendance = consulting_attendance!(unit, citizen: citizen.reload, doctor: doctor)
      sign_in_as(doctor)
      get "/attendance/timeline", params: { attendance_id: attendance.id }
      expect(response).to have_http_status(:ok)
      expect(body["person"]).to eq("display_name" => "Bia", "partial" => false, "patient_id" => consultation.patient_id)
      expect(body["entries"].map { |e| e["kind"] }).to include("consultation", "attendance", "triage")
      expect(body["entries"].first.keys).to eq(%w[id kind occurred_at unit professional title summary status detail_ref])
      expect(response.body).not_to include("Refere sede", "Metformina")
      expect(DomainEvent.where(name: "clinical_record.viewed").order(:occurred_at, :created_at).last.payload)
        .to eq("patient_id" => consultation.patient_id, "user_id" => doctor.id, "access" => "timeline", "reason_code" => nil,
               "person_ref" => "patient:#{consultation.patient_id}")
    end

    it "fora de contexto: 403; com abertura válida (opening_id ou patient_id), justificada com o motivo na trilha" do
      consultation = finalized_consultation!(unit: unit, doctor: doctor, citizen: citizen)
      other = doctor!(unit, cbo: "225142")
      sign_in_as(other)
      get "/attendance/timeline", params: { patient_id: consultation.patient_id }
      expect(status_and_error).to eq([ 403, "out_of_context" ])
      now = Time.current
      opening = ClinicalRecordOpening.create!(patient: consultation.patient, user: other, reason_code: "case_review",
                                              created_at: now, expires_at: now + 30.minutes)
      get "/attendance/timeline", params: { opening_id: opening.id }
      expect(response).to have_http_status(:ok)
      expect(DomainEvent.where(name: "clinical_record.viewed").order(:occurred_at, :created_at).last.payload["reason_code"]).to eq("case_review")
      get "/attendance/timeline", params: { patient_id: consultation.patient_id }
      expect(response).to have_http_status(:ok)
      sign_in_as(doctor!(unit, cbo: "223505"))
      get "/attendance/timeline", params: { opening_id: opening.id }
      expect(status_and_error).to eq([ 403, "opening_required" ])
      travel_to(31.minutes.from_now) do
        sign_in_as(other)
        get "/attendance/timeline", params: { opening_id: opening.id }
        expect(status_and_error).to eq([ 403, "opening_required" ])
      end
    end

    it "atendimento de par declarado: 409; sem alvo ou alvo inexistente: 404; recepção: 403 missing_role" do
      declared = consulting_attendance!(unit, citizen: screening_citizen!(102), doctor: doctor)
      sign_in_as(doctor)
      get "/attendance/timeline", params: { attendance_id: declared.id }
      expect(status_and_error).to eq([ 409, "citizen_not_verified" ])
      get "/attendance/timeline"
      expect(status_and_error).to eq([ 404, "not_found" ])
      get "/attendance/timeline", params: { patient_id: SecureRandom.uuid }
      expect(status_and_error).to eq([ 404, "not_found" ])
      get "/attendance/timeline", params: { attendance_id: "nao-e-uuid" }
      expect(status_and_error).to eq([ 404, "not_found" ])
      sign_in_as(reception!)
      get "/attendance/timeline", params: { attendance_id: declared.id }
      expect(status_and_error).to eq([ 403, "missing_role" ])
    end

    it "filtros, limite e cursor; erros de período, kinds e cursor" do
      attendance = consulting_attendance!(unit, citizen: citizen, doctor: doctor)
      sign_in_as(doctor)
      get "/attendance/timeline", params: { attendance_id: attendance.id, kinds: %w[attendance], limit: 1 }
      expect(body["entries"].map { |e| e["kind"] }).to eq(%w[attendance])
      expect(body["next_before"]).to be_nil
      get "/attendance/timeline", params: { attendance_id: attendance.id, limit: 1 }
      expect(body["next_before"]).to be_present
      get "/attendance/timeline", params: { attendance_id: attendance.id, limit: 1, before: body["next_before"] }
      expect(response).to have_http_status(:ok)
      get "/attendance/timeline", params: { attendance_id: attendance.id, from: Time.zone.tomorrow.iso8601 }
      expect(body["entries"]).to eq([])
      [ [ { from: "ontem" }, "invalid_period" ], [ { from: Time.zone.today.iso8601, to: Time.zone.yesterday.iso8601 }, "invalid_period" ],
        [ { kinds: %w[nope] }, "invalid_kinds" ], [ { kinds: "attendance" }, "invalid_kinds" ], [ { before: "lixo" }, "invalid_cursor" ] ]
        .each do |extra, error|
          get "/attendance/timeline", params: { attendance_id: attendance.id }.merge(extra)
          expect(status_and_error).to eq([ 422, error ]), extra.inspect
        end
    end

    # 27a (H7): dispensação só para o profissional, com o filtro kinds[]=dispensation
    # e visível com o interruptor `pharmacy` desligado (registro clínico retido).
    it "dispensação: filtro kinds[]=dispensation, status dispensed, detail_ref nulo, sem lote; visível com a farmácia desligada" do
      import_test_catalog!
      consultation = finalized_consultation!(unit: unit, doctor: doctor, citizen: citizen)
      attendance = consulting_attendance!(unit, citizen: citizen.reload, doctor: doctor)
      admin = pharmacy_admin!
      location = unit_location!
      pharmacy_unit = location.health_unit
      document = pharmacy_prescription!(consultation: consultation, items: [ { catalog: catalog_item(268_856) } ])
      lot = StockLot.create!(catalog_item_id: catalog_item(268_856).id, catmat_code: 268_856, lot_number: "LOTE-SECRETO-9", expires_on: Time.zone.today + 90,
                             dispensing_unit: "comprimido", created_by_user: admin)
      dispensation = Dispensation.create!(stock_location: location, patient: consultation.patient, clinical_document: document, dispensed_by_user: admin,
                                          dispensed_by_role: "pharmacist", dispensed_at: Time.current)
      DispensationItem.create!(dispensation: dispensation, prescription_item: document.prescription_items.first, stock_lot: lot,
                               catalog_item_id: lot.catalog_item_id, quantity: 30)
      Platform::Features.set!(city: Current.city, key: "pharmacy", enabled: false, maintainer: ledi_maintainer!)
      sign_in_as(doctor)
      get "/attendance/timeline", params: { attendance_id: attendance.id, kinds: %w[dispensation] }
      expect(response).to have_http_status(:ok)
      expect(body["entries"].sole).to include("id" => "dispensation:#{dispensation.id}", "kind" => "dispensation", "status" => "dispensed",
                                              "detail_ref" => nil, "title" => "Dispensação de medicamentos",
                                              "summary" => catalog_item(268_856).label, "unit" => { "id" => pharmacy_unit.id, "name" => pharmacy_unit.name })
      expect(response.body).not_to include("LOTE-SECRETO")
      get "/attendance/timeline", params: { attendance_id: attendance.id }
      expect(body["entries"].map { |e| e["kind"] }).to include("dispensation", "consultation")
    end

    it "kinds repetidos não duplicam entradas; abertura de par excluído: 404 sem trilha" do
      attendance = consulting_attendance!(unit, citizen: citizen, doctor: doctor)
      sign_in_as(doctor)
      get "/attendance/timeline", params: { attendance_id: attendance.id, kinds: %w[attendance attendance] }
      expect(body["entries"].map { |e| e["kind"] }).to eq(%w[attendance])
      get "/attendance/timeline", params: { attendance_id: attendance.id, kinds: [ "" ] }
      expect(status_and_error).to eq([ 422, "invalid_kinds" ])

      other = doctor!(unit, cbo: "225142")
      now = Time.current
      opening = ClinicalRecordOpening.create!(patient: nil, citizen: citizen, user: other, reason_code: "case_review",
                                              created_at: now, expires_at: now + 30.minutes)
      citizen.update_columns(cpf: "erased:#{SecureRandom.hex(4)}", erased_at: Time.current)
      sign_in_as(other)
      expect { get "/attendance/timeline", params: { opening_id: opening.id } }
        .not_to change { DomainEvent.where(name: "clinical_record.viewed").count }
      expect(status_and_error).to eq([ 404, "not_found" ])
    end
  end

  context "modo integrado" do
    before { timeline_city!(record_mode: "integrated", clinical_record: false) }

    it "pessoa sem paciente, histórico parcial; interruptor desligado: 403 feature_disabled" do
      attendance = consulting_attendance!(unit, citizen: citizen, doctor: doctor)
      sign_in_as(doctor)
      get "/attendance/timeline", params: { attendance_id: attendance.id }
      expect(body["person"]).to eq("display_name" => "Bia", "partial" => true, "patient_id" => nil)
      expect(DomainEvent.where(name: "clinical_record.viewed").order(:occurred_at, :created_at).last.payload["person_ref"]).to eq("citizen:#{citizen.id}")
      Platform::Features.set!(city: Current.city, key: "patient_timeline", enabled: false, maintainer: ledi_maintainer!)
      get "/attendance/timeline", params: { attendance_id: attendance.id }
      expect([ response.status, body["error"], body["feature"] ]).to eq([ 403, "feature_disabled", "patient_timeline" ])
    end
  end

  # Módulo 32a (ADR 0050; contrato §10): o walk_in da UPA não tem par do wpda
  # — a pessoa é o paciente do atendimento. O profissional vê a entrada da
  # urgência com a cor e o CID, sem o atendimento nem a consulta duplicados.
  context "urgência (walk_in)" do
    let(:upa) { upa!(name: "UPA Sitio Cercado") }

    before do
      timeline_city!
      urgency_city!
      ciap2_release!; cid10_release!; sigtap_release!
    end

    it "em contexto pelo walk_in: a pessoa é o paciente; a entrada urgency traz cor e CID; trilha timeline" do
      doctor = upa_doctor!(upa)
      patient = urgency_patient!(31)
      encounter = arrived!(upa, patient: patient).tap { |e| classified!(e, color: "yellow", by: upa_nurse!(upa), pain_scale: 3) }
      called!(encounter, by: doctor)
      consultation = finalized_urgency!(encounter, doctor: doctor, cid10: "E119")
      sign_in_as(doctor)
      get "/attendance/timeline", params: { attendance_id: encounter.attendance_id }
      expect(response).to have_http_status(:ok)
      expect(body["person"]).to include("patient_id" => patient.id)
      expect(body["entries"].map { |e| e["kind"] }).to eq(%w[urgency])
      expect(body["entries"].first).to include("title" => "Atendimento de urgência — UPA Sitio Cercado", "status" => "in_care",
                                               "detail_ref" => { "type" => "consultation", "id" => consultation.id })
      expect(body["entries"].first["summary"]).to start_with("Amarelo · E119 ")
      expect(DomainEvent.where(name: "clinical_record.viewed").order(:occurred_at, :created_at).last.payload)
        .to include("patient_id" => patient.id, "access" => "timeline", "person_ref" => "patient:#{patient.id}")

      # O detail_ref abre a consulta de urgência pelas regras de leitura do 19a.
      get "/attendance/consultations/#{consultation.id}"
      expect(response).to have_http_status(:ok)
      expect(body["kind"]).to eq("urgency")

      other = doctor!(create_unit("UBS Longe"))
      sign_in_as(other)
      get "/attendance/timeline", params: { attendance_id: encounter.attendance_id }
      expect(status_and_error).to eq([ 403, "out_of_context" ])
      get "/attendance/consultations/#{consultation.id}"
      expect(status_and_error).to eq([ 403, "out_of_context" ])
      now = Time.current
      ClinicalRecordOpening.create!(patient: patient, user: other, reason_code: "case_review", created_at: now, expires_at: now + 30.minutes)
      get "/attendance/timeline", params: { patient_id: patient.id }
      expect(body["entries"].first["detail_ref"]).to eq("type" => "consultation", "id" => consultation.id)
      get "/attendance/consultations/#{consultation.id}"
      expect(response).to have_http_status(:ok)
    end
  end

  # Módulo 27 insumos, Task 17 (D18): a inscrição e a retirada de insumos são
  # só do profissional; o cidadão não vê nenhuma das duas nem a linha BPA da
  # bolsa de estomia. O CID e o perfil nunca saem no corpo.
  context "insumos (módulo 27)" do
    def now = Time.zone.local(2026, 11, 25, 10)
    around { |example| travel_to(now) { example.run } }

    let(:point) { HealthUnit.create!(name: "Ambulatório de Estomia", kind: "other", cnes: billing_cnes, ostomy_service: true) }
    let!(:farmacia) { unit_location!(point) }
    let(:pharmacist) { pharmacy_staff!(farmacia, "pharmacist") }
    let!(:nurse) { screener!(point, cbo: "223505").tap { |user| point.update!(ostomy_responsible_professional: user.professional) } }
    let(:bag) { supply_item!(group: "ostomy_bag", sigtap_code: "0701050020") }
    let(:lancet) { supply_item!(group: "lancet") }
    let(:patient) { consultation.patient }
    let(:consultation) { finalized_consultation!(unit: unit, doctor: doctor, citizen: citizen) }

    before do
      supplies_city!
      ciap2_release!
      cid10_release!
      city_profile!
      maintainer = ledi_maintainer!
      %w[patient_timeline procedure_billing].each { |key| Platform::Features.set!(city: Current.city, key: key, enabled: true, maintainer: maintainer) }
      CityCatalog.reset_cache!
      release = TerminologyRelease.create!(kind: "sigtap", version: "202611", source_sha256: "e" * 64, imported_by: "rspec", imported_at: Time.current,
                                           status: "importing")
      ClinicalRecordHelpers::SIGTAP.each { |code, name| SigtapProcedure.create!(release: release, code: code, name: name) }
      SigtapProcedure.create!(release: release, code: "0701050020", name: "EQUIPAMENTO COLETOR PARA ESTOMIA", max_quantity: 60)
      SigtapProcedureInstrument.create!(release: release, procedure_code: "0701050020", instrument_code: "02", instrument_name: "BPA 02")
      release.update!(status: "active", activated_at: Time.current)
      patient.update!(cns: Professionals::Cns.generate(patient.id))
    end

    # Inscrição de estomia com CID e perfil marcadores, uma abertura e a retirada da bolsa e da lanceta.
    def withdraw!
      enrollment = supply_enrollment!(patient: patient, program: "ostomy", cid10: "E119", profile: { "stoma_type" => "MARCADOR-PERFIL" },
                                      quotas: [ { "rule_id" => nil, "group" => "ostomy_bag", "quantity" => 90, "period_days" => 30 },
                                                { "rule_id" => nil, "group" => "lancet", "quantity" => 90, "period_days" => 30 } ])
      event = SupplyEnrollmentEvent.create!(supply_enrollment: enrollment, kind: "opened", at: now - 1.hour, user: pharmacy_admin!)
      lines = [ bag, lancet ].map { |item| { "supply_catalog_item_id" => item.id, "lot_id" => supply_lot!(farmacia, item: item).id, "quantity" => "20" } }
      result = Pharmacy::DispenseSupplies.call(location: farmacia, enrollment: enrollment, collector: nil, override: nil, by: pharmacist, role: "pharmacist",
                                               items: lines, catalog: { bag.id => bag, lancet.id => lancet }, billing: false, now: now)
      raise result.inspect if result.failure?

      dispensation = result.payload.fetch(:dispensation)
      Billing::FromSupply.call(dispensation)
      [ event, dispensation ]
    end

    it "o profissional vê supply_enrollment e a retirada de insumos com o rótulo da lanceta, sem CID nem perfil" do
      event, dispensation = withdraw!
      attendance = consulting_attendance!(unit, citizen: citizen.reload, doctor: doctor)
      sign_in_as(doctor)
      get "/attendance/timeline", params: { attendance_id: attendance.id, kinds: %w[supply_enrollment dispensation] }
      expect(response).to have_http_status(:ok)
      by_kind = body["entries"].index_by { |entry| entry["kind"] }
      expect(by_kind.fetch("supply_enrollment")).to eq("id" => "supply_enrollment:#{event.id}", "kind" => "supply_enrollment", "occurred_at" => event.at.iso8601,
                                                       "unit" => nil, "professional" => { "name" => pharmacy_admin!.professional&.professional_name, "cbo_code" => nil },
                                                       "title" => "Inscrição em programa de insumos", "summary" => "Estomia", "status" => "recorded", "detail_ref" => nil)
      expect(by_kind.fetch("dispensation")).to include("id" => "dispensation:#{dispensation.id}", "title" => "Retirada de insumos", "status" => "dispensed",
                                                       "detail_ref" => nil, "unit" => { "id" => point.id, "name" => point.name })
      expect(by_kind.fetch("dispensation")["summary"]).to include(lancet.description, bag.description)
      expect(response.body).not_to include("E119", "MARCADOR-PERFIL")
      get "/attendance/timeline", params: { attendance_id: attendance.id }
      expect(body["entries"].map { |entry| entry["kind"] }).to include("supply_enrollment", "dispensation", "procedure")
    end

    it "o cidadão (/citizen/history) não vê nenhum dos dois nem a linha BPA da bolsa, nem pedidos por kinds[]" do
      withdraw!
      expect(PerformedProcedure.where(source: "supply", patient_id: patient.id)).to exist
      sign_in_citizen(citizen.phone)
      [ {}, { kinds: %w[supply_enrollment dispensation procedure] } ].each do |extra|
        get "/citizen/history", params: { citizen_id: citizen.id }.merge(extra)
        expect(response).to have_http_status(:ok)
        expect(body["entries"].map { |entry| entry["kind"] }).not_to include("supply_enrollment", "dispensation", "procedure")
        expect(response.body).not_to include("EQUIPAMENTO COLETOR", "insumos", bag.description, lancet.description, "E119")
      end
    end
  end
end
