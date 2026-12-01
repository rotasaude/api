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

    # Linhas da FPO (Q9, Q13), em lote: o nome SIGTAP do procedimento (na
    # release da competência da linha, A-c6; nulo nos outros níveis), o
    # reservado (reservas vivas) e o saldo.
    def fpo_lines(lines)
      lines = lines.to_a
      reserved = FpoReservation.live.where(fpo_line_id: lines.map(&:id)).group(:fpo_line_id).sum(:cents)
      names = procedure_names(lines)
      lines.map do |line|
        cents = reserved.fetch(line.id, 0)
        provider = line.care_provider
        { id: line.id, competence: line.competence, care_provider: { id: provider.id, name: provider.name, kind: provider.kind },
          level: line.level, code: line.code, name: names[[ line.competence, line.code ]], financing: line.financing,
          faec_program: line.faec_program, quantity: line.quantity, amount_cents: line.amount_cents,
          complement_cents_per_unit: line.complement_cents_per_unit, reserved_cents: cents, balance_cents: line.amount_cents - cents,
          version: line.version }
      end
    end

    # Importação da FPO (Q10): a situação e o relatório resumido. Nunca o
    # arquivo nem o hash dele. Onda final (3): sem as linhas — elas vêm da
    # listagem paginada (fpo_import_row, GET .../fpo_imports/:id/rows).
    def fpo_import(import)
      { id: import.id, status: import.status, version: import.version, created_at: import.created_at.iso8601,
        applied_at: import.applied_at&.iso8601, report: import.report }
    end

    # Uma linha conferida da importação. A recusada na aplicação (o prestador
    # deixou de ser de teto, onda final 2: report.refused_lines) sai `error`
    # com provider_not_found.
    def fpo_import_row(row, refused)
      return row unless refused.include?(row["line"])

      row.merge("status" => "error", "error_codes" => (Array(row["error_codes"]) | %w[provider_not_found]))
    end

    # { [competência, código] => nome } dos procedimentos das linhas.
    def procedure_names(lines)
      lines.select { |line| line.level == "procedure" }.group_by(&:competence).each_with_object({}) do |(competence, group), names|
        release = Terminology::Sigtap.release_for(competence)
        next unless release

        SigtapProcedure.where(release_id: release.id, code: group.map(&:code)).pluck(:code, :name)
                       .each { |code, name| names[[ competence, code ]] = name }
      end
    end
    private_class_method :procedure_names
  end
end
