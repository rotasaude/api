require "rails_helper"

# Módulo 26b, onda final (item 1): o complemento do laudo não assinado regrava
# os procedimentos pelo código (upsert) e mantém as marcas de realizado
# (performed_at, performed_source, performed_procedure_id) das linhas que
# ficam. Tirar um realizado ou trocar o papel dele → 422
# procedure_already_performed, sem gravar nada (Q9). O banco recusa o DELETE
# de solicitado realizado e o UPDATE que limpa a marca.
RSpec.describe "CareRegulation::Complement — marcas de realizado", type: :model do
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
  let(:requester_unit) { create_unit("UBS Solicitante #{SecureRandom.hex(3)}") }
  let(:author) { doctor!(requester_unit) }
  let(:unit) { create_unit("Policlínica #{SecureRandom.hex(3)}", kind: "other", cnes: regulation_cnes) }
  let(:provider) { own_provider!(unit) }

  # OCI autorizada; a mamografia realizada e ligada (rede própria); a 1ª falta
  # devolve à fila; o regulador devolve à unidade.
  def returned_oci!
    request = laudo_request!(kind: "oci", code: "0901010014", unit: requester_unit, doctor: author)
    offer = offer!(provider: provider, target_type: "procedure", target_code: "0901010014", month: Date.new(2026, 11, 1), quantity: 10)
    authorized = CareRegulation::Authorize.call(request: request, offer_id: offer.id, version: request.version, by: regulator, apac: true)
    raise "autorização recusada: #{authorized.reason}" if authorized.failure?

    exam = Billing::Record.insert!(patient: request.patient, establishment: Billing::Establishment.for_unit(unit), professional: doctor!(unit),
                                   cbo_code: "225125", source: "manual", performed_on: Date.new(2026, 11, 9), sigtap_code: "0204030030",
                                   quantity: 1, cid10: nil, character: "elective", recorded_by: regulator)
    ApplicationRecord.transaction { CareRegulation::Misses.apply!(request: request.reload.lock!, by: regulator) }
    returned = CareRegulation::Decide.call(request: request.reload, decision: "return", reason: "Falta a mamografia anterior",
                                           version: request.version, by: regulator)
    raise "devolução recusada: #{returned.reason}" if returned.failure?

    [ request.reload, exam ]
  end

  def marks(request)
    RegulationRequestedProcedure.where(regulation_request_id: request.id).order(:sigtap_code)
                                .pluck(:sigtap_code, :role, :performed_at, :performed_source, :performed_procedure_id)
  end

  def complement(request, **attrs)
    CareRegulation::Complement.call(request: request, attrs: { "justification" => "Mamografia anterior anexada ao prontuário" }.merge(attrs),
                                    version: request.version, by: author)
  end

  it "o complemento que corrige o CID mantém as marcas; o encerramento concluded segue possível" do
    request, exam = returned_oci!
    expect(request.status).to eq("returned")
    before = marks(request)
    linked = before.find { |row| row.first == "0204030030" }
    expect(linked).to eq([ "0204030030", "secondary", Date.new(2026, 11, 9), "performed_procedure", exam.id ])

    result = complement(request, "cid10" => "E119")
    expect(result).to be_ok
    expect(request.reload).to have_attributes(status: "pending", cid10: "E119")
    expect(marks(request)).to eq(before)

    procedures = [ { "sigtap_code" => "0901010014", "role" => "principal", "quantity" => 1 },
                   { "sigtap_code" => "0204030030", "role" => "secondary", "quantity" => 1 },
                   { "sigtap_code" => "0301010072", "role" => "secondary", "quantity" => 1 },
                   { "sigtap_code" => "0205020097", "role" => "secondary", "quantity" => 1 } ]
    returned = CareRegulation::Decide.call(request: request, decision: "return", reason: "Inclua a ultrassonografia",
                                           version: request.version, by: regulator)
    expect(returned).to be_ok
    expect(complement(request.reload, "procedures" => procedures)).to be_ok
    after = marks(request)
    expect(after.find { |row| row.first == "0204030030" }).to eq(linked)
    expect(after.map(&:first)).to eq(%w[0204030030 0205020097 0301010072 0901010014])
    expect(request.requested_procedures.reload.map(&:sigtap_code)).to eq(procedures.map { |p| p["sigtap_code"] })
  end

  it "tirar o realizado ou trocar o papel dele → 422 procedure_already_performed, nada gravado" do
    request, = returned_oci!
    version = request.version
    before = marks(request)
    laudo_version = request.laudo.version
    events = request.events.count

    without = [ { "sigtap_code" => "0901010014", "role" => "principal", "quantity" => 1 },
                { "sigtap_code" => "0205020097", "role" => "secondary", "quantity" => 1 },
                { "sigtap_code" => "0301010072", "role" => "secondary", "quantity" => 1 } ]
    result = complement(request, "procedures" => without)
    expect([ result.reason, result.details ]).to eq([ :procedure_already_performed, { path: "procedures" } ])

    expect(request.reload).to have_attributes(status: "returned", version: version)
    expect(marks(request)).to eq(before)
    expect(request.laudo.reload.version).to eq(laudo_version)
    expect(request.events.count).to eq(events)
  end

  it "o banco recusa o DELETE do solicitado realizado e o UPDATE que limpa a marca; o não realizado sai" do
    request, = returned_oci!
    performed = RegulationRequestedProcedure.find_by!(regulation_request_id: request.id, sigtap_code: "0204030030")
    expect { ApplicationRecord.transaction(requires_new: true) { performed.delete } }
      .to raise_error(ActiveRecord::StatementInvalid, /performed/)
    expect { ApplicationRecord.transaction(requires_new: true) { performed.update_columns(performed_at: nil, performed_source: nil, performed_procedure_id: nil) } }
      .to raise_error(ActiveRecord::StatementInvalid, /performed/)
    expect(performed.reload.performed_at).to eq(Date.new(2026, 11, 9))
    open = RegulationRequestedProcedure.find_by!(regulation_request_id: request.id, sigtap_code: "0301010072")
    expect { ApplicationRecord.transaction(requires_new: true) { open.delete } }.not_to raise_error
  end
end
