require "rails_helper"

# Guarda do catálogo de jobs (J9, docs/pesquisa/2026-11-30-jobs-e-workers-evolucao.md §7).
# As telas de Filas e Saúde mostram "código · nome" a partir de
# config/job_catalog.yml. Falha se um job de app/jobs ou uma tarefa command:
# dos recurring*.yml ficar sem entrada, se um código repetir ou sair do
# formato, ou se faltar campo. Entrada órfã (classe removida) NÃO falha: o
# código fica reservado e nunca é reaproveitado.
RSpec.describe "Job catalog guard (J9)" do
  JOB_CATALOG_PATH = Rails.root.join("config/job_catalog.yml")
  JOB_CATALOG_CODE_FORMAT = /\A[A-Z]{2,4}-\d{2}\z/
  JOB_CATALOG_FIELDS = %w[code name group description].freeze
  RECURRING_FILES = %w[config/recurring.yml config/recurring_platform.yml].freeze

  let(:catalog) { YAML.safe_load_file(JOB_CATALOG_PATH) }
  let(:entries) { catalog.fetch("jobs").values + catalog.fetch("tasks").values }

  # Classes de job definidas em app/jobs, lidas do código (não do catálogo).
  def job_classes
    jobs_dir = Rails.root.join("app/jobs").to_s
    Rails.autoloaders.main.eager_load_dir(jobs_dir)
    ActiveJob::Base.descendants.select do |klass|
      next false if klass.name.nil? || klass == ApplicationJob
      Object.const_source_location(klass.name)&.first.to_s.start_with?("#{jobs_dir}/")
    end.map(&:name)
  end

  def command_task_keys
    RECURRING_FILES.flat_map do |file|
      YAML.safe_load_file(Rails.root.join(file), aliases: true).values.flat_map do |env|
        (env || {}).select { |_key, task| task.is_a?(Hash) && task.key?("command") }.keys
      end
    end.uniq
  end

  it "has an entry for every job class in app/jobs" do
    classes = job_classes
    expect(classes.size).to be >= 82
    expect(classes - catalog.fetch("jobs").keys).to eq([])
  end

  it "has an entry for every command: task of the recurring files" do
    keys = command_task_keys
    expect(keys).not_to be_empty
    expect(keys - catalog.fetch("tasks").keys).to eq([])
  end

  it "gives every entry all the required fields" do
    incomplete = entries.reject { |e| JOB_CATALOG_FIELDS.all? { |f| e[f].is_a?(String) && e[f].strip.present? } }
    expect(incomplete).to eq([])
  end

  it "uses codes in the PREFIX-NN format" do
    expect(entries.map { |e| e["code"] }.grep_v(JOB_CATALOG_CODE_FORMAT)).to eq([])
  end

  it "never repeats a code" do
    codes = entries.map { |e| e["code"] }
    expect(codes.tally.select { |_c, n| n > 1 }.keys).to eq([])
  end

  it "keeps one prefix per group" do
    prefixes = entries.group_by { |e| e["group"] }.transform_values { |es| es.map { |e| e["code"].split("-").first }.uniq }
    expect(prefixes.select { |_g, ps| ps.size > 1 }).to eq({})
  end
end
