# Regras de uma linha da FPO (módulo 26b; Q9, Q10; pré-voo A-c6, A-n3), comuns à
# edição linha a linha (SaveFpoLine) e à planilha (FpoCsv). Os CHECKs de
# `fpo_lines` (Task 3) são a última barreira; aqui sai o código da recusa.
#
# - competência `AAAAMM`;
# - prestador da cidade, ativo, de CEILING_PROVIDER_KINDS (`ppi` fica fora do teto);
# - nível de FPO_LEVELS e código só de dígitos com o tamanho do nível; havendo
#   SIGTAP na competência da linha (ou, sem ela, na anterior mais próxima:
#   `Terminology::Sigtap.release_for`), o procedimento existe na release, e o
#   grupo/subgrupo/forma é prefixo de algum procedimento dela; sem release
#   nenhuma, só formato e tamanho;
# - financiamento `mac`, `faec` ou `credits` (`other` nunca tem linha);
#   `(financing = 'faec') = (faec_program IS NOT NULL)`, com o programa de
#   config/regulation/faec_programs.yml; FAEC só por procedimento.
module Regulation
  module FpoRules
    COMPETENCE = /\A\d{4}(0[1-9]|1[0-2])\z/
    DIGITS = /\A\d+\z/
    FINANCINGS = ApacCatalog::CEILING_FINANCINGS
    MAX_QUANTITY = 2_147_483_647
    MAX_CENTS = 999_999_999_999_999
    FAEC_PROGRAMS_PATH = Rails.root.join("config/regulation/faec_programs.yml")

    module_function

    def faec_programs = (@faec_programs ||= YAML.safe_load_file(FAEC_PROGRAMS_PATH).fetch("programs").map { |row| row.fetch("code") }.to_set.freeze)
    def competence?(value) = value.is_a?(String) && value.match?(COMPETENCE)
    def ceiling_provider?(provider) = provider.present? && provider.active && ApacCatalog::CEILING_PROVIDER_KINDS.include?(provider.kind)
    def quantity?(value) = value.is_a?(Integer) && value.between?(0, MAX_QUANTITY)
    def cents?(value) = value.is_a?(Integer) && value.between?(0, MAX_CENTS)

    # Códigos de recusa da competência, nível, código, financiamento e programa,
    # na ordem das colunas. `codes`: um Codes reaproveitado entre as linhas.
    def errors(competence:, level:, code:, financing:, faec_program:, codes: Codes.new)
      found = []
      found << "invalid_competence" unless competence?(competence)
      level_ok = ApacCatalog::FPO_LEVELS.key?(level)
      if !level_ok
        found << "invalid_level"
      elsif !codes.known?(level: level, code: code, competence: competence)
        found << "invalid_code"
      end
      if FINANCINGS.include?(financing)
        faec = financing == "faec"
        found << "invalid_faec_program" if faec ? !faec_programs.include?(faec_program) : !faec_program.nil?
        found << "faec_not_procedure" if faec && level_ok && level != "procedure"
      else
        found << "invalid_financing"
      end
      found
    end

    # Códigos SIGTAP por release, lidos uma vez (a planilha confere milhares de linhas).
    class Codes
      def initialize
        @releases = {}
        @prefixes = {}
      end

      def known?(level:, code:, competence:)
        size = ApacCatalog::FPO_LEVELS.fetch(level)
        return false unless code.is_a?(String) && code.match?(DIGITS) && code.length == size

        release = release_for(competence)
        return true unless release

        prefixes(release, size).include?(code)
      end

      private

      def release_for(competence)
        return nil unless FpoRules.competence?(competence)

        @releases.fetch(competence) { @releases[competence] = Terminology::Sigtap.release_for(competence) }
      end

      def prefixes(release, size)
        @prefixes[[ release.id, size ]] ||= all_codes(release).map { |code| code[0, size] }.to_set
      end

      def all_codes(release) = (@prefixes[[ release.id, :all ]] ||= SigtapProcedure.where(release_id: release.id).pluck(:code))
    end
  end
end
