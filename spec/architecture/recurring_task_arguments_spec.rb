require "rails_helper"

# Guarda dos argumentos das tarefas recorrentes (config/recurring*.yml).
#
# O Solid Queue (1.4.0) grava `args:` pelo coder RecurringTask::Arguments, que
# faz `Array(data)`: um hash solto (`args: { older_than_days: 30 }`) vira
# `[[:older_than_days, 30]]` e o job recebe UM argumento posicional. Com o
# `perform(older_than_days: ...)` só de keyword, toda execução levantava
# `ArgumentError: wrong number of arguments (given 1, expected 0)` em cada
# cidade, e as purgas nunca rodaram. A forma certa é a lista:
# `args: [ { older_than_days: 30 } ]`.
#
# Para cada tarefa com `class:`, em todo ambiente dos dois arquivos, este spec
# carrega a tarefa como o scheduler carrega (RecurringTask.from_configuration),
# faz o ida e volta do coder e do ActiveJob, e confere que a assinatura do
# `perform` da classe (por baixo do EachCityJob) aceita o resultado. Nada é
# enfileirado nem executado.
RSpec.describe "Recurring task arguments guard" do
  RECURRING_ARGUMENT_FILES = %w[config/recurring.yml config/recurring_platform.yml].freeze

  # Como o Solid Queue lê o arquivo (Configuration#load_config_from_file).
  def tasks_of(file)
    ActiveSupport::ConfigurationFile.parse(Rails.root.join(file)).deep_symbolize_keys
      .except(:default)
      .flat_map do |env, tasks|
        (tasks || {}).filter_map do |key, options|
          next unless options.is_a?(Hash) && options[:schedule] && options[:class]

          [ "#{file} #{env}.#{key}", SolidQueue::RecurringTask.from_configuration(key, **options.merge(static: true)) ]
        end
      end
  end

  # Os argumentos com que o `perform` é chamado: coder da tarefa (gravação em
  # solid_queue_recurring_tasks e leitura de volta), montagem do job pelo
  # RecurringTask#enqueue e serialização do ActiveJob na fila.
  def performed_arguments(task)
    coder = SolidQueue::RecurringTask::Arguments
    stored = task.dup.tap { |t| t.arguments = coder.load(coder.dump(task.arguments)) }

    job = stored.send(:job_class).new(*stored.send(:arguments_with_kwargs))
    queued = ActiveJob::Base.deserialize(ActiveSupport::JSON.decode(ActiveSupport::JSON.encode(job.serialize)))
    queued.send(:deserialize_arguments_if_needed)
    queued.arguments
  end

  # O `perform` da própria classe, por baixo do wrap (*args, **kwargs) do EachCityJob.
  def perform_parameters(klass)
    method = klass.instance_method(:perform)
    method = method.super_method while method.owner == EachCityJob
    method.parameters
  end

  # Por que a chamada `perform(*args)` levantaria ArgumentError; nil se aceita.
  def signature_mismatch(parameters, args)
    positional = args.dup
    keywords = {}
    if positional.last.is_a?(Hash) && Hash.ruby2_keywords_hash?(positional.last)
      keywords = positional.pop
    end

    types = parameters.group_by(&:first).transform_values { |ps| ps.map(&:last) }
    accepts_keywords = types.key?(:key) || types.key?(:keyreq) || types.key?(:keyrest)
    if keywords.any? && !accepts_keywords
      positional << keywords
      keywords = {}
    end

    required = types.fetch(:req, []).size
    optional = types.fetch(:opt, []).size
    if positional.size < required || (!types.key?(:rest) && positional.size > required + optional)
      return "#{positional.size} positional argument(s) for #{parameters.inspect}"
    end

    missing = types.fetch(:keyreq, []) - keywords.keys
    return "missing keyword(s) #{missing.inspect}" if missing.any?

    unless types.key?(:keyrest)
      unknown = keywords.keys - types.fetch(:key, []) - types.fetch(:keyreq, [])
      return "unknown keyword(s) #{unknown.inspect}" if unknown.any?
    end

    nil
  end

  let(:tasks) { RECURRING_ARGUMENT_FILES.flat_map { |file| tasks_of(file) } }

  it "loads the recurring tasks of both files" do
    expect(tasks.size).to be >= 40
    expect(tasks.map { |_name, task| task.class_name }).to include("PurgeInboundRawJob", "PurgePlatformAccessJob")
  end

  it "calls every perform with arguments its signature accepts" do
    mismatches = tasks.filter_map do |name, task|
      mismatch = signature_mismatch(perform_parameters(task.class_name.constantize), performed_arguments(task))
      "#{name} (#{task.class_name}): #{mismatch}" if mismatch
    end

    expect(mismatches).to eq([])
  end

  it "passes the configured keywords through to perform" do
    _name, task = tasks.find { |_n, t| t.key == "purge_inbound_raw" }

    args = performed_arguments(task)
    expect(args).to eq([ { older_than_days: PurgeInboundRawJob::RAW_RETENTION_DAYS } ])
    expect(Hash.ruby2_keywords_hash?(args.last)).to be(true)
  end
end
