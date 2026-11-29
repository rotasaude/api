# Código SIGTAP do material de estomia (config/supplies/ostomy_sigtap.yml).
# Regra `review: true` não vale em ambiente publicado (Rota.deployed?: produção
# e staging; nil): a correspondência só é
# conferida na entrega (Task 13).
module Supplies
  module SigtapMap
    PATH = Rails.root.join("config/supplies/ostomy_sigtap.yml")

    module_function

    def for(pdm_code:, pdm_name:, description:)
      text = I18n.transliterate("#{pdm_name} #{description}").upcase.squish
      return nil unless config.fetch("require_all").all? { |term| text.include?(term) }

      rule = config.fetch("rules").find do |r|
        r.fetch("pdm") == pdm_code && r.fetch("terms").all? { |term| text.include?(term) } && !(r["review"] && Rota.deployed?)
      end
      rule&.fetch("sigtap_code")
    end

    def config = @config ||= YAML.load_file(PATH)
    private_class_method :config
  end
end
