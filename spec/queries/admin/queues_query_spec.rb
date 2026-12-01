require "rails_helper"

# F-05.11: o painel Filas lê o Solid Queue do banco da cidade (Plano 5),
# esconde as filas internas do scheduler e pinta a fila urgent de vermelho
# assim que ela atrasa ou falha (ADR 0006).
RSpec.describe Admin::QueuesQuery do
  around do |example|
    adapter_was = ActiveJob::Base.queue_adapter
    ActiveJob::Base.queue_adapter = :solid_queue
    example.run
  ensure
    ActiveJob::Base.queue_adapter = adapter_was
  end

  def enqueue!(queue)
    SolidQueue::Job.create!(class_name: "ProbeJob", queue_name: queue, arguments: {}, active_job_id: SecureRandom.uuid)
  end

  it "lists the application queues and hides the scheduler's internal ones" do
    enqueue!("reports")
    enqueue!("solid_queue_recurring")

    names = described_class.call[:queues].map { |q| q[:name] }
    expect(names).to include("reports")
    expect(names).not_to include("solid_queue_recurring")
  end

  it "reports depth and the tone of a queue with ready work" do
    enqueue!("reports")

    queue = described_class.call[:queues].find { |q| q[:name] == "reports" }
    expect(queue).to include(depth: 1, urgent: false, tone: "info")
  end

  it "turns the urgent queue red once its oldest job waits over a minute" do
    enqueue!("urgent")
    SolidQueue::ReadyExecution.where(queue_name: "urgent").update_all(created_at: 2.minutes.ago)

    queue = described_class.call[:queues].find { |q| q[:name] == "urgent" }
    expect(queue).to include(urgent: true, tone: "down")
  end

  it "reads only this city's queue" do
    enqueue!("reports")
    CityConnection.with(TEST_CITY_B) { enqueue!("housekeeping") }

    names = described_class.call[:queues].map { |q| q[:name] }
    expect(names).to include("reports")
    expect(names).not_to include("housekeeping")
  end

  # Atraso da tarefa recorrente: contra a última execução que a agenda previa,
  # não contra a hora em que ela rodou por último (diária que rodou às 6h não
  # está atrasada às 15h).
  describe "recurring delay" do
    include ActiveSupport::Testing::TimeHelpers

    def task!(key, schedule, ran_at: nil, created_at: Time.current)
      SolidQueue::RecurringTask.create!(key: key, static: true, class_name: "CareLines::SuggestJob", schedule: schedule,
                                        created_at: created_at)
      return unless ran_at

      job = SolidQueue::Job.create!(class_name: "CareLines::SuggestJob", queue_name: "housekeeping", arguments: {},
                                    active_job_id: SecureRandom.uuid)
      SolidQueue::RecurringExecution.create!(job_id: job.id, task_key: key, run_at: ran_at)
    end

    def delay_of(key) = described_class.recurring_tasks.find { |t| t[:key] == key }

    around { |ex| travel_to(Time.utc(2026, 11, 30, 18, 34, 0)) { ex.run } } # 15h34 em São Paulo

    it "is on time when the last run is the one the schedule expected" do
      task!("five_min", "every 5 minutes", ran_at: Time.utc(2026, 11, 30, 18, 30, 0))
      task!("daily", "every day at 6am America/Sao_Paulo", ran_at: Time.utc(2026, 11, 30, 9, 0, 0))

      expect(delay_of("five_min")).to include(delayedMin: 0, status: "ok", lastAgo: "há 4 min")
      expect(delay_of("daily")).to include(delayedMin: 0, status: "ok")
    end

    it "counts the minutes since the run it missed" do
      task!("five_min", "every 5 minutes", ran_at: Time.utc(2026, 11, 30, 18, 20, 0))

      expect(delay_of("five_min")).to include(delayedMin: 4, status: "ok")
    end

    it "warns after an hour without the expected run" do
      task!("daily", "every day at 6am America/Sao_Paulo", ran_at: Time.utc(2026, 11, 29, 9, 0, 0))

      expect(delay_of("daily")).to include(delayedMin: 574, status: "warn") # desde as 6h (9h UTC) de hoje
    end

    it "does not flag a task registered after the run the schedule expected" do
      task!("fresh", "every 5 minutes")

      expect(delay_of("fresh")).to include(delayedMin: 0, status: "ok", lastAgo: "—")
    end

    # M7 (docs/pesquisa/2026-11-30-jobs-e-workers-evolucao.md): a execução
    # recorrente cai junto com o job (FK com cascade) quando a limpeza apaga
    # o job concluído (1 dia depois) ou a falha descartada. Sem execução não
    # prova atraso: a semanal ficaria em warn 6 dias por semana.
    it "does not flag a task without any recorded run, even one registered long ago" do
      task!("weekly", "every monday at 7:30am America/Sao_Paulo", created_at: 30.days.ago)

      expect(delay_of("weekly")).to include(delayedMin: 0, status: "ok", lastAgo: "—")
    end
  end

  # J9: código, nome humano e grupo do config/job_catalog.yml, e a agenda em
  # português. key, jobClass e schedule ficam crus, para quem depura.
  describe "job catalog fields" do
    def recurring!(key, **attrs)
      SolidQueue::RecurringTask.create!(key: key, static: true, **attrs)
    end

    it "names a class recurring task from the catalog" do
      recurring!("care_lines_suggest", class_name: "CareLines::SuggestJob", schedule: "every day at 6:45am America/Sao_Paulo")

      task = described_class.recurring_tasks.find { |t| t[:key] == "care_lines_suggest" }
      expect(task).to include(code: "LC-02", label: "Gerar as sugestões diárias das linhas de cuidado",
                              name: "Gerar as sugestões diárias das linhas de cuidado", group: "Linhas de cuidado",
                              schedule: "every day at 6:45am America/Sao_Paulo", scheduleLabel: "todo dia às 6h45")
    end

    it "names a command: recurring task by its key" do
      recurring!("clear_solid_queue_finished", command: "SolidQueue::Job.clear_finished_in_batches", schedule: "every hour at minute 12")

      task = described_class.recurring_tasks.find { |t| t[:key] == "clear_solid_queue_finished" }
      expect(task).to include(code: "RET-09", label: "Limpar os jobs concluídos da fila", group: "Retenção e purga",
                              scheduleLabel: "toda hora, min 12")
    end

    it "falls back to the key when the task is outside the catalog" do
      recurring!("ad_hoc_probe", command: "1 + 1", schedule: "every minute")

      task = described_class.recurring_tasks.find { |t| t[:key] == "ad_hoc_probe" }
      expect(task).to include(code: nil, label: "ad_hoc_probe", name: "ad_hoc_probe", group: nil, scheduleLabel: "a cada 1 min")
    end

    it "names a failed execution by the job class and keeps jobClass" do
      job = SolidQueue::Job.create!(class_name: "Ombudsman::MailJob", queue_name: "mailers", arguments: {}, active_job_id: SecureRandom.uuid)
      SolidQueue::FailedExecution.create!(job: job, exception: RuntimeError.new("boom"))

      failed = described_class.failed_executions.find { |f| f[:jobClass] == "Ombudsman::MailJob" }
      expect(failed).to include(code: "OUV-03", label: "Enviar os e-mails da ouvidoria", group: "Ouvidoria")
    end

    it "shows the exception class and the first line of the message, never the backtrace" do
      job = SolidQueue::Job.create!(class_name: "Ombudsman::MailJob", queue_name: "mailers", arguments: {}, active_job_id: SecureRandom.uuid)
      error = ActiveRecord::ConnectionNotEstablished.new("connection failed: FATAL: no slots\nsecond line")
      error.set_backtrace([ "/usr/local/bundle/gems/activerecord/postgresql_adapter.rb:69:in `new_client'" ])
      SolidQueue::FailedExecution.create!(job: job, exception: error)

      failed = described_class.failed_executions.find { |f| f[:jobClass] == "Ombudsman::MailJob" }
      expect(failed[:error]).to eq("ActiveRecord::ConnectionNotEstablished: connection failed: FATAL: no slots")
    end

    it "keeps a failed execution of an unknown class readable" do
      job = SolidQueue::Job.create!(class_name: "ProbeJob", queue_name: "reports", arguments: {}, active_job_id: SecureRandom.uuid)
      SolidQueue::FailedExecution.create!(job: job, exception: RuntimeError.new("boom"))

      failed = described_class.failed_executions.find { |f| f[:jobClass] == "ProbeJob" }
      expect(failed).to include(code: nil, label: "ProbeJob", group: nil)
    end
  end
end
