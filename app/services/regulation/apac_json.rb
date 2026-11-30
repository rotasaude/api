# Formas JSON do módulo 26b (regulação por laudo). Só ids e dados
# administrativos: nada do laudo.
module Regulation
  module ApacJson
    module_function

    # Faixa de numeração (Q8): o sequencial de 7 dígitos e o número inteiro de
    # 13 com o DV. Esgotada (next_number além do last_number) → remaining 0 e
    # next_authorization_number nulo. Cidade sem IBGE → os três números nulos.
    def range(r)
      remaining = [ r.last_number - r.next_number + 1, 0 ].max
      uf = CityProfile.current&.ibge_code.presence&.slice(0, 2)
      number = lambda do |sequence|
        uf && AuthorizationNumber.compose(year: r.year, fifth_digit: r.fifth_digit, sequence: sequence, uf: uf)
      end
      { id: r.id, kind: r.kind, fifth_digit: r.fifth_digit, year: r.year,
        first_number: r.first_number, last_number: r.last_number, next_number: r.next_number,
        first_authorization_number: number.call(r.first_number), last_authorization_number: number.call(r.last_number),
        next_authorization_number: remaining.positive? ? number.call(r.next_number) : nil,
        remaining: remaining, active: r.active }
    end
  end
end
