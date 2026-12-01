require "rails_helper"

# Módulo 26b, Task 11 (contrato §6; Q7, Q23, Q41, Q42): o encerramento da OCI.
# `outcome` concluded | not_concluded e `exit_reason` de oci_exit_reasons.yml
# nos dois; concluded exige dois secundários realizados, um deles consulta
# (oci_consultation_codes.yml); not_concluded devolve a reserva de teto. Nos
# dois, os realizados do paciente com os códigos dos secundários, em
# competência aberta, são recalculados (a simulação de vagas do OciBlock
# move vagas entre validades). Nenhuma recusa grava nada (Q9).
RSpec.describe "Regulation::CloseOci", type: :model do
  include ActiveSupport::Testing::TimeHelpers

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

  def oci!(procedures: nil, citizen: nil, month: Date.new(2026, 11, 1))
    request = laudo_request!(kind: "oci", code: "0901010014", procedures: procedures, citizen: citizen)
    offer = CareOffer.find_by(care_provider: provider, target_code: "0901010014", month: month) ||
            offer!(provider: provider, target_type: "procedure", target_code: "0901010014", month: month, quantity: 10)
    result = CareRegulation::Authorize.call(request: request, offer_id: offer.id, version: request.version, by: regulator, apac: true)
    raise "autorização recusada: #{result.reason}" if result.failure?

    request.patient.update!(BillingHelpers::DEMOGRAPHICS)
    request.reload
  end

  def record!(request, code: "0301010072", on: Date.new(2026, 11, 12), at: unit)
    Billing::Record.insert!(patient: request.patient, establishment: Billing::Establishment.for_unit(at), professional: doctor!(at),
                            cbo_code: "225125", source: "manual", performed_on: on, sigtap_code: code,
                            quantity: 1, cid10: nil, character: "elective", recorded_by: performer).reload
  end

  # Marca à mão, direto na linha (o caminho real é o Regulation::MarkPerformed).
  def performed!(request, code)
    request.requested_procedures.find_by!(sigtap_code: code)
           .update_columns(performed_at: Date.new(2026, 11, 9), performed_source: "manual", performed_by_user_id: regulator.id)
  end

  def close(request, outcome: "concluded", exit_reason: "1.1", version: request.reload.version, by: regulator)
    Regulation::CloseOci.call(request: request, outcome: outcome, exit_reason: exit_reason, version: version, by: by)
  end

  def live(request) = Regulation::Reservations.live_for(request).to_a
  def payloads(name) = DomainEvent.where(name: name).order(:occurred_at).map(&:payload)
  def oci_blocked?(procedure) = procedure.reload.blocking_reasons.include?("oci_secondary_active")

  def untouched!(request, version)
    expect(request.reload).to have_attributes(oci_outcome: nil, oci_exit_reason: nil, oci_closed_at: nil, version: version)
    expect(DomainEvent.where(name: "oci.closed")).to be_empty
  end

  it "concluded com os dois secundários e a consulta grava e publica; a reserva fica" do
    request = oci!
    exam = record!(request, code: "0204030030")
    consultation = record!(request)
    version = request.reload.version
    # Onda final (item 2): encerrada depois dos realizados (12/11); a vaga vai até o encerramento.
    travel_to Time.zone.local(2026, 11, 20, 10, 0)

    result = close(request, exit_reason: "1.2")
    expect(result).to be_ok
    expect(request.reload).to have_attributes(oci_outcome: "concluded", oci_exit_reason: "1.2", version: version + 1, status: "authorized")
    expect(request.oci_closed_at).to be_within(1.second).of(Time.current)
    expect(payloads("oci.closed")).to eq([ { "regulation_request_id" => request.id, "user_id" => regulator.id } ])
    expect(live(request).size).to eq(1)
    # Concluded: vai na APAC da OCI (Q23); os secundários seguem fora do BPA-I.
    expect([ oci_blocked?(exam), oci_blocked?(consultation) ]).to eq([ true, true ])
  end

  it "concluded com um secundário → oci_needs_two_secondaries; sem a consulta → oci_needs_consultation; nada gravado" do
    request = oci!
    performed!(request, "0301010072")
    version = request.reload.version
    expect(close(request).reason).to eq(:oci_needs_two_secondaries)
    untouched!(request, version)

    procedures = [ { "sigtap_code" => "0901010014", "role" => "principal", "quantity" => 1 },
                   { "sigtap_code" => "0204030030", "role" => "secondary", "quantity" => 1 },
                   { "sigtap_code" => "0205020097", "role" => "secondary", "quantity" => 1 },
                   { "sigtap_code" => "0301010072", "role" => "secondary", "quantity" => 1 } ]
    other = oci!(procedures: procedures)
    performed!(other, "0204030030")
    performed!(other, "0205020097")
    other_version = other.reload.version
    expect(close(other).reason).to eq(:oci_needs_consultation)
    untouched!(other, other_version)
    expect(live(other).size).to eq(1)
  end

  it "exit_reason 2.6 ou ausente → path exit_reason, nos dois outcome; outcome e versão inválidos → path" do
    request = oci!
    version = request.reload.version
    %w[concluded not_concluded].each do |outcome|
      [ "2.6", nil, "", 11, "11" ].each do |reason|
        result = close(request, outcome: outcome, exit_reason: reason)
        expect([ result.reason, result.details ]).to eq([ :invalid_request, { path: "exit_reason" } ]), "#{outcome} #{reason.inspect}"
      end
    end
    [ nil, "closed", "" ].each do |outcome|
      expect(close(request, outcome: outcome).details).to eq(path: "outcome")
    end
    expect(close(request, version: "1").details).to eq(path: "version")
    untouched!(request, version)
  end

  it "not_concluded devolve a reserva e o secundário volta ao BPA-I no recálculo" do
    request = oci!
    consultation = record!(request)
    expect(oci_blocked?(consultation)).to be(true)
    reservation = live(request).sole

    expect(close(request, outcome: "not_concluded", exit_reason: "4.1")).to be_ok
    expect(request.reload).to have_attributes(oci_outcome: "not_concluded", oci_exit_reason: "4.1")
    expect(live(request)).to be_empty
    expect(reservation.reload.released_at).to be_present
    expect(payloads("fpo_reservation.released").map { |p| p["fpo_reservation_id"] }).to eq([ reservation.id ])
    expect(consultation.reload).to have_attributes(billable: true, blocking_reasons: [])
  end

  # Ruling do controlador (Q42): o recálculo é de todo realizado do paciente
  # com o código dos secundários, em competência aberta, não só os da validade.
  # A (nov–dez) e B (dez–jan), qtd 1 cada de 0301010072. Q45 (fix round 1 da
  # Task 12): X (3/11, outra unidade) não ocupa vaga — vai ao BPA-I dela desde
  # a gravação; Pa (5/12, ligado a A) ocupa A; Pc (5/1, ligado a B) ocupa B.
  # A not_concluded: Pa vira BPA-I (Q42) e Pc segue na vaga de B.
  it "not_concluded torna faturáveis os ligados; o de outra unidade nunca ocupou vaga (Q45)" do
    first_oci = oci!
    citizen = Citizen.find_by!(patient_id: first_oci.patient_id)
    travel_to(now + 1.minute) # A pedida antes: a ligação vai ao pedido mais antigo
    second_oci = oci!(citizen: citizen, month: Date.new(2026, 12, 1))
    expect(second_oci.current_authorization).to have_attributes(valid_from_competence: "202612", valid_until_competence: "202701")
    elsewhere = create_unit("Outra #{SecureRandom.hex(3)}", kind: "other", cnes: regulation_cnes)

    loose = record!(first_oci, on: Date.new(2026, 11, 3), at: elsewhere)
    linked_a = record!(first_oci, on: Date.new(2026, 12, 5))
    linked_b = record!(first_oci, on: Date.new(2027, 1, 5))
    expect(linked_a.regulation_authorization_id).to eq(first_oci.current_authorization.id)
    expect(linked_b.regulation_authorization_id).to eq(second_oci.current_authorization.id)
    expect([ loose, linked_a, linked_b ].map { |p| oci_blocked?(p) }).to eq([ false, true, true ])
    expect(loose.billable).to be(true)

    expect(close(first_oci, outcome: "not_concluded", exit_reason: "1.4")).to be_ok
    expect([ loose, linked_a, linked_b ].map { |p| oci_blocked?(p) }).to eq([ false, false, true ])
    expect([ loose, linked_a ].map { |p| p.reload.billable }).to eq([ true, true ])
  end

  it "vencida (hoje depois da validade) encerra" do
    request = oci!
    expect(request.current_authorization.valid_until_competence).to eq("202612")
    travel_to Time.zone.local(2027, 1, 15, 9, 0)
    expect(close(request, outcome: "not_concluded", exit_reason: "1.5")).to be_ok
    expect(request.reload.oci_outcome).to eq("not_concluded")
  end

  it "encerrar duas vezes → invalid_transition; versão velha → stale_version; pedido não-OCI ou não autorizado → invalid_transition" do
    request = oci!
    stale = request.reload.version
    expect(close(request, version: stale - 1).reason).to eq(:stale_version)
    expect(close(request, outcome: "not_concluded")).to be_ok
    expect(close(request, outcome: "not_concluded").reason).to eq(:invalid_transition)
    expect(payloads("oci.closed").size).to eq(1)

    pending = laudo_request!(kind: "oci", code: "0901010014")
    pending_version = pending.reload.version
    expect(close(pending, outcome: "not_concluded").reason).to eq(:invalid_transition)
    expect(pending.reload).to have_attributes(oci_outcome: nil, version: pending_version)
  end

  # Q43 (c): encerrada a OCI, as decisões do 26a falta (missed) e cancelar →
  # invalid_transition, sem gravar nada (Q9). (d): o not_concluded devolve a
  # reserva pelo ponto único (Reservations.release!) — coberto acima.
  describe "Q43: decisões do 26a depois do encerramento" do
    let(:reason) { "Paciente desistiu do acompanhamento na unidade" }

    def cancel(request) = CareRegulation::Decide.call(request: request, decision: "cancel", reason: reason, version: request.reload.version,
                                                      by: regulator)

    it "cancelar a OCI encerrada (concluded ou not_concluded) → invalid_transition, nada gravado" do
      request = oci!
      expect(close(request, outcome: "not_concluded", exit_reason: "1.4")).to be_ok
      other = oci!
      performed!(other, "0204030030")
      performed!(other, "0301010072")
      expect(close(other)).to be_ok

      [ request, other ].each do |closed|
        version = closed.reload.version
        authorization = closed.current_authorization
        expect(cancel(closed).reason).to eq(:invalid_transition)
        expect(closed.reload).to have_attributes(status: "authorized", version: version)
        expect(authorization.reload.released_at).to be_nil
      end
      expect(DomainEvent.where(name: "regulation_request.cancelled")).to be_empty
    end

    # Fix round 1 da Task 12 (Q43 c, rede própria): a falta e o encerramento do
    # 17 depois do encerramento da OCI só fecham o pedido de agendamento; nada
    # muda no pedido nem na reserva.
    it "rede própria: OCI concluded, falta (no_show) e dispensa no 17 → situação e reserva intactas" do
      request = oci!
      performed!(request, "0204030030")
      performed!(request, "0301010072")
      appointment_request = AppointmentRequest.find(request.appointment_request_id)
      appointment = schedule_regulated!(appointment_request, at: 2.days.from_now.change(hour: 9))
      sync = -> { CareRegulation::AppointmentSync.call(appointment_request_id: appointment_request.id) }
      expect(sync.call).to eq("scheduled")
      expect(close(request)).to be_ok
      before = request.reload.attributes.slice("status", "misses", "version", "oci_outcome")
      events = request.events.count
      reservation = live(request).sole

      no_show!(appointment)
      expect(sync.call).to eq(:unchanged)
      expect(request.reload.attributes.slice("status", "misses", "version", "oci_outcome")).to eq(before)
      expect(request.events.count).to eq(events)
      expect(appointment_request.reload).to have_attributes(status: "closed", closed_reason: "dismissed")
      expect(reservation.reload.released_at).to be_nil
      expect(request.current_authorization.released_at).to be_nil

      other = oci!
      performed!(other, "0204030030")
      performed!(other, "0301010072")
      expect(close(other)).to be_ok
      other_appointment = AppointmentRequest.find(other.appointment_request_id)
      expect(AppointmentRequests::Dismiss.call(request: other_appointment, reason: "Paciente mudou de município",
                                               health_unit_id: other_appointment.target_unit_id, by: reception!)).to be_ok
      other_before = other.reload.attributes.slice("status", "misses", "version")
      expect(CareRegulation::AppointmentSync.call(appointment_request_id: other_appointment.id)).to eq(:unchanged)
      expect(other.reload.attributes.slice("status", "misses", "version")).to eq(other_before)
      expect(live(other).size).to eq(1)
      expect(other.current_authorization.released_at).to be_nil
    end

    # Fix round 2 (Q43 c): todo alvo do AppointmentSync passa pelo closed_oci!.
    def closed_scheduled_oci!
      request = oci!
      performed!(request, "0204030030")
      performed!(request, "0301010072")
      appointment_request = AppointmentRequest.find(request.appointment_request_id)
      appointment = schedule_regulated!(appointment_request, at: 2.days.from_now.change(hour: 9))
      expect(CareRegulation::AppointmentSync.call(appointment_request_id: appointment_request.id)).to eq("scheduled")
      expect(close(request)).to be_ok
      [ request.reload, appointment_request, appointment ]
    end

    def snapshot(request) = request.reload.attributes.slice("status", "misses", "version", "oci_outcome", "scheduled_at")

    it "falta e remarcação antes do sync na OCI encerrada → nenhuma falta contada, situação e reserva intactas" do
      request, appointment_request, appointment = closed_scheduled_oci!
      before = snapshot(request)
      events = request.events.count
      reservation = live(request).sole

      no_show!(appointment)
      schedule_regulated!(appointment_request, at: 2.days.from_now.change(hour: 9)) # remarcada antes do job
      expect(CareRegulation::AppointmentSync.call(appointment_request_id: appointment_request.id)).to eq(:unchanged)
      expect(snapshot(request)).to eq(before)
      expect(request.events.count).to eq(events)
      expect(reservation.reload.released_at).to be_nil
      expect(live(request).size).to eq(1)
    end

    it "atendimento (completed) e expiração (authorized) na OCI encerrada → situação intacta" do
      request, appointment_request, appointment = closed_scheduled_oci!
      before = snapshot(request)
      check_in_regulated!(appointment)
      expect(CareRegulation::AppointmentSync.call(appointment_request_id: appointment_request.id)).to eq(:unchanged)
      expect(snapshot(request)).to eq(before)

      other, other_appointment_request, other_appointment = closed_scheduled_oci!
      other_before = snapshot(other)
      expire!(other_appointment)
      expect(CareRegulation::AppointmentSync.call(appointment_request_id: other_appointment_request.id)).to eq(:unchanged)
      expect(snapshot(other)).to eq(other_before)
      expect(other_appointment_request.reload.status).to eq("open") # sem falta: o pedido de agendamento fica com o 17
      expect(live(other).size).to eq(1)
    end

    # Onda final (item 8): o agendamento externo também respeita a OCI encerrada.
    it "agendar a OCI encerrada no prestador externo → invalid_transition, nada muda" do
      contracted = external_provider!
      fpo_line!(provider: contracted, code: "0901010014", financing: "faec", faec_program: "040086", amount_cents: 500_000)
      request = laudo_request!(kind: "oci", code: "0901010014")
      offer = offer!(provider: contracted, target_type: "procedure", target_code: "0901010014", month: Date.new(2026, 11, 1), quantity: 10)
      authorized = CareRegulation::Authorize.call(request: request, offer_id: offer.id, version: request.version, by: regulator, apac: true)
      raise "autorização recusada: #{authorized.reason}" if authorized.failure?
      expect(close(request, outcome: "not_concluded", exit_reason: "1.4")).to be_ok
      version = request.reload.version

      scheduled = CareRegulation::ScheduleExternal.call(request: request, at: (now + 1.day).iso8601, place: "Clínica contratada",
                                                        notes: nil, version: version, by: regulator)
      expect(scheduled.reason).to eq(:invalid_transition)
      expect(request.reload).to have_attributes(status: "authorized", scheduled_at: nil, version: version)
      expect(request.events.where(status: "scheduled")).to be_empty
    end

    it "falta (missed) e cancelar a OCI encerrada no prestador externo agendado → invalid_transition" do
      contracted = external_provider!
      fpo_line!(provider: contracted, code: "0901010014", financing: "faec", faec_program: "040086", amount_cents: 500_000)
      request = laudo_request!(kind: "oci", code: "0901010014")
      offer = offer!(provider: contracted, target_type: "procedure", target_code: "0901010014", month: Date.new(2026, 11, 1), quantity: 10)
      authorized = CareRegulation::Authorize.call(request: request, offer_id: offer.id, version: request.version, by: regulator, apac: true)
      raise "autorização recusada: #{authorized.reason}" if authorized.failure?

      scheduled = CareRegulation::ScheduleExternal.call(request: request.reload, at: (now - 1.day).iso8601, place: "Clínica contratada",
                                                        notes: nil, version: request.version, by: regulator)
      raise "agendamento recusado: #{scheduled.reason}" if scheduled.failure?
      expect(close(request, outcome: "not_concluded", exit_reason: "1.4")).to be_ok
      version = request.reload.version

      missed = CareRegulation::RecordOutcome.call(request: request, result: "missed", version: version, by: regulator)
      expect(missed.reason).to eq(:invalid_transition)
      expect(cancel(request).reason).to eq(:invalid_transition)
      expect(request.reload).to have_attributes(status: "scheduled", misses: 0, version: version)
      expect(request.events.where(status: %w[missed cancelled])).to be_empty
    end
  end
end
