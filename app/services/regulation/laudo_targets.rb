# Alvo por laudo (módulo 26b, Valor 5; contrato Q6): o segundo caminho do G11.
# Pelos instrumentos de registro da SIGTAP da release (config/regulation/procedures.yml):
# - bpa: grupo em `groups` e algum instrumento em `bpa_instruments` (a regra do 26a);
# - apac: grupo em `groups`, algum em `apac_instruments` e nenhum de BPA;
# - aih: grupo em `groups`, algum em `aih_instruments` (só o 03; o 04, AIH especial,
#   não é pedido sozinho) e nenhum de BPA;
# - oci: grupo `oci_group` (09) e algum em `apac_instruments`.
# Só procedimento: o tipo por laudo exige target_type "procedure" (quem chama confere).
module Regulation
  module LaudoTargets
    PROCEDURES_PATH = Rails.root.join("config/regulation/procedures.yml")
    RULE_KEYS = %w[groups bpa_instruments apac_instruments aih_instruments oci_group].freeze

    module_function

    def accepts?(kind:, code:, release:)
      return false unless release && code.is_a?(String) && ApacCatalog::KINDS.include?(kind)

      instruments = SigtapProcedureInstrument.where(release_id: release.id, procedure_code: code).pluck(:instrument_code)
      accepts_instruments?(kind, code, instruments)
    end

    # Os códigos da release que o `kind` aceita (o índice da busca), numa consulta só.
    def codes(kind:, release:)
      return [] unless release && ApacCatalog::KINDS.include?(kind)

      SigtapProcedureInstrument.where(release_id: release.id).pluck(:procedure_code, :instrument_code)
                               .group_by(&:first)
                               .select { |code, rows| accepts_instruments?(kind, code, rows.map(&:last)) }.keys
    end

    # Q24: tipo 1; e também o 5 quando o principal é do grupo 09.
    def compatible_types(principal_code)
      principal_code.to_s[0, 2] == oci_group ? ApacCatalog::OCI_COMPATIBLE_TYPES : ApacCatalog::COMPATIBLE_TYPES
    end

    # O grupo SIGTAP da OCI (procedures.yml `oci_group`).
    def oci_group = rules.fetch("oci_group")

    def accepts_instruments?(kind, code, instruments)
      return false if instruments.empty?

      bpa = instruments.intersect?(rules.fetch("bpa_instruments"))
      in_groups = rules.fetch("groups").include?(code[0, 2])
      case kind
      when "bpa" then in_groups && bpa
      when "apac" then in_groups && !bpa && instruments.intersect?(rules.fetch("apac_instruments"))
      when "aih" then in_groups && !bpa && instruments.intersect?(rules.fetch("aih_instruments"))
      when "oci" then code[0, 2] == rules.fetch("oci_group") && instruments.intersect?(rules.fetch("apac_instruments"))
      else false
      end
    end

    def rules = (@rules ||= YAML.safe_load_file(PROCEDURES_PATH).slice(*RULE_KEYS).freeze)
    private_class_method :accepts_instruments?, :rules
  end
end
