# A linha da FPO de um procedimento (módulo 26b; contrato §4; Valor 8; Q9;
# pré-voo A-n10): a de nível mais específico (procedimento → forma de
# organização → subgrupo → grupo, a ordem de ApacCatalog::FPO_LEVELS) cujo
# código é prefixo do procedimento, com a mesma competência, prestador,
# financiamento e programa FAEC. Só leitura: quem reserva trava a linha
# (Task 8).
module Regulation
  module FpoPick
    PROCEDURE = /\A\d{10}\z/
    RANK = ApacCatalog::FPO_LEVELS.keys.each_with_index.to_h.freeze

    module_function

    # provider: CareProvider. -> FpoLine | nil
    def call(competence:, provider:, code:, financing:, faec_program:)
      return nil unless provider && code.is_a?(String) && code.match?(PROCEDURE)

      prefixes = ApacCatalog::FPO_LEVELS.values.map { |size| code[0, size] }
      FpoLine.where(competence: competence, care_provider_id: provider.id, financing: financing,
                    faec_program: financing == "faec" ? faec_program : nil, code: prefixes)
             .min_by { |line| RANK.fetch(line.level) }
    end

    # Valor da reserva (Q9): (SA + SH + SP do procedimento na release da
    # competência + o complemento por unidade da linha) × quantidade. Valor
    # SIGTAP nulo (ou procedimento ausente) conta 0.
    def cents(line:, procedure:, quantity:)
      (procedure&.amount_total_cents.to_i + line.complement_cents_per_unit) * quantity
    end
  end
end
