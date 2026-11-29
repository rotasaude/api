# Grupo de programa de um material do CATMAT (config/supplies/groups.yml).
module Supplies
  module Groups
    PATH = Rails.root.join("config/supplies/groups.yml")

    module_function

    def for(pdm_name:, description:)
      text = Medications::Substances.key("#{pdm_name} #{description}")
      rules.each { |group, patterns| return group if patterns.all? { |pattern| pattern.match?(text) } }
      "other"
    end

    # [[group, [Regexp, ...]], ...] — termos como palavra inteira; o texto já vem
    # sem pontuação (Substances.key), então "P/ ESTOMIA" fica "P ESTOMIA".
    def rules
      @rules ||= YAML.load_file(PATH).fetch("rules").map do |rule|
        [ rule.fetch("group"), rule.fetch("all").map { |terms| /\b(?:#{terms.join('|')})\b/ } ]
      end
    end
    private_class_method :rules
  end
end
