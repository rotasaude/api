require "rails_helper"

# Módulo 26b, Task 10 (contrato §6–§7; Q9, Q10, Q23; Valor 9; pré-voo A-c7,
# A-c8, A-c9, A-n6, A-n7, N-n10): o procedimento realizado na unidade do
# prestador `own` liga-se sozinho (Billing::Record.insert!) ao solicitado do
# pedido por laudo do paciente, dentro da validade da autorização vigente
# (viva, issued ou awaiting_review); a reserva de teto migra para a
# competência do realizado (Reservations.move!: linha pela mesma regra, com
# saldo; senão fica, com reservation_mismatch); a AIH fecha a validade no
# principal realizado (Validity.close_aih!).
RSpec.describe "Regulation::PerformedLink", type: :model do
  include ActiveSupport::Testing::TimeHelpers

  let(:now) { Time.zone.local(2026, 11, 10, 10, 0) }

  before do
    travel_to now
    apac_city!
    city_profile!.update!(ibge_code: "4106902")
  end

  let(:regulator) { apac_regulator! }
  let(:unit) { create_unit("Policlínica #{SecureRandom.hex(3)}", kind: "other", cnes: regulation_cnes) }
  let(:provider) { own_provider!(unit) }
  let(:establishment) { Billing::Establishment.for_unit(unit) }
  let(:performer) { doctor!(unit) }

  def oci_line!(competence: "202611", amount_cents: 500_000)
    fpo_line!(provider: provider, code: "0901010014", financing: "faec", faec_program: "040086", amount_cents: amount_cents,
              competence: competence)
  end

  # Pedido por laudo autorizado no prestador próprio (Authorize, caminho real).
  def authorized!(kind: "oci", code: "0901010014", month: Date.new(2026, 11, 1))
    request = laudo_request!(kind: kind, code: code)
    offer = CareOffer.find_by(care_provider: provider, target_type: "procedure", target_code: code, month: month) ||
            offer!(provider: provider, target_type: "procedure", target_code: code, month: month, quantity: 10)
    result = CareRegulation::Authorize.call(request: request, offer_id: offer.id, version: request.version, by: regulator, apac: true)
    raise "autorização recusada: #{result.reason}" if result.failure?

    [ request.reload, result.payload.fetch(:authorization).reload ]
  end

  def record!(request, code:, on: Date.new(2026, 11, 12), patient: request.patient, establishment: self.establishment)
    Billing::Record.insert!(patient: patient, establishment: establishment, professional: performer, cbo_code: "225125",
                            source: "manual", performed_on: on, sigtap_code: code, quantity: 1, cid10: nil, character: "elective",
                            recorded_by: performer)
  end

  def link(request, code:, on: Date.new(2026, 11, 12), patient: request.patient, establishment: self.establishment)
    Regulation::PerformedLink.for(patient: patient, establishment: establishment, sigtap_code: code, performed_on: on)
  end

  def requested(request, code) = request.requested_procedures.reload.find { |row| row.sigtap_code == code }
  def live(request) = Regulation::Reservations.live_for(request).to_a
  def payloads(name) = DomainEvent.where(name: name).order(:occurred_at).map(&:payload)
  def json_authorization(request) = CareRegulation::Json.request(request.reload).fetch(:authorization)

  describe "OCI emitida no prestador próprio" do
    before do
      oci_line!
      number_range!(kind: "apac", fifth_digit: "7")
    end

    it "consulta 0301010072 registrada na unidade do prestador para o paciente da OCI emitida liga e marca o secundário" do
      request, authorization = authorized!
      expect(authorization).to have_attributes(stage: "issued", number: be_present)
      expect(link(request, code: "0301010072")).to eq(requested(request, "0301010072"))

      procedure = record!(request, code: "0301010072")
      expect(procedure.reload).to have_attributes(regulation_authorization_id: authorization.id,
                                                  authorization_number: authorization.number)
      expect(requested(request, "0301010072"))
        .to have_attributes(performed_at: Date.new(2026, 11, 12), performed_source: "performed_procedure",
                            performed_procedure_id: procedure.id, performed_by_user_id: nil)
      # Secundário de OCI ainda em andamento: fora do BPA-I (vai na APAC da OCI, Q23).
      expect(procedure).to have_attributes(billable: false)
      expect(procedure.blocking_reasons).to include("oci_secondary_active")
      expect(Regulation::OciBlock.active?(procedure)).to be(true)
      # A-c9: o procedimento realizado diz a autorização ligada e o número.
      expect(Billing::Json.procedure(procedure.reload))
        .to include(authorization_number: authorization.number, regulation_authorization_id: authorization.id)
      # A mesma competência da reserva: nada migra.
      expect(live(request).sole.competence).to eq("202611")
      expect(payloads("fpo_reservation.moved")).to be_empty
    end

    it "outra unidade, outro paciente, código não solicitado, fora da validade ou já realizado → nil (e grava sem ligar)" do
      request, = authorized!
      other_unit = Billing::Establishment.for_unit(create_unit("Outra #{SecureRandom.hex(3)}", kind: "other", cnes: regulation_cnes))
      other_patient = regulation_patient!(exam_seq!).first
      expect(link(request, code: "0301010072", establishment: other_unit)).to be_nil
      expect(link(request, code: "0301010072", patient: other_patient)).to be_nil
      expect(link(request, code: "0301010048")).to be_nil
      # Validade 202611..202612 (Q22): antes e depois ficam fora.
      expect(link(request, code: "0301010072", on: Date.new(2026, 10, 30))).to be_nil
      expect(link(request, code: "0301010072", on: Date.new(2027, 1, 4))).to be_nil
      expect(link(request, code: "0301010072", on: Date.new(2026, 12, 31))).to eq(requested(request, "0301010072"))

      first = record!(request, code: "0301010072")
      expect(link(request, code: "0301010072")).to be_nil
      again = record!(request, code: "0301010072", on: Date.new(2026, 11, 13))
      expect(again.reload).to have_attributes(regulation_authorization_id: nil, authorization_number: nil)
      expect(again.blocking_reasons).not_to include("oci_secondary_active")
      expect(requested(request, "0301010072").performed_procedure_id).to eq(first.id)

      elsewhere = record!(request, code: "0204030030", establishment: other_unit)
      expect(elsewhere.reload.regulation_authorization_id).to be_nil
      expect(requested(request, "0204030030").performed_at).to be_nil
    end

    it "autorização liberada → nil" do
      request, authorization = authorized!
      cancelled = CareRegulation::Decide.call(request: request, decision: "cancel", reason: "Paciente mudou de cidade",
                                              version: request.version, by: regulator)
      expect(cancelled).to be_ok
      expect(authorization.reload.released_at).to be_present
      expect(link(request.reload, code: "0301010072")).to be_nil
      expect(record!(request, code: "0301010072").reload.regulation_authorization_id).to be_nil
    end

    it "realizado no mês seguinte com linha e saldo → reserva movida, a antiga com moved_to_reservation_id" do
      request, authorization = authorized!
      old = live(request).sole
      december = oci_line!(competence: "202612")
      travel_to Time.zone.local(2026, 12, 5, 10, 0)

      record!(request, code: "0204030030", on: Date.new(2026, 12, 3))
      fresh = live(request).sole
      expect(fresh).to have_attributes(regulation_authorization_id: authorization.id, fpo_line_id: december.id, competence: "202612",
                                       cents: old.cents, quantity: old.quantity)
      expect(old.reload).to have_attributes(moved_to_reservation_id: fresh.id, released_at: nil)
      expect(Regulation::Reservations.balance(december)).to eq(500_000 - old.cents)
      expect(Regulation::Reservations.balance(old.fpo_line)).to eq(500_000)
      expect(payloads("fpo_reservation.moved"))
        .to eq([ { "fpo_reservation_id" => fresh.id, "from_reservation_id" => old.id,
                   "regulation_authorization_id" => authorization.id } ])
      expect(json_authorization(request)).to include(reserved_cents: old.cents, reservation_mismatch: false)
      expect(json_authorization(request).fetch(:fpo_line)).to include(id: december.id)

      # Um realizado de mês anterior registrado depois não faz a reserva voltar.
      record!(request, code: "0301010072", on: Date.new(2026, 11, 28))
      expect(live(request).sole.id).to eq(fresh.id)
    end

    it "sem linha (ou sem saldo) na competência nova → a reserva fica, com reservation_mismatch" do
      request, = authorized!
      other_request, = authorized!
      kept = live(request).sole
      other_kept = live(other_request).sole
      travel_to Time.zone.local(2026, 12, 5, 10, 0)

      record!(request, code: "0204030030", on: Date.new(2026, 12, 3))
      expect(live(request)).to eq([ kept ])
      expect(kept.reload.moved_to_reservation_id).to be_nil
      expect(payloads("fpo_reservation.moved")).to be_empty
      expect(json_authorization(request)).to include(reservation_mismatch: true)

      short = oci_line!(competence: "202612", amount_cents: 1_000)
      record!(other_request, code: "0204030030", on: Date.new(2026, 12, 3))
      expect(live(other_request)).to eq([ other_kept ])
      expect(Regulation::Reservations.balance(short)).to eq(1_000)
      expect(json_authorization(other_request)).to include(reservation_mismatch: true)
    end
  end

  it "AIH: o principal realizado em 202612 fecha valid_until em 202703" do
    number_range!(kind: "aih", fifth_digit: "5")
    request, authorization = authorized!(kind: "aih", code: "0407030026")
    expect(authorization.valid_until_competence).to be_nil
    travel_to Time.zone.local(2026, 12, 20, 10, 0)

    procedure = record!(request, code: "0407030026", on: Date.new(2026, 12, 18))
    expect(procedure.reload.regulation_authorization_id).to eq(authorization.id)
    expect(authorization.reload).to have_attributes(valid_from_competence: "202611", valid_until_competence: "202703")
  end

  # Fix round 1 (Q40): na AIH a reserva segue o PRINCIPAL realizado; só sem
  # ele, o realizado mais recente. O Json (reservation_mismatch) concorda.
  it "Q40 AIH: principal realizado e secundário na competência seguinte → a reserva fica na competência do principal" do
    number_range!(kind: "aih", fifth_digit: "5")
    %w[202611 202612 202701].each do |competence|
      fpo_line!(provider: provider, code: "0407030026", financing: "mac", amount_cents: 1_000_000, competence: competence)
    end
    request = laudo_request!(kind: "aih", code: "0407030026")
    # Secundário gravado direto (o recorte SIGTAP não tem compatível da AIH): o que se prova é a regra da reserva.
    RegulationRequestedProcedure.create!(regulation_request: request, role: "secondary", sigtap_code: "0204030030", quantity: 1)
    offer = offer!(provider: provider, target_type: "procedure", target_code: "0407030026", month: Date.new(2026, 11, 1), quantity: 10)
    authorized = CareRegulation::Authorize.call(request: request, offer_id: offer.id, version: request.version, by: regulator, apac: true)
    expect(authorized).to be_ok
    authorization = authorized.payload.fetch(:authorization).reload
    expect(live(request).sole.competence).to eq("202611")

    travel_to Time.zone.local(2027, 1, 12, 10, 0)
    record!(request, code: "0407030026", on: Date.new(2026, 12, 18))
    expect(live(request).sole.competence).to eq("202612")
    secondary = record!(request, code: "0204030030", on: Date.new(2027, 1, 10))
    expect(secondary.reload.regulation_authorization_id).to eq(authorization.id)
    expect(live(request).sole.competence).to eq("202612")
    expect(payloads("fpo_reservation.moved").size).to eq(1)
    expect(json_authorization(request)).to include(reservation_mismatch: false)
  end

  # A-c8 (A8): no modo "depois" o realizado liga-se à autorização ainda sem
  # número (awaiting_review); o número da revisão é lido pela ligação — o
  # performed_procedures não muda depois do INSERT (a guarda fica intacta).
  it "awaiting_review: liga sem número; depois da emissão o BPA-I e o Json leem o número pela autorização" do
    RegulationApacSetting.current.update!(authorization_moment: "after", version: 2)
    oci_line!
    number_range!(kind: "apac", fifth_digit: "7")
    request, authorization = authorized!
    expect(authorization).to have_attributes(stage: "awaiting_review", number: nil)

    procedure = record!(request, code: "0301010072")
    expect(procedure.reload).to have_attributes(regulation_authorization_id: authorization.id, authorization_number: nil)
    expect(procedure.billing_authorization_number).to be_nil

    reviewed = Regulation::ReviewAuthorization.call(authorization: authorization, decision: "issue", reason: nil,
                                                    version: request.reload.version, by: apac_regulator!)
    expect(reviewed).to be_ok
    number = authorization.reload.number
    expect(number).to match(/\A\d{13}\z/)
    reloaded = PerformedProcedure.find(procedure.id)
    expect(reloaded.authorization_number).to be_nil
    expect(reloaded.billing_authorization_number).to eq(number)
    expect(Billing::Json.procedure(reloaded)).to include(authorization_number: number, regulation_authorization_id: authorization.id)
  end
end
