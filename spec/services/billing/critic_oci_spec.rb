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

    def close!(request, outcome) = request.update_columns(oci_outcome: outcome, oci_exit_reason: "12", oci_closed_at: Time.current)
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
      close!(concluded, "concluded")
      expect(Regulation::OciBlock.active?(kept)).to be(true)
      expect(recalculated(kept).reasons).to include("oci_secondary_active")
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
      expect(Regulation::OciBlock.blocks_new?(patient: request.patient, sigtap_code: "0301010072", performed_on: Date.new(2027, 1, 4)))
        .to be(false)
      expect(Regulation::OciBlock.blocks_new?(patient: request.patient, sigtap_code: "0301010072", performed_on: Date.new(2026, 12, 4)))
        .to be(true)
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
