# Número da autorização APAC/AIH (módulo 26b; Valor 6, Q8; contrato §4): UF (2
# primeiros do IBGE da cidade) + ano (2) + 5º dígito + sequencial (7) + DV
# (Regulation::CheckDigit, Q19). O sequencial sai da faixa ativa do tipo
# (RANGE_KIND: OCI usa a de APAC), do dígito e do ano de `today`, a de menor
# `first_number` com sobra, travada FOR UPDATE; `next_number` sobe um.
#
# A faixa é escolhida sem trava e só então travada e relida: com ORDER BY e
# LIMIT, o FOR UPDATE do Postgres pode devolver zero linhas quando a escolhida
# esgota enquanto se espera a trava, mesmo havendo a seguinte. A releitura
# esgotada volta à busca (a faixa nunca some e `next_number` só sobe, então o
# laço termina). Chame dentro da transação de quem grava o número: a trava vale
# até o commit dela.
module Regulation
  module AuthorizationNumber
    class Exhausted < StandardError; end

    module_function

    # kind: apac | oci | aih. -> o número de 13 dígitos (texto) |
    # raise Exhausted (sem faixa utilizável; o comando devolve 409 number_range_exhausted).
    def next!(kind:, fifth_digit:, today: Time.zone.today)
      range_kind = ApacCatalog::RANGE_KIND.fetch(kind)
      AuthorizationNumberRange.transaction do
        loop do
          range = usable(range_kind, fifth_digit, today.year).order(:first_number, :id).first
          raise Exhausted unless range

          range.lock!
          next unless range.active && range.next_number <= range.last_number

          number = compose(year: range.year, fifth_digit: range.fifth_digit, sequence: range.next_number)
          range.update!(next_number: range.next_number + 1)
          break number
        end
      end
    end

    # O número inteiro de uma posição da faixa (também para a resposta da faixa).
    def compose(year:, fifth_digit:, sequence:, uf: uf2)
      twelve = "#{uf}#{format('%02d', year % 100)}#{fifth_digit}#{format('%07d', sequence)}"
      twelve + CheckDigit.for(twelve)
    end

    def uf2
      ibge = CityProfile.current&.ibge_code
      raise ArgumentError, "city_profile.ibge_code missing" if ibge.blank?

      ibge[0, 2]
    end

    def usable(kind, fifth_digit, year)
      AuthorizationNumberRange.active.where(kind: kind, fifth_digit: fifth_digit, year: year)
                              .where("next_number <= last_number")
    end

    private_class_method :usable
  end
end
