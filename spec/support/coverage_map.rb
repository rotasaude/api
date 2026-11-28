require "json"
require "time"
require "fileutils"
require "coverage"

# Mapa de cobertura por spec: para cada arquivo de app/ e lib/, quais arquivos
# de spec o exercitam. Só liga com RS_COVERAGE_MAP=1; desligado, nada é
# registrado e a suíte não muda. Reaproveita o Coverage que o SimpleCov já
# iniciou em spec_helper.rb (nunca chama Coverage.start). Sem Rails: a raiz é
# o diretório corrente.
module CoverageMap
  TRACKED_DIRS = %w[app lib].freeze

  def self.enabled?(env = ENV)
    env["RS_COVERAGE_MAP"] == "1"
  end

  # Caminhos (relativos a root) de app/ e lib/ cuja contagem de linha subiu
  # entre os dois instantâneos. Arquivo ausente em `before` conta como zeros.
  def self.touched(before, after, root:)
    prefix = File.join(root, "")
    after.filter_map do |path, value|
      next unless path.start_with?(prefix)

      relative = path.delete_prefix(prefix)
      next unless TRACKED_DIRS.any? { |dir| relative.start_with?("#{dir}/") }

      old = lines_of(before[path])
      relative if lines_of(value).each_with_index.any? { |count, i| count.to_i > old[i].to_i }
    end.sort
  end

  def self.lines_of(value)
    value.is_a?(Hash) ? Array(value[:lines]) : Array(value)
  end

  class Recorder
    def initialize(root:)
      @root = root
      @map = Hash.new { |hash, key| hash[key] = [] }
    end

    def record(spec_path, files)
      spec = spec_path.to_s.delete_prefix("./")
      files.each { |file| @map[file] << spec }
    end

    def to_h(sha:, generated_at:)
      {
        "sha" => sha,
        "generated_at" => generated_at,
        "files" => @map.sort.to_h { |file, specs| [file, specs.uniq.sort] }
      }
    end

    def write(path, sha:)
      FileUtils.mkdir_p(File.dirname(path.to_s))
      File.write(path.to_s, JSON.pretty_generate(to_h(sha: sha, generated_at: Time.now.utc.iso8601)))
    end
  end
end

if CoverageMap.enabled?
  recorder = CoverageMap::Recorder.new(root: Dir.pwd)
  snapshot = nil

  RSpec.configure do |config|
    config.before(:context) do
      snapshot = Coverage.peek_result if self.class.metadata[:parent_example_group].nil?
    end

    config.after(:context) do
      next unless self.class.metadata[:parent_example_group].nil? && snapshot

      recorder.record(
        self.class.metadata[:file_path],
        CoverageMap.touched(snapshot, Coverage.peek_result, root: Dir.pwd)
      )
    end

    config.after(:suite) do
      recorder.write(File.join(Dir.pwd, "log/test-map/api.json"), sha: ENV.fetch("RS_COVERAGE_SHA", "unknown"))
    end
  end
end
