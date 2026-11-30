# Validade da autorização por laudo (módulo 26b; Valor 9; Q9, Q22), em
# competências `AAAAMM`. `from` é a competência da oferta. APAC: `until` =
# from + VALIDITY_EXTRA_MONTHS; OCI: as `oci_validity_competences` de
# config/regulation/procedures.yml (2 para toda OCI, Q22: from + 1); AIH:
# `until` nulo até o principal realizado (Validity.close_aih!, Task 10). O
# BPA não tem validade.
#
# close_aih! (Task 10; Valor 9; Q9; guarda da autorização, regra 4): o
# principal da AIH realizado fecha `valid_until_competence` na competência do
# realizado (a internação, tomada como a da alta) + AIH_AFTER_DISCHARGE_MONTHS,
# uma vez (de nulo para valor). O chamador já travou o pedido.
module Regulation
  module Validity
    PROCEDURES_PATH = Rails.root.join("config/regulation/procedures.yml")

    module_function

    # -> [from, until] (textos AAAAMM ou nil)
    def for(kind:, competence:)
      return [ nil, nil ] unless ApacCatalog::LAUDO_KINDS.include?(kind)
      return [ competence, nil ] if kind == "aih"

      [ competence, shift(competence, extra_months(kind)) ]
    end

    # -> true quando fechou; false (não é AIH ou já fechada).
    def close_aih!(authorization:, performed_on:)
      return false unless authorization.authorization_kind == "aih" && authorization.valid_until_competence.nil?

      authorization.update!(valid_until_competence: shift(performed_on.strftime("%Y%m"), ApacCatalog::AIH_AFTER_DISCHARGE_MONTHS))
      true
    end

    def extra_months(kind)
      return oci_validity_competences - 1 if kind == "oci"

      ApacCatalog::VALIDITY_EXTRA_MONTHS.fetch(kind)
    end

    # AAAAMM + n meses.
    def shift(competence, months)
      Date.new(competence[0, 4].to_i, competence[4, 2].to_i, 1).advance(months: months).strftime("%Y%m")
    end

    def oci_validity_competences
      @oci_validity_competences ||= Integer(YAML.safe_load_file(PROCEDURES_PATH).fetch("oci_validity_competences"))
    end

    private_class_method :extra_months, :oci_validity_competences
  end
end
