# Programas de insumos (módulo 27): CID aceito e grupos de cada um
# (config/supplies/programs.yml; grupos em Supplies::Catalog::PROGRAM_GROUPS).
module SupplyPrograms
  module Programs
    PATH = Rails.root.join("config/supplies/programs.yml")
    CID10 = /\A[A-Z]\d{2}\d{0,2}\z/

    module_function

    # CID-10 válido (com ou sem ponto) e, se o programa lista prefixos, sob um deles.
    def cid_allowed?(program, cid10)
      return false unless Supplies::Catalog::PROGRAMS.include?(program) && cid10.is_a?(String)

      code = cid10.strip.upcase.delete(".")
      return false unless code.match?(CID10)

      prefixes = config.fetch(program).fetch("cid_prefixes")
      prefixes.empty? || prefixes.any? { |prefix| code.start_with?(prefix) }
    end

    def groups(program) = Supplies::Catalog::PROGRAM_GROUPS.fetch(program)

    def config = @config ||= YAML.load_file(PATH)
    private_class_method :config
  end
end
