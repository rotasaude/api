require "rails_helper"

# Módulo 26b, Task 10 (contrato §6–§7; Q23; pré-voo A-n6, A-n7; Review Focus
# 4): o secundário de OCI ainda em andamento não entra no BPA-I (vai na APAC
# da OCI encerrada `concluded`) — motivo `oci_secondary_active`, "secundário
# de OCI ainda em andamento". Encerrada `not_concluded`, negada na revisão ou
# liberada, o bloqueio cai e o realizado vira BPA-I.
RSpec.describe Billing::Critic, type: :model do
  include ActiveSupport::Testing::TimeHelpers

  describe "Facts.oci_secondary_active" do
    before { billing_sigtap! }

    let(:today) { Time.zone.today }
    let(:upa) { Billing::Establishment.new(type: "health_unit", id: SecureRandom.uuid, cnes: "1234567", name: "UPA", kind: "upa") }
    let(:patient) { Patient.new(cpf: "29136237191", full_name: "Maria Aparecida da Silva", birth_date: (today - 40.years).iso8601, sex: "female") }

    def facts(**over)
      Billing::Critic::Facts.new(**{ establishment: upa, sigtap_code: "0301060029", performed_on: today, cbo_code: "225125",
                                     professional_cns: "798312812760829", cid10: "I10", patient: patient }.merge(over))
    end

    it "padrão false (faturável); true → oci_secondary_active no fim, não faturável" do
      expect(facts.oci_secondary_active).to be(false)
      expect(described_class.call(facts)).to have_attributes(billable: true, reasons: [])
      expect(described_class.call(facts(oci_secondary_active: true))).to have_attributes(billable: false, reasons: %w[oci_secondary_active])
      expect(described_class.call(facts(oci_secondary_active: true, cid10: nil)).reasons).to eq(%w[cid_required oci_secondary_active])
      expect(facts(oci_secondary_active: true).inspect).not_to include("798312812760829", "Maria")
    end
  end

  describe "pelo vínculo gravado (Regulation::OciBlock e Billing::Recalculate)" do
    let(:now) { Time.zone.local(2026, 11, 10, 10, 0) }

    before do
      travel_to now
      apac_city!
      city_profile!.update!(ibge_code: "4106902")
      fpo_line!(provider: provider, code: "0901010014", financing: "faec", faec_program: "040086", amount_cents: 500_000)
      number_range!(kind: "apac", fifth_digit: "7")
    end

    let(:regulator) { apac_regulator! }
    let(:unit) { create_unit("Policlínica #{SecureRandom.hex(3)}", kind: "other", cnes: regulation_cnes) }
    let(:provider) { own_provider!(unit) }
    let(:performer) { doctor!(unit) }

    def oci!
      request = laudo_request!(kind: "oci", code: "0901010014")
      offer = CareOffer.find_by(care_provider: provider, target_code: "0901010014") ||
              offer!(provider: provider, target_type: "procedure", target_code: "0901010014", month: Date.new(2026, 11, 1), quantity: 10)
      result = CareRegulation::Authorize.call(request: request, offer_id: offer.id, version: request.version, by: regulator, apac: true)
      raise "autorização recusada: #{result.reason}" if result.failure?

      request.patient.update!(BillingHelpers::DEMOGRAPHICS)
      request.reload
    end

    def record!(request, code: "0301010072")
      Billing::Record.insert!(patient: request.patient, establishment: Billing::Establishment.for_unit(unit), professional: performer,
                              cbo_code: "225125", source: "manual", performed_on: Date.new(2026, 11, 12), sigtap_code: code,
                              quantity: 1, cid10: nil, character: "elective", recorded_by: performer).reload
    end

    def close!(request, outcome, at: Time.current) = request.update_columns(oci_outcome: outcome, oci_exit_reason: "12", oci_closed_at: at)
    def recalculated(procedure) = Billing::Recalculate.outcome(procedure, establishment: Billing::Establishment.for_unit(unit))

    it "secundário de OCI ativa → oci_secondary_active, não faturável" do
      procedure = record!(oci!)
      expect(Regulation::OciBlock.active?(procedure)).to be(true)
      expect(procedure).to have_attributes(billable: false)
      expect(procedure.blocking_reasons.last).to eq("oci_secondary_active")
      expect(recalculated(procedure)).to have_attributes(billable: false)
      expect(recalculated(procedure).reasons.last).to eq("oci_secondary_active")
    end

    it "OCI not_concluded → faturável (o bloqueio cai no recálculo); concluded segue fora do BPA-I" do
      request = oci!
      procedure = record!(request)
      blocked = recalculated(procedure)

      close!(request, "not_concluded")
      expect(Regulation::OciBlock.active?(procedure)).to be(false)
      freed = recalculated(procedure)
      expect(freed.reasons).to eq(blocked.reasons - %w[oci_secondary_active])
      expect(freed).to have_attributes(billable: true, reasons: [])
      Billing::Recalculate.call(procedure, establishment: Billing::Establishment.for_unit(unit))
      expect(procedure.reload).to have_attributes(billable: true, blocking_reasons: [])

      concluded = oci!
      kept = record!(concluded)
      close!(concluded, "concluded", at: Time.zone.local(2026, 11, 20, 10, 0)) # depois do realizado de 12/11
      expect(Regulation::OciBlock.active?(kept)).to be(true)
      expect(recalculated(kept).reasons).to include("oci_secondary_active")
    end

    # Onda final (item 2): a OCI concluded ocupa vaga só até o encerramento
    # (o dia do oci_closed_at no fuso da cidade). O realizado depois dele vai
    # ao BPA-I (a remessa só leva a OCI na competência do encerramento); o de
    # antes segue fora do BPA-I, na APAC.
    it "OCI concluded em novembro (validade nov–dez): a consulta de dezembro na mesma unidade é faturável; a de novembro segue bloqueada" do
      procedures = [ { "sigtap_code" => "0901010014", "role" => "principal", "quantity" => 1 },
                     { "sigtap_code" => "0204030030", "role" => "secondary", "quantity" => 1 },
                     { "sigtap_code" => "0301010072", "role" => "secondary", "quantity" => 2 } ]
      request = laudo_request!(kind: "oci", code: "0901010014", procedures: procedures)
      offer = offer!(provider: provider, target_type: "procedure", target_code: "0901010014", month: Date.new(2026, 11, 1), quantity: 10)
      expect(CareRegulation::Authorize.call(request: request, offer_id: offer.id, version: request.version, by: regulator, apac: true)).to be_ok
      request.patient.update!(BillingHelpers::DEMOGRAPHICS)
      record!(request.reload, code: "0204030030")
      november = record!(request)
      travel_to Time.zone.local(2026, 11, 20, 10, 0)
      closed = Regulation::CloseOci.call(request: request.reload, outcome: "concluded", exit_reason: "1.1", version: request.version,
                                         by: regulator)
      expect(closed).to be_ok
      expect(Regulation::OciBlock.active?(november.reload)).to be(true)
      expect(november.blocking_reasons).to include("oci_secondary_active")

      travel_to Time.zone.local(2026, 12, 3, 10, 0)
      establishment = Billing::Establishment.for_unit(unit)
      expect(Regulation::OciBlock.blocks_new?(patient: request.patient, sigtap_code: "0301010072", performed_on: Date.new(2026, 12, 3),
                                              establishment: establishment)).to be(false)
      december = Billing::Record.insert!(patient: request.patient, establishment: establishment, professional: performer, cbo_code: "225125",
                                         source: "manual", performed_on: Date.new(2026, 12, 3), sigtap_code: "0301010072", quantity: 1,
                                         cid10: nil, character: "elective", recorded_by: performer).reload
      expect(december).to have_attributes(billable: true, blocking_reasons: [])
      expect(Regulation::OciBlock.active?(december)).to be(false)
      expect(recalculated(december)).to have_attributes(billable: true, reasons: [])
      expect(Regulation::OciBlock.allocation(request.patient_id, "0301010072").values.flatten(1).map(&:first)).to eq([ november.id ])
      # O fechamento do dia: antes do encerramento (19/11) ainda bloqueia; no dia seguinte, não.
      expect(Regulation::OciBlock.blocks_new?(patient: request.patient, sigtap_code: "0301010072", performed_on: Date.new(2026, 11, 19),
                                              establishment: establishment)).to be(true)
      expect(Regulation::OciBlock.blocks_new?(patient: request.patient, sigtap_code: "0301010072", performed_on: Date.new(2026, 11, 21),
                                              establishment: establishment)).to be(false)
    end

    # Q69: o dia do encerramento (no fuso da cidade) fica DENTRO da vaga; o
    # dia seguinte já vai ao BPA-I. Encerrada às 23h30 de 20/11 (21/11 em UTC).
    it "Q69: a consulta no próprio dia do encerramento fica bloqueada; a do dia seguinte é faturável" do
      procedures = [ { "sigtap_code" => "0901010014", "role" => "principal", "quantity" => 1 },
                     { "sigtap_code" => "0204030030", "role" => "secondary", "quantity" => 1 },
                     { "sigtap_code" => "0301010072", "role" => "secondary", "quantity" => 3 } ]
      request = laudo_request!(kind: "oci", code: "0901010014", procedures: procedures)
      offer = offer!(provider: provider, target_type: "procedure", target_code: "0901010014", month: Date.new(2026, 11, 1), quantity: 10)
      expect(CareRegulation::Authorize.call(request: request, offer_id: offer.id, version: request.version, by: regulator, apac: true)).to be_ok
      request.patient.update!(BillingHelpers::DEMOGRAPHICS)
      record!(request.reload, code: "0204030030")
      record!(request)
      travel_to Time.zone.local(2026, 11, 20, 23, 30)
      closed = Regulation::CloseOci.call(request: request.reload, outcome: "concluded", exit_reason: "1.1", version: request.version,
                                         by: regulator)
      expect(closed).to be_ok
      expect(request.reload.oci_closed_at.utc.to_date).to eq(Date.new(2026, 11, 21))

      insert = lambda do |day|
        Billing::Record.insert!(patient: request.patient, establishment: Billing::Establishment.for_unit(unit), professional: performer,
                                cbo_code: "225125", source: "manual", performed_on: Date.new(2026, 11, day), sigtap_code: "0301010072",
                                quantity: 1, cid10: nil, character: "elective", recorded_by: performer).reload
      end
      same_day = insert.call(20)
      expect(same_day.blocking_reasons).to include("oci_secondary_active")
      expect(Regulation::OciBlock.active?(same_day)).to be(true)
      travel_to Time.zone.local(2026, 11, 21, 10, 0)
      next_day = insert.call(21)
      expect(next_day).to have_attributes(billable: true, blocking_reasons: [])
      expect(Regulation::OciBlock.active?(next_day)).to be(false)
    end

    # Fix round 1 (Q41; Portaria 1.640/2024, art. 12): uma ligação por
    # solicitado, mas o bloqueio do BPA-I cobre todo realizado do paciente com
    # o código de um secundário de OCI ativa, na validade, ligado ou não, até
    # a quantidade solicitada (pela ordem de realização).
    it "Q41: secundário de quantidade 2 e dois realizados → os dois fora do BPA-I; o 3º, além da quantidade, não" do
      procedures = [ { "sigtap_code" => "0901010014", "role" => "principal", "quantity" => 1 },
                     { "sigtap_code" => "0204030030", "role" => "secondary", "quantity" => 2 },
                     { "sigtap_code" => "0301010072", "role" => "secondary", "quantity" => 1 } ]
      request = laudo_request!(kind: "oci", code: "0901010014", procedures: procedures)
      offer = CareOffer.find_by(care_provider: provider, target_code: "0901010014") ||
              offer!(provider: provider, target_type: "procedure", target_code: "0901010014", month: Date.new(2026, 11, 1), quantity: 10)
      expect(CareRegulation::Authorize.call(request: request, offer_id: offer.id, version: request.version, by: regulator, apac: true)).to be_ok
      request.patient.update!(BillingHelpers::DEMOGRAPHICS)

      record = lambda do |day|
        Billing::Record.insert!(patient: request.patient, establishment: Billing::Establishment.for_unit(unit), professional: performer,
                                cbo_code: "225125", source: "manual", performed_on: Date.new(2026, 11, day), sigtap_code: "0204030030",
                                quantity: 1, cid10: nil, character: "elective", recorded_by: performer).reload
      end
      first = record.call(12)
      second = record.call(13)
      third = record.call(14)
      expect(first.regulation_authorization_id).to be_present
      expect([ second.regulation_authorization_id, third.regulation_authorization_id ]).to eq([ nil, nil ])
      expect([ first, second ].map(&:blocking_reasons)).to all(include("oci_secondary_active"))
      expect(third.blocking_reasons).not_to include("oci_secondary_active")
      expect([ first, second, third ].map { |p| Regulation::OciBlock.active?(p) }).to eq([ true, true, false ])
      expect(recalculated(second).reasons).to include("oci_secondary_active")
      expect(recalculated(third).reasons).not_to include("oci_secondary_active")
      # Fora da validade (202611..202612) não bloqueia.
      expect(Regulation::OciBlock.blocks_new?(patient: request.patient, sigtap_code: "0301010072", performed_on: Date.new(2027, 1, 4),
                                                      establishment: Billing::Establishment.for_unit(unit)))
        .to be(false)
      expect(Regulation::OciBlock.blocks_new?(patient: request.patient, sigtap_code: "0301010072", performed_on: Date.new(2026, 12, 4),
                                                      establishment: Billing::Establishment.for_unit(unit)))
        .to be(true)
    end

    # Fix round 2: duas OCIs ativas do mesmo paciente com o mesmo secundário
    # (validades sobrepostas) somam as vagas — nenhuma cobra o realizado que
    # cabe na outra.
    it "duas OCIs ativas com o secundário 0301010072 (qtd 1 cada) e dois realizados → os dois bloqueados; o 3º não" do
      first_oci = oci!
      citizen = Citizen.find_by!(patient_id: first_oci.patient_id)
      second_oci = laudo_request!(kind: "oci", code: "0901010014", citizen: citizen)
      offer = CareOffer.find_by!(care_provider: provider, target_code: "0901010014")
      expect(CareRegulation::Authorize.call(request: second_oci, offer_id: offer.id, version: second_oci.version, by: regulator,
                                            apac: true)).to be_ok
      expect(second_oci.reload.patient_id).to eq(first_oci.patient_id)

      record = lambda do |day|
        Billing::Record.insert!(patient: first_oci.patient, establishment: Billing::Establishment.for_unit(unit), professional: performer,
                                cbo_code: "225125", source: "manual", performed_on: Date.new(2026, 11, day), sigtap_code: "0301010072",
                                quantity: 1, cid10: nil, character: "elective", recorded_by: performer).reload
      end
      done = [ 12, 13, 14 ].map { |day| record.call(day) }
      expect(done.map { |p| p.blocking_reasons.include?("oci_secondary_active") }).to eq([ true, true, false ])
      expect(done.map { |p| Regulation::OciBlock.active?(p) }).to eq([ true, true, false ])
    end

    # Fix round 3: alocação simulada — cada realizado, pela ordem de
    # realização, ocupa uma vaga livre de uma OCI ativa cuja validade cobre a
    # data, preferindo a validade que termina antes. Validades só em parte
    # sobrepostas: A (202611..202612) e B (202612..202701), qtd 1 cada.
    def overlapping_ocis!
      first_oci = oci!
      citizen = Citizen.find_by!(patient_id: first_oci.patient_id)
      second_oci = laudo_request!(kind: "oci", code: "0901010014", citizen: citizen)
      december = offer!(provider: provider, target_type: "procedure", target_code: "0901010014", month: Date.new(2026, 12, 1), quantity: 10)
      authorized = CareRegulation::Authorize.call(request: second_oci, offer_id: december.id, version: second_oci.version, by: regulator,
                                                  apac: true)
      expect(authorized).to be_ok
      expect(authorized.payload.fetch(:authorization).reload)
        .to have_attributes(valid_from_competence: "202612", valid_until_competence: "202701")
      first_oci
    end

    def consult!(request, on, quantity: 1)
      Billing::Record.insert!(patient: request.patient, establishment: Billing::Establishment.for_unit(unit), professional: performer,
                              cbo_code: "225125", source: "manual", performed_on: on, sigtap_code: "0301010072", quantity: quantity,
                              cid10: nil, character: "elective", recorded_by: performer).reload
    end

    def blocked(list) = list.map { |p| p.blocking_reasons.include?("oci_secondary_active") }

    it "validades em parte sobrepostas (A nov–dez, B dez–jan): 3/11, 20/11, 5/12 → [bloqueado, não, bloqueado]" do
      request = overlapping_ocis!
      done = [ Date.new(2026, 11, 3), Date.new(2026, 11, 20), Date.new(2026, 12, 5) ].map { |on| consult!(request, on) }
      expect(blocked(done)).to eq([ true, false, true ])
      expect(done.map { |p| Regulation::OciBlock.active?(p) }).to eq([ true, false, true ])
    end

    it "validades em parte sobrepostas: 5/12 ocupa A (termina antes) e 5/1 cabe em B → [bloqueado, bloqueado]" do
      request = overlapping_ocis!
      done = [ Date.new(2026, 12, 5), Date.new(2027, 1, 5) ].map { |on| consult!(request, on) }
      expect(blocked(done)).to eq([ true, true ])
      expect(done.map { |p| Regulation::OciBlock.active?(p) }).to eq([ true, true ])
    end

    # Escolha documentada: o realizado de quantidade n ocupa até n vagas; se só
    # parte cabe, fica fora do BPA-I inteiro (a APAC é única: o excedente não
    # pode ir ao BPA-I em dobro).
    it "quantidade 2 contra uma vaga livre → bloqueado (parte cabe); o seguinte não" do
      request = oci!
      double = consult!(request, Date.new(2026, 11, 12), quantity: 2)
      after = consult!(request, Date.new(2026, 11, 13))
      expect(blocked([ double, after ])).to eq([ true, false ])
      expect([ double, after ].map { |p| Regulation::OciBlock.active?(p) }).to eq([ true, false ])
    end

    # Q42: o ligado a OCI encerrada not_concluded segue em BPA-I e não ocupa a vaga de outra OCI ativa.
    it "Q42: OCI A not_concluded com o secundário ligado + OCI B ativa → o de A faturável; a vaga de B fica para o seguinte" do
      first_oci = oci!
      citizen = Citizen.find_by!(patient_id: first_oci.patient_id)
      travel_to(now + 1.minute) # A pedida antes: a ligação vai ao pedido mais antigo (sem empate de requested_at)
      second_oci = laudo_request!(kind: "oci", code: "0901010014", citizen: citizen)
      offer = CareOffer.find_by!(care_provider: provider, target_code: "0901010014")
      expect(CareRegulation::Authorize.call(request: second_oci, offer_id: offer.id, version: second_oci.version, by: regulator,
                                            apac: true)).to be_ok
      linked = consult!(first_oci, Date.new(2026, 11, 12))
      expect(first_oci.requested_procedures.reload.find { |r| r.sigtap_code == "0301010072" }.performed_procedure_id).to eq(linked.id)

      close!(first_oci, "not_concluded")
      expect(Regulation::OciBlock.active?(linked)).to be(false)
      expect(recalculated(linked)).to have_attributes(billable: true, reasons: [])
      later = consult!(first_oci, Date.new(2026, 11, 20))
      expect(later.blocking_reasons).to include("oci_secondary_active")
      expect(Regulation::OciBlock.active?(later)).to be(true)
    end

    # Q45 (fix round 1 da Task 12): só a unidade executante da OCI ocupa vaga;
    # o secundário feito em outra unidade própria vai ao BPA-I dela.
    it "Q45: secundário realizado em outra unidade própria → faturável no BPA-I, sem ocupar a vaga" do
      request = oci!
      other = create_unit("Outra #{SecureRandom.hex(3)}", kind: "other", cnes: regulation_cnes)
      own_provider!(other)
      there = Billing::Establishment.for_unit(other)
      expect(Regulation::OciBlock.blocks_new?(patient: request.patient, sigtap_code: "0301010072", performed_on: Date.new(2026, 11, 12),
                                              establishment: there)).to be(false)
      elsewhere = Billing::Record.insert!(patient: request.patient, establishment: there, professional: doctor!(other), cbo_code: "225125",
                                          source: "manual", performed_on: Date.new(2026, 11, 12), sigtap_code: "0301010072", quantity: 1,
                                          cid10: nil, character: "elective", recorded_by: performer).reload
      expect(elsewhere).to have_attributes(billable: true, blocking_reasons: [])
      expect(Regulation::OciBlock.active?(elsewhere)).to be(false)
      here = record!(request)
      expect(here.blocking_reasons).to include("oci_secondary_active")
      expect(Regulation::OciBlock.active?(elsewhere.reload)).to be(false)
    end

    it "procedimento sem ligação, principal ou de pedido não-OCI nunca bloqueia" do
      loose = Billing::Record.insert!(patient: regulation_patient!(exam_seq!).first, establishment: Billing::Establishment.for_unit(unit),
                                      professional: performer, cbo_code: "225125", source: "manual", performed_on: Date.new(2026, 11, 12),
                                      sigtap_code: "0301010072", quantity: 1, cid10: nil, character: "elective", recorded_by: performer)
      expect(Regulation::OciBlock.active?(loose)).to be(false)
      expect(loose.blocking_reasons).not_to include("oci_secondary_active")
    end
  end
end
