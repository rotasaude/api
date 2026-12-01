require "rails_helper"
require "pdf/reader"

# Módulo 26b, Task 13 (contrato §3): GET /regulation/requests/:id/laudo.pdf — o
# regulador e o solicitante baixam; outro profissional recebe 403. Sem cache,
# nome do arquivo sem dado do laudo, nada do laudo no log.
RSpec.describe "Regulação — laudo em PDF", type: :request do
  include ActiveSupport::Testing::TimeHelpers

  before { travel_to Time.zone.local(2026, 11, 10, 10, 0) }

  let!(:city) { apac_city! }
  let!(:profile) { city_profile! }
  let(:unit) { create_unit("UBS Laudo Pdf #{SecureRandom.hex(2)}") }
  let(:author) { doctor!(unit) }
  let!(:laudo_row) { laudo_request!(kind: "apac", code: "0305010107", unit: unit, doctor: author) }

  def laudo(id = laudo_row.id) = get("/regulation/requests/#{id}/laudo.pdf")
  def pdf_text = PDF::Reader.new(StringIO.new(response.body)).pages.map(&:text).join(" ").gsub(/\s+/, " ")

  def capture_log
    log = StringIO.new
    capture = ActiveSupport::Logger.new(log).tap { |l| l.level = Logger::DEBUG }
    Rails.logger.broadcast_to(capture)
    yield
    log.string
  ensure
    Rails.logger.stop_broadcasting_to(capture)
  end

  it "o regulador baixa; o solicitante baixa; outro profissional leva 403" do
    sign_in_as(apac_regulator!)
    laudo
    expect(response).to have_http_status(:ok)
    expect(response.media_type).to eq("application/pdf")
    expect(response.body).to start_with("%PDF")
    expect(pdf_text).to include("Laudo para solicitação de APAC", RegulationApacHelpers::LAUDO_SUMMARY)
    expect(response.headers["Content-Disposition"]).to include("laudo-regulacao-#{laudo_row.id}.pdf")

    sign_in_as(author)
    laudo
    expect(response).to have_http_status(:ok)

    sign_in_as(doctor!(create_unit("UBS Outra #{SecureRandom.hex(2)}")))
    laudo
    expect(response).to have_http_status(:forbidden)
    expect(response.body).not_to include(RegulationApacHelpers::LAUDO_SUMMARY)
  end

  it "responde com no-store e o texto do laudo não vai ao log" do
    sign_in_as(author)
    log = capture_log { laudo }
    expect(response.headers["Cache-Control"]).to eq("no-store")
    expect(log).not_to include(RegulationApacHelpers::LAUDO_SUMMARY)
  end

  it "id que não existe ou que não é uuid: 404" do
    sign_in_as(apac_regulator!)
    laudo(SecureRandom.uuid)
    expect(response).to have_http_status(:not_found)
    laudo("nao-e-uuid")
    expect(response).to have_http_status(:not_found)
  end
end
