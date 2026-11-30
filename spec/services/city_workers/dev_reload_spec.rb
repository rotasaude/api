require "rails_helper"
require "open3"

# M1 (nota 2026-11-30-jobs-e-workers-evolucao): em development, um reload de
# código dentro do worker de uma cidade roda de novo o corpo de
# SolidQueue::Record (`connects_to` → banco de plataforma) e de
# CityWorkers::Context (city_slug → nil). O fork da cidade perde o próprio
# banco, o heartbeat dá RecordNotFound e o supervisor morre. O processo do
# bin/city_workers não recarrega código, como em staging e produção; o servidor
# web de development continua recarregando.
#
# Boota o app em development num subprocesso (o ambiente de teste nunca
# recarrega) e repete o que CityWorkers::Child#prepare faz antes de forçar um
# reload. Nenhuma conexão é aberta: só a configuração do pool é lida.
RSpec.describe "city workers across a development code reload" do
  let(:probe) do
    <<~RUBY
      SolidQueue::Record.establish_connection(adapter: "postgresql", database: "city_probe")
      CityWorkers::Context.city_slug = "probe"
      Rails.application.reloader.reload!
      puts({
        "reloading" => Rails.application.config.enable_reloading,
        "queue_database" => SolidQueue::Record.connection_db_config.database,
        "city" => CityWorkers::Context.city_slug
      }.to_json)
    RUBY
  end

  def boot_development(env)
    out, err, status = Open3.capture3(
      { "RAILS_ENV" => "development" }.merge(env),
      Rails.root.join("bin/rails").to_s, "runner", probe,
      chdir: Rails.root.to_s
    )
    raise "bin/rails runner failed (#{status.exitstatus}): #{err.lines.last(15).join}" unless status.success?

    JSON.parse(out.lines.last)
  end

  it "keeps the city's queue database and the process's city in the city_workers process" do
    expect(boot_development("CITY_WORKERS_PROCESS" => "1")).to eq(
      "reloading" => false, "queue_database" => "city_probe", "city" => "probe"
    )
  end

  it "still reloads code in any other development process" do
    expect(boot_development("CITY_WORKERS_PROCESS" => nil)).to include("reloading" => true, "city" => nil)
  end

  it "marks bin/city_workers as the city_workers process before booting the app" do
    script = Rails.root.join("bin/city_workers").read
    flag = script.index('ENV["CITY_WORKERS_PROCESS"] = "1"')

    expect(flag).not_to be_nil
    expect(flag).to be < script.index('require_relative "../config/environment"')
  end
end
