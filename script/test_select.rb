# Seletor do recorte: dado os arquivos alterados, o mapa de cobertura
# (app -> specs, gerado à noite) e a raiz do app, decide quais specs rodar —
# ou que a suíte completa é necessária — e por quê. Ruby puro, sem Rails.
#
# Uso: ruby script/test_select.rb --map <json> --root <dir> [--routes-diff <arquivo>] < changed.txt
require "json"
require "optparse"
require "set"

module TestSelect
  Result = Struct.new(:full, :specs, :reasons, :map_sha, :map_generated_at, :counts)

  # Mudou algum destes: pode afetar qualquer spec, então é suíte completa.
  TRANSVERSAL = [
    %r{\Adb/}, %r{\Aconfig/initializers/}, %r{\Aconfig/environments/},
    %r{\Aconfig/(database\.yml|application\.rb|boot\.rb)\z},
    /\AGemfile(\.lock)?\z/, /\A\.rspec\z/, %r{\Aspec/support/},
    %r{\Aspec/(spec_helper|rails_helper)\.rb\z},
    %r{\Aapp/models/(current|city_connection)\.rb\z}, %r{\Aapp/events/platform\.rb\z},
    %r{\Aapp/jobs/(application_job\.rb|concerns/)}, /\ADockerfile/, %r{\Abin/}
  ].freeze

  DOCS = [/\.md\z/, %r{\A\.github/}, /\A\.gitignore\z/].freeze

  # Specs que rodam sempre, qualquer que seja a mudança.
  CORE_GLOBS = %w[spec/invariants/**/*_spec.rb spec/architecture/**/*_spec.rb
                  spec/security/**/*_spec.rb spec/support/*_spec.rb].freeze

  # Arquivo de config lido por poucos specs conhecidos: entram esses specs.
  CONFIG_SPECS = {
    # Catálogo de jobs (J9): a guarda, o leitor e as telas de Filas e Saúde.
    "config/job_catalog.yml" => %w[spec/architecture/job_catalog_spec.rb spec/services/job_catalog_spec.rb
                                   spec/queries/admin/queues_query_spec.rb spec/requests/admin/api/queues_spec.rb]
  }.freeze

  # Arquivo de config lido por muitos specs, que crescem com ele (cada job
  # recorrente novo traz um spec que lê o arquivo): entram os specs que citam o
  # nome do arquivo. A guarda dos argumentos (spec/architecture) roda no núcleo.
  CITED_CONFIGS = %w[config/recurring.yml config/recurring_platform.yml].freeze

  ROUTE_WORD = /\b(?:namespace|scope|resources?|get|post|patch|put|delete)\s+[:"']?(\w+)/.freeze

  module_function

  def call(changed:, map:, root:, routes_diff: "")
    files = map["files"].each_with_object({}) do |(k, v), h|
      h[norm(k)] = Array(v).map { |s| norm(s) }
    end
    core = glob(root, CORE_GLOBS)
    st = { root: root, files: files, full: false, reasons: [], map: Set.new, other: Set.new, core: core.to_set }

    changed.map { |f| norm(f) }.reject(&:empty?).uniq.each { |f| apply(f, st, routes_diff) }

    st[:reasons] << "núcleo"
    specs = (st[:map] | core.to_set | st[:other]).to_a.sort
    counts = count(st[:map], core.to_set, st[:other])
    Result.new(st[:full], specs, st[:reasons], map["sha"], map["generated_at"], counts)
  end

  def norm(path)
    path.to_s.strip.sub(%r{\A(\./)+}, "").squeeze("/")
  end

  def glob(root, patterns)
    patterns.flat_map { |g| Dir.glob(File.join(root, g)) }
           .map { |p| p.sub("#{root}/", "") }.sort.uniq
  end

  # Cada spec conta uma vez, na primeira categoria que o trouxe: mapa > núcleo > outros.
  def count(from_map, core, other)
    { "map" => from_map.size, "core" => (core - from_map).size,
      "other" => (other - from_map - core).size }
  end

  def full!(st, file, why)
    st[:full] = true
    st[:reasons] << "suíte completa: #{file} (#{why})"
  end

  def existing(st, specs)
    specs.select { |s| File.file?(File.join(st[:root], s)) }
  end

  def apply(file, st, routes_diff)
    if TRANSVERSAL.any? { |re| re.match?(file) }
      full!(st, file, "transversal")
    elsif DOCS.any? { |re| re.match?(file) }
      st[:reasons] << "docs: #{file} → só núcleo"
    elsif file.end_with?("_spec.rb") && file.start_with?("spec/")
      spec_alterado(file, st)
    elsif file.end_with?(".rb") && file.start_with?("app/", "lib/") && !file.start_with?("app/views/", "lib/tasks/")
      ruby_source(file, st)
    elsif CONFIG_SPECS.key?(file)
      found(st, file, "config", existing(st, CONFIG_SPECS.fetch(file)))
    elsif CITED_CONFIGS.include?(file)
      found(st, file, "config", useful(st, citing(st, File.basename(file))))
    elsif file == "config/routes.rb"
      routes(file, st, routes_diff)
    elsif (m = file.match(%r{\Aapp/views/([^/]+)/}))
      views = glob(st[:root], ["spec/requests/#{m[1]}/**/*_spec.rb", "spec/**/#{m[1]}/**/*_spec.rb"])
      found(st, file, "view", useful(st, views))
    elsif (m = file.match(%r{\Aconfig/locales/([^/.]+)\..*\.?yml\z}))
      found(st, file, "locale", all_specs(st).select { |s| s.include?(m[1]) })
    elsif (m = file.match(%r{\Alib/tasks/([^/]+)\.rake\z}))
      found(st, file, "task", glob(st[:root], ["spec/tasks/#{m[1]}*_spec.rb"]))
    elsif (m = file.match(%r{\Ascript/([^/]+)\.rb\z}))
      found(st, file, "script", glob(st[:root], ["spec/script/#{m[1]}_spec.rb"]))
    else
      full!(st, file, "sem regra — acrescente uma")
    end
  end

  def spec_alterado(file, st)
    if existing(st, [file]).empty?
      st[:reasons] << "spec apagado: #{file} (fora da seleção)"
    else
      st[:other] << file
      st[:reasons] << "spec alterado: #{file}"
    end
  end

  def all_specs(st)
    glob(st[:root], ["spec/**/*_spec.rb"])
  end

  def citing(st, name)
    all_specs(st).select { |s| File.read(File.join(st[:root], s), encoding: "UTF-8").include?(name) }
  end

  def found(st, file, kind, specs)
    return full!(st, file, "#{kind} sem spec") if specs.empty?

    st[:other].merge(specs)
    st[:reasons] << "#{kind}: #{file} → #{specs.size} specs"
  end

  # Mapa útil (não só núcleo) decide; senão, o espelho. O spec de mesmo nome
  # entra sempre que existir.
  def ruby_source(file, st)
    listed = existing(st, st[:files][file] || [])
    mapped = useful(st, listed)
    if mapped.empty?
      chosen = mirror(file, st, listed.empty? ? "sem mapa" : "mapa só com núcleo")
      same_name(file, st, chosen, st[:other]) if chosen
    else
      st[:map].merge(mapped)
      st[:reasons] << "mapa: #{file} → #{mapped.size} specs"
      same_name(file, st, mapped, st[:map])
    end
  end

  # Specs do diretório espelhado em spec/ (ou do glob de fallback); nil se foi
  # para a suíte completa.
  def mirror(file, st, label)
    dir = File.dirname(file)
    if dir == "app"
      full!(st, file, "sem espelho")
      return
    end

    target = dir.sub(%r{\A(app|lib)(/|\z)}) { $1 == "app" ? "spec/" : "spec/lib#{$2}" }
    specs = useful(st, glob(st[:root], ["#{target}/**/*_spec.rb"]))
    reason = "#{label}: #{file} → #{target}"
    if specs.empty?
      fallback = "spec/**/#{File.basename(dir)}"
      specs = useful(st, glob(st[:root], ["#{fallback}/**/*_spec.rb"]))
      if specs.empty?
        full!(st, file, "sem spec espelhado")
        return
      end
      reason = "#{label}: #{file} → #{fallback} (espelho #{target} vazio)"
    end

    st[:other].merge(specs)
    st[:reasons] << reason
    specs
  end

  # app/<tipo>/<ns…>/x.rb → spec/<tipo>/<ns…>/x_spec.rb; lib/<ns…>/x.rb → spec/lib/<ns…>/x_spec.rb.
  def same_name(file, st, chosen, bucket)
    spec = case file
           when %r{\Aapp/([^/]+)/(.+)\.rb\z} then "spec/#{$1}/#{$2}_spec.rb"
           when %r{\Alib/(.+)\.rb\z} then "spec/lib/#{$1}_spec.rb"
           end
    return if spec.nil? || chosen.include?(spec) || existing(st, [spec]).empty?

    bucket << spec
    st[:reasons] << "mesmo nome: #{spec}"
  end

  # Um conjunto que só tem specs do núcleo não diz nada sobre a mudança.
  def useful(st, specs)
    specs.all? { |s| st[:core].include?(s) } ? [] : specs
  end

  def routes(file, st, routes_diff)
    ids = routes_diff.to_s.lines.select { |l| l =~ /\A[+-](?![+-])/ }
                     .flat_map { |l| l.scan(ROUTE_WORD).flatten }.uniq
    specs = glob(st[:root], ["spec/requests/**/*_spec.rb"]).select { |s| ids.any? { |i| s.include?(i) } }
    return full!(st, file, "rotas sem identificador ou sem spec") if specs.empty?

    st[:other].merge(specs)
    st[:reasons] << "rotas: #{file} → #{specs.size} specs"
  end

  def run(argv, input: $stdin, out: $stdout)
    opts = {}
    OptionParser.new do |o|
      o.on("--map PATH") { |v| opts[:map] = v }
      o.on("--root DIR") { |v| opts[:root] = v }
      o.on("--routes-diff PATH") { |v| opts[:routes_diff] = v }
    end.parse!(argv)

    map = read_map(opts[:map])
    unless map
      out.puts JSON.generate("error" => "sem mapa")
      return 2
    end

    diff = opts[:routes_diff] && File.exist?(opts[:routes_diff]) ? File.read(opts[:routes_diff]) : ""
    r = call(changed: input.read.lines, map: map, root: File.expand_path(opts[:root] || "."), routes_diff: diff)
    out.puts JSON.generate("full" => r.full, "specs" => r.specs, "reasons" => r.reasons,
                           "map_sha" => r.map_sha, "map_generated_at" => r.map_generated_at,
                           "counts" => r.counts)
    0
  end

  def read_map(path)
    return unless path && File.file?(path)

    data = JSON.parse(File.read(path, encoding: "UTF-8"))
    data.is_a?(Hash) && data["files"].is_a?(Hash) ? data : nil
  rescue JSON::ParserError
    nil
  end
end

exit(TestSelect.run(ARGV)) if $PROGRAM_NAME == __FILE__
