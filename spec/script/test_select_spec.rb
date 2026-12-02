require "json"
require "open3"
require "tmpdir"
require "fileutils"
require_relative "../../script/test_select"

RSpec.describe TestSelect do
  around { |ex| Dir.mktmpdir { |dir| @root = dir; ex.run } }

  CORE = %w[spec/invariants/i_spec.rb spec/support/s_spec.rb].freeze

  before do
    %w[spec/invariants/i_spec.rb spec/support/s_spec.rb spec/models/a_spec.rb
       spec/services/dental/x_spec.rb spec/requests/pharmacy/lookup_spec.rb
       spec/requests/dental/ficha_spec.rb spec/tasks/city_spec.rb
       spec/script/test_summary_spec.rb spec/i18n/pt_spec.rb].each do |f|
      FileUtils.mkdir_p(File.dirname(File.join(@root, f)))
      File.write(File.join(@root, f), "")
    end
  end

  let(:map) do
    { "sha" => "abc", "generated_at" => "2026-11-28T03:00:00Z",
      "files" => { "app/models/a.rb" => ["spec/models/a_spec.rb"],
                   "app/models/gone.rb" => ["./spec/models/a_spec.rb"],
                   "app/models/vazio.rb" => [] } }
  end

  def select_for(*changed, routes_diff: "")
    described_class.call(changed: changed, map: map, root: @root, routes_diff: routes_diff)
  end

  it "usa o mapa para um app/ conhecido, com o núcleo" do
    r = select_for("app/models/a.rb")

    expect(r.full).to be false
    expect(r.specs).to eq((["spec/models/a_spec.rb"] + CORE).sort)
    expect(r.reasons).to include("mapa: app/models/a.rb → 1 specs", "núcleo")
    expect(r.map_sha).to eq("abc")
    expect(r.map_generated_at).to eq("2026-11-28T03:00:00Z")
  end

  it "usa o mapa mesmo para arquivo apagado em disco" do
    expect(select_for("app/models/gone.rb").specs).to include("spec/models/a_spec.rb")
  end

  it "cai no diretório espelhado quando está fora do mapa" do
    r = select_for("app/services/dental/novo.rb")

    expect(r.full).to be false
    expect(r.specs).to include("spec/services/dental/x_spec.rb")
    expect(r.reasons).to include(a_string_starting_with("sem mapa: app/services/dental/novo.rb"))
  end

  it "cai no espelho quando o mapa tem lista vazia" do
    expect(select_for("app/models/vazio.rb").specs).to include("spec/models/a_spec.rb")
  end

  it "pede suíte completa sem spec espelhado" do
    expect(select_for("app/services/zzz/novo.rb").full).to be true
  end

  it "pede suíte completa para arquivo transversal" do
    %w[db/migrate/1_x.rb Gemfile spec/support/foo.rb bin/test Dockerfile.dev].each do |f|
      r = select_for(f)
      expect(r.full).to be(true), f
      expect(r.reasons).to include("suíte completa: #{f} (transversal)")
    end
  end

  it "só roda o núcleo para documentação" do
    r = select_for("README.md", ".github/x.yml")

    expect(r.full).to be false
    expect(r.specs).to eq(CORE.sort)
  end

  it "roda o próprio spec alterado e ignora o apagado" do
    r = select_for("spec/models/a_spec.rb", "spec/models/apagado_spec.rb")

    expect(r.specs).to include("spec/models/a_spec.rb")
    expect(r.specs).not_to include("spec/models/apagado_spec.rb")
    expect(r.full).to be false
  end

  it "resolve config/routes.rb pelos identificadores do diff" do
    r = select_for("config/routes.rb", routes_diff: "+    resources :pharmacy\n")

    expect(r.full).to be false
    expect(r.specs).to include("spec/requests/pharmacy/lookup_spec.rb")
    expect(r.specs).not_to include("spec/requests/dental/ficha_spec.rb")
  end

  it "pede suíte completa em config/routes.rb sem identificador ou sem spec" do
    expect(select_for("config/routes.rb").full).to be true
    expect(select_for("config/routes.rb", routes_diff: "+  get :nada_aqui\n").full).to be true
  end

  it "resolve views, locales, tasks e scripts" do
    expect(select_for("app/views/pharmacy/x.erb").specs).to include("spec/requests/pharmacy/lookup_spec.rb")
    expect(select_for("config/locales/pt.yml").specs).to include("spec/i18n/pt_spec.rb")
    expect(select_for("lib/tasks/city.rake").specs).to include("spec/tasks/city_spec.rb")
    expect(select_for("script/test_summary.rb").specs).to include("spec/script/test_summary_spec.rb")
  end

  it "pede suíte completa quando views, locale, task ou script não têm spec" do
    %w[app/views/zzz/x.erb config/locales/zzz.pt.yml lib/tasks/zzz.rake script/zzz.rb].each do |f|
      expect(select_for(f).full).to be(true), f
    end
  end

  it "resolve o catálogo de jobs pelos specs que o leem" do
    specs = %w[spec/architecture/job_catalog_spec.rb spec/services/job_catalog_spec.rb
               spec/queries/admin/queues_query_spec.rb spec/requests/admin/api/queues_spec.rb]
    specs.each do |f|
      FileUtils.mkdir_p(File.dirname(File.join(@root, f)))
      File.write(File.join(@root, f), "")
    end

    r = select_for("config/job_catalog.yml")

    expect(r.full).to be false
    expect(r.specs).to include(*specs)
    expect(r.reasons).to include("config: config/job_catalog.yml → 4 specs")
  end

  it "pede suíte completa quando o catálogo de jobs não tem spec" do
    expect(select_for("config/job_catalog.yml").full).to be true
  end

  describe "arquivos de tarefas recorrentes" do
    def write_spec(path, body)
      FileUtils.mkdir_p(File.dirname(File.join(@root, path)))
      File.write(File.join(@root, path), body)
    end

    it "resolve config/recurring.yml pelos specs que citam o arquivo" do
      write_spec("spec/jobs/purge_job_spec.rb", 'parse(Rails.root.join("config/recurring.yml"))')
      write_spec("spec/config/queue_spec.rb", 'parse(Rails.root.join("config", "recurring.yml"))')
      write_spec("spec/jobs/platform_job_spec.rb", 'parse(Rails.root.join("config/recurring_platform.yml"))')

      r = select_for("config/recurring.yml")

      expect(r.full).to be false
      expect(r.specs).to eq((%w[spec/config/queue_spec.rb spec/jobs/purge_job_spec.rb] + CORE).sort)
      expect(r.reasons).to include("config: config/recurring.yml → 2 specs")
    end

    it "resolve config/recurring_platform.yml pelos specs que citam o arquivo" do
      write_spec("spec/jobs/purge_job_spec.rb", 'parse(Rails.root.join("config/recurring.yml"))')
      write_spec("spec/jobs/platform_job_spec.rb", 'parse(Rails.root.join("config/recurring_platform.yml"))')

      r = select_for("config/recurring_platform.yml")

      expect(r.full).to be false
      expect(r.specs).to eq((%w[spec/jobs/platform_job_spec.rb] + CORE).sort)
    end

    it "pede suíte completa quando nenhum spec fora do núcleo cita o arquivo" do
      expect(select_for("config/recurring.yml").full).to be true

      write_spec("spec/invariants/i_spec.rb", 'Rails.root.join("config/recurring.yml")')
      expect(select_for("config/recurring.yml").full).to be true
    end
  end

  it "pede suíte completa e avisa para arquivo sem regra" do
    r = select_for("Procfile")

    expect(r.full).to be true
    expect(r.reasons).to include("suíte completa: Procfile (sem regra — acrescente uma)")
  end

  it "conta cada spec uma vez, com prioridade mapa > núcleo > outros" do
    r = select_for("app/models/a.rb", "spec/models/a_spec.rb", "spec/script/test_summary_spec.rb")

    expect(r.counts).to eq("map" => 1, "core" => 2, "other" => 1)
  end

  it "informa exatamente a regra que decidiu (mapa)" do
    expect(select_for("app/models/a.rb").reasons).to eq(["mapa: app/models/a.rb → 1 specs", "núcleo"])
  end

  it "nomeia o glob de fallback realmente usado" do
    FileUtils.mkdir_p(File.join(@root, "spec/controllers/x"))
    r = select_for("app/controllers/pharmacy/n.rb")

    expect(r.specs).to include("spec/requests/pharmacy/lookup_spec.rb")
    expect(r.reasons).to include(
      "sem mapa: app/controllers/pharmacy/n.rb → spec/**/pharmacy (espelho spec/controllers/pharmacy vazio)"
    )
  end

  it "vai a suíte completa quando o fallback só acha specs do núcleo" do
    FileUtils.mkdir_p(File.join(@root, "spec/invariants/zed"))
    File.write(File.join(@root, "spec/invariants/zed/z_spec.rb"), "")

    expect(select_for("app/services/zed/n.rb").full).to be true
  end

  it "transversal vence o mapa" do
    map["files"]["app/models/current.rb"] = ["spec/models/a_spec.rb"]
    map["files"]["app/jobs/concerns/x.rb"] = ["spec/models/a_spec.rb"]

    %w[app/models/current.rb app/jobs/concerns/x.rb].each do |f|
      expect(select_for(f).reasons).to include("suíte completa: #{f} (transversal)")
    end
  end

  it "explica documentação e spec alterado/apagado" do
    expect(select_for("app/models/notes.md").reasons).to include("docs: app/models/notes.md → só núcleo")
    expect(select_for("spec/models/a_spec.rb").reasons).to include("spec alterado: spec/models/a_spec.rb")
    expect(select_for("spec/models/zz_spec.rb").reasons).to include(a_string_starting_with("spec apagado:"))
  end

  it "vai a suíte completa para app/x.rb de nível superior, sem // nos caminhos" do
    r = select_for("app/x.rb")

    expect(r.full).to be true
    expect(r.reasons).to include("suíte completa: app/x.rb (sem espelho)")
    expect(r.specs.grep(%r{//})).to be_empty
  end

  describe "mapa só com núcleo e spec de mesmo nome" do
    def touch(*files)
      files.each do |f|
        FileUtils.mkdir_p(File.dirname(File.join(@root, f)))
        File.write(File.join(@root, f), "")
      end
    end

    it "ignora a entrada do mapa que só aponta para o núcleo e usa o espelho" do
      touch("spec/models/z_spec.rb")
      map["files"]["app/models/z.rb"] = ["spec/invariants/i_spec.rb"]
      r = select_for("app/models/z.rb")

      expect(r.full).to be false
      expect(r.specs).to include("spec/models/z_spec.rb")
      expect(r.reasons).not_to include(a_string_starting_with("mapa: app/models/z.rb"))
      expect(r.reasons).to include("mapa só com núcleo: app/models/z.rb → spec/models")
    end

    it "vai a suíte completa quando o mapa só tem núcleo e o espelho não tem spec" do
      map["files"]["app/services/qqq/n.rb"] = ["spec/invariants/i_spec.rb"]

      expect(select_for("app/services/qqq/n.rb").full).to be true
    end

    it "acrescenta o spec de mesmo nome ao que o mapa trouxe" do
      touch("spec/models/y_spec.rb")
      map["files"]["app/models/y.rb"] = ["spec/requests/pharmacy/lookup_spec.rb"]
      r = select_for("app/models/y.rb")

      expect(r.specs).to include("spec/requests/pharmacy/lookup_spec.rb", "spec/models/y_spec.rb")
      expect(r.reasons).to include("mapa: app/models/y.rb → 1 specs", "mesmo nome: spec/models/y_spec.rb")
      expect(r.counts).to eq("map" => 2, "core" => 2, "other" => 0)
    end

    it "acrescenta o spec de mesmo nome de lib/ em spec/lib/" do
      touch("spec/lib/foo/bar_spec.rb")
      map["files"]["lib/foo/bar.rb"] = ["spec/requests/pharmacy/lookup_spec.rb"]
      r = select_for("lib/foo/bar.rb")

      expect(r.specs).to include("spec/lib/foo/bar_spec.rb")
      expect(r.reasons).to include("mesmo nome: spec/lib/foo/bar_spec.rb")
    end

    it "não repete a razão quando o spec de mesmo nome já veio da regra" do
      expect(select_for("app/models/a.rb").reasons.grep(/mesmo nome/)).to be_empty
    end

    it "vai a suíte completa para view de diretório com nome do núcleo" do
      r = select_for("app/views/invariants/x.erb")

      expect(r.full).to be true
      expect(r.reasons).to include("suíte completa: app/views/invariants/x.erb (view sem spec)")
    end
  end

  describe "CLI" do
    let(:script) { File.expand_path("../../script/test_select.rb", __dir__) }

    it "imprime o JSON com exit 0" do
      map_path = File.join(@root, "map.json")
      File.write(map_path, JSON.generate(map))
      out, status = Open3.capture2("ruby", script, "--map", map_path, "--root", @root,
                                   stdin_data: "app/models/a.rb\n\n./README.md\n")
      json = JSON.parse(out)

      expect(status.exitstatus).to eq(0)
      expect(json.keys).to match_array(%w[full specs reasons map_sha map_generated_at counts])
      expect(json["specs"]).to include("spec/models/a_spec.rb")
      expect(json["counts"]["map"]).to eq(1)
    end

    it "sai com 2 para mapa ilegível ou com files que não é Hash" do
      ["{nao json", "{}", '{"files": []}', '{"files": "x"}', "[]"].each do |body|
        path = File.join(@root, "bad.json")
        File.write(path, body)
        out, status = Open3.capture2("ruby", script, "--map", path, "--root", @root, stdin_data: "")

        expect(status.exitstatus).to eq(2), body
        expect(JSON.parse(out)).to eq("error" => "sem mapa")
      end
    end

    it "sai com 2 e erro quando o mapa não existe" do
      out, status = Open3.capture2("ruby", script, "--map", File.join(@root, "nada.json"), "--root", @root,
                                   stdin_data: "")

      expect(status.exitstatus).to eq(2)
      expect(JSON.parse(out)).to eq("error" => "sem mapa")
    end
  end
end
