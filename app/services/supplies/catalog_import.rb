# Importação do CATMAT classes 6515 e 6550 (módulo 27; D1, D2). Molde de
# Medications::CatalogImport: a release nasce `importing` FORA da transação (a
# falha fica registrada); a fonte (itens das duas classes e as unidades de
# fornecimento) é lida INTEIRA antes de tocar o catálogo; a diferença, a
# ativação e a auditoria entram numa transação só. Item estável por código:
# `changed` = descrição, unidade ou grupo diferente (ou volta de `removed`);
# `removed` = sumiu da fonte (nunca apagado). Fonte que encolhe para menos da
# metade do ativo, em QUALQUER classe (a guarda é por class_code: uma classe
# vazia não se esconde atrás da outra), é recusada (`suspicious_drop`). Só toca SupplyCatalogRelease:
# a release do catálogo de medicamentos segue como está.
module Supplies
  module CatalogImport
    MIN_SHARE = 0.5
    class SuspiciousDrop < StandardError; end
    UPDATABLE = %i[class_code pdm_code pdm_name description supply_unit unit_review sigtap_code group source_updated_at status hidden
                   search_text last_release_id updated_at].freeze
    COMPARED = %i[description supply_unit unit_review sigtap_code group status].freeze

    module_function

    def call(by:, class_codes: Catalog::CLASS_CODES, client_for: ->(code) { Medications::Catmat::Client.new(class_code: code) },
             now: Time.current)
      # A importação que morreu no meio (processo derrubado) não trava a próxima.
      Medications::ReleaseLifecycle.fail_stale!(SupplyCatalogRelease)
      release = begin
        SupplyCatalogRelease.create!(source: Catalog::SOURCE, imported_by: by.to_s.first(80), imported_at: now, status: "importing")
      rescue ActiveRecord::RecordNotUnique
        return Result.fail(:import_in_progress)
      end
      clients = class_codes.map { |code| client_for.call(code) }
      rows = clients.flat_map(&:fetch_all).uniq(&:catmat_code)
      units = clients.first.fetch_units
      drop_guard!(rows)

      counts = PlatformRecord.transaction(requires_new: true) { apply!(release, rows, units, now) }
      Result.ok(release: release.reload, **counts)
    rescue Medications::Catmat::Client::Unavailable => e
      failed(release, :source_unavailable, e)
    rescue Medications::Catmat::Client::Incomplete => e
      failed(release, :incomplete_source, e)
    rescue SuspiciousDrop => e
      failed(release, :suspicious_drop, e)
    rescue StandardError => e
      failed(release, :import_failed, e, message: e.class.name)
    end

    def apply!(release, rows, units, now)
      existing = SupplyCatalogItem.lock.to_h { |item| [ item.catmat_code, item.slice(*COMPARED).symbolize_keys ] }
      added = changed = 0
      records = rows.map do |row|
        description = row.description.strip
        unit, review = Units.pick(units[row.pdm_code])
        record = { catmat_code: row.catmat_code, class_code: row.class_code, pdm_code: row.pdm_code, pdm_name: row.pdm_name.strip,
                   description: description, supply_unit: unit, unit_review: review,
                   sigtap_code: SigtapMap.for(pdm_code: row.pdm_code, pdm_name: row.pdm_name, description: description),
                   group: Groups.for(pdm_name: row.pdm_name, description: description), status: "active", hidden: false,
                   source_updated_at: row.updated_at }
        before = existing[row.catmat_code]
        if before.nil? then added += 1
        elsif before != record.slice(*COMPARED) then changed += 1
        end
        record.merge(search_text: search_text(row.pdm_name, description), first_release_id: release.id, last_release_id: release.id,
                     created_at: now, updated_at: now)
      end
      records.each_slice(1_000) { |slice| SupplyCatalogItem.upsert_all(slice, unique_by: :catmat_code, update_only: UPDATABLE, record_timestamps: false) }
      gone = SupplyCatalogItem.where(status: "active").where.not(catmat_code: rows.map(&:catmat_code))
      removed = gone.update_all(status: "removed", last_release_id: release.id, updated_at: now)
      SupplyCatalogRelease.active.where.not(id: release.id).lock.each { |old| old.update!(status: "superseded") }
      release.update!(status: "active", activated_at: now, items_count: rows.size,
                      hidden_count: SupplyCatalogItem.where(status: "active", hidden: true).count,
                      added_count: added, changed_count: changed, removed_count: removed)
      Platform.audit("supply_catalog.imported", release_id: release.id, added: added, changed: changed, removed: removed)
      { added: added, changed: changed, removed: removed }
    end

    # Por classe: a classe com ativos que volta com menos da metade deles.
    def drop_guard!(rows)
      read = rows.map(&:class_code).tally
      SupplyCatalogItem.where(status: "active").group(:class_code).count.each do |class_code, active|
        found = read.fetch(class_code, 0)
        raise SuspiciousDrop, "classe #{class_code}: lidos #{found} de #{active} ativos" if found < active * MIN_SHARE
      end
    end

    def search_text(pdm_name, description) = I18n.transliterate([ pdm_name, description ].join(" ")).upcase.squish

    # Nunca mascara o erro original; a mensagem não leva corpo de resposta.
    def failed(release, reason, error, message: error.message)
      Medications::ReleaseLifecycle.mark_failed(release)
      Result.fail(reason, message: message.to_s.truncate(300))
    end
    private_class_method :apply!, :drop_guard!, :failed
  end
end
