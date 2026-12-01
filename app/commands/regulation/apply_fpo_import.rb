# Aplicação da importação conferida da FPO (módulo 26b; Q2, Q10), com step-up
# no controller. Numa transação, com a importação travada (FOR UPDATE) e
# conferida (`validated` na `expected_version`): cada linha válida cria a
# linha da FPO ou, se a (competência, prestador, nível, código,
# financiamento, programa) já existe, atualiza `quantity`, `amount_cents` e
# `complement_cents_per_unit` com version + 1 (a igual não muda). As linhas
# vão na ordem da chave (travas sempre na mesma ordem).
#
# Onda final (2): o prestador de cada linha válida é reconferido na aplicação
# (FpoRules.ceiling_provider?: existe, ativo e de teto); o que deixou de estar
# desde a conferência fica fora, com o código de linha `provider_not_found`
# (o do "CNES sem prestador" da conferência) — as outras linhas entram.
#
# A importação só muda o que a guarda (rota_fpo_import_guard) deixa no passo
# validated → applied: `status`, `report` (o da conferência mais
# lines_created/lines_updated/lines_unchanged/lines_refused e refused_lines,
# os números das linhas recusadas na aplicação — as `rows` não mudam; a
# listagem paginada as mostra recusadas), `applied_at`, `applied_by_user_id` e
# version + 1.
#
# Duas aplicações ou uma edição criando a mesma linha ao mesmo tempo: o índice
# único recusa e tudo volta (fpo_import_changed; reler e aplicar de novo).
module Regulation
  module ApplyFpoImport
    KEY = %w[competence care_provider_id level code financing faec_program].freeze
    VALUES = %w[quantity amount_cents complement_cents_per_unit].freeze

    module_function

    # -> Result.ok(import:) | fail(:expected_version_required | :fpo_import_changed)
    def call(import:, expected_version:, by:, now: Time.current)
      return Result.fail(:expected_version_required) unless expected_version.is_a?(Integer)

      FpoImport.transaction(requires_new: true) do
        locked = FpoImport.lock.find(import.id)
        next Result.fail(:fpo_import_changed) unless locked.status == "validated" && locked.version == expected_version

        valid = locked.rows.select { |row| row["status"] == "valid" }
        refused = refused_lines(valid)
        kept = valid.reject { |row| refused.include?(row["line"]) }
        counts = apply_rows(kept.sort_by { |row| row.values_at(*KEY).map(&:to_s) }, by)
                 .merge("lines_refused" => refused.size, "refused_lines" => refused)
        locked.update!(status: "applied", report: locked.report.merge(counts), applied_at: now, applied_by_user: by,
                       version: locked.version + 1)
        Result.ok(import: locked)
      end
    rescue ActiveRecord::RecordNotUnique
      Result.fail(:fpo_import_changed)
    end

    # Os números das linhas cujo prestador não é mais de teto (inativo ou apagado da lista). -> [Integer]
    def refused_lines(rows)
      providers = CareProvider.where(id: rows.map { |row| row["care_provider_id"] }.uniq).index_by(&:id)
      rows.reject { |row| FpoRules.ceiling_provider?(providers[row["care_provider_id"]]) }.map { |row| row["line"] }.sort
    end

    def apply_rows(rows, by)
      counts = { "lines_created" => 0, "lines_updated" => 0, "lines_unchanged" => 0 }
      rows.each do |row|
        line = FpoLine.lock.find_by(row.slice(*KEY))
        if line.nil?
          FpoLine.create!(row.slice(*KEY, *VALUES).merge("created_by_user_id" => by.id, "updated_by_user_id" => by.id))
          counts["lines_created"] += 1
        elsif line.attributes.slice(*VALUES) == row.slice(*VALUES)
          counts["lines_unchanged"] += 1
        else
          line.update!(row.slice(*VALUES).merge("version" => line.version + 1, "updated_by_user_id" => by.id))
          counts["lines_updated"] += 1
        end
      end
      counts
    end

    private_class_method :refused_lines, :apply_rows
  end
end
