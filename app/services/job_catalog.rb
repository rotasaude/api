# Catálogo de jobs (J9): código estável, nome humano e grupo de cada job e de
# cada tarefa command: dos recurring*.yml, lidos de config/job_catalog.yml
# (guardado por spec/architecture/job_catalog_spec.rb). Lido uma vez e
# congelado.
module JobCatalog
  PATH = Rails.root.join("config/job_catalog.yml")

  WEEKDAYS = {
    "sunday" => "todo domingo", "monday" => "toda segunda", "tuesday" => "toda terça",
    "wednesday" => "toda quarta", "thursday" => "toda quinta", "friday" => "toda sexta",
    "saturday" => "todo sábado"
  }.freeze
  HOME_TIME_ZONE = "America/Sao_Paulo".freeze

  module_function

  # { code:, label:, group:, description: } ou nil.
  def for_class(name) = table.fetch(:jobs)[name.to_s]

  # Entrada de uma tarefa command: pela chave do recurring*.yml, ou nil.
  def for_task(key) = table.fetch(:tasks)[key.to_s]

  # Agenda do Solid Queue (texto do Fugit) em português; o que não reconhece
  # volta como veio.
  def schedule_label(raw)
    return raw if raw.blank?

    text = raw.to_s.strip
    case text
    when "every minute" then "a cada 1 min"
    when /\Aevery (\d+) minutes\z/ then "a cada #{$1} min"
    when "every hour" then "toda hora"
    when /\Aevery hour at minute (\d+)\z/ then "toda hora, min #{$1}"
    when /\Aevery (day|#{WEEKDAYS.keys.join("|")}) at (\d{1,2})(?::(\d{2}))?(am|pm)(?: (\S+))?\z/
      day = $1 == "day" ? "todo dia" : WEEKDAYS.fetch($1)
      label = "#{day} às #{clock($2.to_i, $3, $4)}"
      $5.nil? || $5 == HOME_TIME_ZONE ? label : "#{label} (#{$5})"
    else text
    end
  end

  def clock(hour, minute, meridian)
    hour %= 12
    hour += 12 if meridian == "pm"
    minute.nil? || minute == "00" ? "#{hour}h" : "#{hour}h#{minute}"
  end

  def table
    @table ||= begin
      data = YAML.safe_load_file(PATH)
      entries = ->(section) { data.fetch(section).transform_values { |e| entry(e) }.freeze }
      { jobs: entries.call("jobs"), tasks: entries.call("tasks") }.freeze
    end
  end

  def entry(raw)
    { code: raw.fetch("code"), label: raw.fetch("name"), group: raw.fetch("group"),
      description: raw.fetch("description") }.transform_values(&:freeze).freeze
  end
end
