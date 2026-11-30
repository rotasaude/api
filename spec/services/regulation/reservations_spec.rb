require "rails_helper"

# Módulo 26b, Task 8 (contrato §4; Q9; Valor 8; pré-voo B2, A-n5): a reserva
# viva de teto da FPO — reservar, devolver e passar à reautorização — e o
# saldo da linha (amount_cents − Σ cents das vivas). Eventos só com ids.
RSpec.describe Regulation::Reservations, type: :model do
  include ActiveSupport::Testing::TimeHelpers

  let(:now) { Time.zone.local(2026, 11, 10, 10, 0) }

  before do
    travel_to now
    regulation_city!
  end

  let(:provider) { external_provider! }
  let(:offer) { offer!(provider: provider) }
  let(:line) { fpo_line!(provider: provider, code: "03", level: "group", amount_cents: 100_000) }
  let(:request) { regulation_request! }

  # Autorização gravada direto (o Authorize do 26a, sem o 26b): o que se prova aqui é a reserva.
  def authorization!(of: request)
    RegulationAuthorization.create!(regulation_request: of, care_offer: offer, month: offer.month, authorized_by_user: care_regulator!)
  end

  def reserve!(authorization, cents: 30_000)
    described_class.reserve!(authorization: authorization, line: line, cents: cents, quantity: 2, competence: "202611")
  end

  def payloads(name) = DomainEvent.where(name: name).order(:occurred_at).map(&:payload)

  it "reserve! grava a reserva viva, desconta do saldo e publica fpo_reservation.created só com ids" do
    authorization = authorization!
    reservation = reserve!(authorization)
    expect(reservation).to have_attributes(regulation_authorization_id: authorization.id, fpo_line_id: line.id, cents: 30_000,
                                           quantity: 2, competence: "202611", released_at: nil, moved_to_reservation_id: nil)
    expect(described_class.balance(line)).to eq(70_000)
    expect(described_class.live_for(request).to_a).to eq([ reservation ])
    expect(payloads("fpo_reservation.created"))
      .to eq([ { "fpo_reservation_id" => reservation.id, "regulation_authorization_id" => authorization.id } ])
  end

  it "release! devolve só as vivas do pedido, uma vez (idempotente), e publica fpo_reservation.released" do
    mine = reserve!(authorization!)
    other_request = regulation_request!
    others = reserve!(authorization!(of: other_request), cents: 10_000)
    expect(described_class.release!(request: request, now: now)).to eq(1)
    expect(mine.reload.released_at).to eq(now)
    expect(others.reload.released_at).to be_nil
    expect(described_class.balance(line)).to eq(90_000)
    expect(described_class.release!(request: request, now: now + 1.hour)).to eq(0)
    expect(mine.reload.released_at).to eq(now)
    expect(payloads("fpo_reservation.released"))
      .to eq([ { "fpo_reservation_id" => mine.id, "regulation_authorization_id" => mine.regulation_authorization_id } ])
  end

  it "transfer! passa a viva à autorização nova (mesma linha, valor, quantidade e competência), sem mexer no saldo" do
    old = reserve!(authorization!)
    fresh_authorization = authorization!
    fresh = described_class.transfer!(from: old, to: fresh_authorization)
    expect(fresh).to have_attributes(regulation_authorization_id: fresh_authorization.id, fpo_line_id: line.id, cents: 30_000,
                                     quantity: 2, competence: "202611")
    expect(old.reload).to have_attributes(moved_to_reservation_id: fresh.id, released_at: nil)
    expect(described_class.live_for(request).to_a).to eq([ fresh ])
    expect(described_class.balance(line)).to eq(70_000)
    expect { old.update!(moved_to_reservation_id: nil) }.to raise_error(ActiveRecord::StatementInvalid, /once/)
  end

  it "a reserva devolvida ou movida não conta no saldo; o saldo pode ficar negativo (teto passado com motivo)" do
    reserve!(authorization!, cents: 150_000)
    expect(described_class.balance(line)).to eq(-50_000)
    described_class.release!(request: request)
    expect(described_class.balance(line)).to eq(100_000)
  end

  # O completed (não devolve) e o closed estão em authorize_apac_spec, pelo caminho real.
  it "a transição para denied devolve (CareRegulation::Transition, o ponto único)" do
    reservation = reserve!(authorization!)
    CareRegulation::Transition.call(request: request.reload, to: "denied", by: nil)
    expect(reservation.reload.released_at).to eq(now)
    expect(CareRegulation::Transition::RELEASING).to eq(%w[cancelled denied closed external])
  end
end
