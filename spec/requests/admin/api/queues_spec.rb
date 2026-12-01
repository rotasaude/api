require "rails_helper"

# J9 — /admin/api/queues e /admin/api/health mandam código, nome humano e
# grupo do config/job_catalog.yml e a agenda em português (scheduleLabel),
# mantendo key, jobClass e schedule crus para quem depura.
RSpec.describe "Admin::Api::Queues", type: :request do
  def viewer
    user = User.create!(email_address: "q-#{SecureRandom.hex(4)}@x.com", password: "secret123")
    Membership.create!(user: user, role: "viewer", granted_at: 2.days.ago)
    user
  end

  def fetch(path)
    get path
    expect(response).to have_http_status(:ok)
    JSON.parse(response.body).fetch("data")
  end

  before do
    sign_in_as(viewer)
    SolidQueue::RecurringTask.create!(key: "care_lines_suggest", static: true, class_name: "CareLines::SuggestJob",
                                      schedule: "every day at 6:45am America/Sao_Paulo")
  end

  it "names recurring tasks and failed jobs from the catalog" do
    job = SolidQueue::Job.create!(class_name: "CareLines::SuggestJob", queue_name: "housekeeping", arguments: {},
                                  active_job_id: SecureRandom.uuid)
    SolidQueue::FailedExecution.create!(job: job, exception: RuntimeError.new("boom"))

    data = fetch("/admin/api/queues")

    expect(data["recurring"].find { |t| t["key"] == "care_lines_suggest" }).to include(
      "code" => "LC-02", "label" => "Gerar as sugestões diárias das linhas de cuidado", "group" => "Linhas de cuidado",
      "schedule" => "every day at 6:45am America/Sao_Paulo", "scheduleLabel" => "todo dia às 6h45"
    )
    expect(data["failedExecutions"].find { |f| f["jobClass"] == "CareLines::SuggestJob" }).to include(
      "code" => "LC-02", "label" => "Gerar as sugestões diárias das linhas de cuidado", "group" => "Linhas de cuidado"
    )
  end

  it "carries the same fields into the health panel" do
    data = fetch("/admin/api/health")

    expect(data["recurring"].find { |t| t["key"] == "care_lines_suggest" }).to include(
      "code" => "LC-02", "group" => "Linhas de cuidado", "scheduleLabel" => "todo dia às 6h45"
    )
  end
end
