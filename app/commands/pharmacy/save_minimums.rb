# Substitui a lista de estoque mínimo de um local (ADR 0045; contrato §3).
# `rows`: lista de até `MAX_MINIMUM_ROWS` (500) `{ "catalog_item_id" | "supply_catalog_item_id", "minimum" }`
# (uma chave só por linha; módulo 27: material do catálogo da plataforma, ativo)
# (mais que isso → `invalid_request` `path: "minimums"`); o item precisa estar ATIVO
# no catálogo da plataforma e não pode se repetir; `minimum` é a quantidade como
# no papel (String com ponto, até 2 casas; "0" vale e desliga o alerta).
#
# `supplies:` (Supplies::Gate.usable?, lido fora da transação): ligado, a troca
# vale para as duas chaves; desligado, só para medicamento (o mínimo de insumo
# gravado fica como está) e linha de insumo → `feature_disabled` (feature
# `pharmacy_supplies`).
#
# O mínimo nunca é apagado (trigger): "substituir" é gravar os da lista e levar
# a 0 os que sobraram no local. Por isso o GET só mostra os maiores que zero.
#
# Todas as recusas voltam de uma vez: `error`/`path` do primeiro e
# `problems: [ { path, error } ]` com todos (`minimums[i].catalog_item_id`,
# `minimums[i].minimum`, `minimums[i]`). Nada é gravado se houver recusa.
# Evento `pharmacy.settings_changed` (subject `minimums`) só com ids, e só
# quando a lista efetiva muda.
module Pharmacy
  module SaveMinimums
    module_function

    # -> Result.ok(changed:) | fail(:invalid_request, details: { path: "minimums", problems: [ … ] }) |
    # fail(<primeiro erro>, details: { path:, problems: [ { path:, error: } ] }).
    def call(location:, rows:, by:, supplies: false)
      unless rows.is_a?(Array) && rows.size <= Catalog::MAX_MINIMUM_ROWS
        return Result.fail(:invalid_request, details: { path: "minimums", problems: [ problem("minimums", :invalid_request) ] })
      end

      if !supplies && rows.any? { |row| row.is_a?(Hash) && row.key?("supply_catalog_item_id") }
        return Result.fail(:feature_disabled, details: { feature: Supplies::Gate::KEY })
      end

      wanted, problems = validate(rows)
      if problems.any?
        first = problems.first
        return Result.fail(first[:error], details: { path: first[:path], problems: problems })
      end

      StockMinimum.transaction(requires_new: true) do
        # Duas trocas da lista do mesmo local não se misturam.
        StockLocation.lock.find(location.id)
        changed = replace(location, wanted, by, supplies: supplies)
        DomainEvents.publish("pharmacy.settings_changed", subject: "minimums", stock_location_id: location.id, user_id: by.id) if changed
        Result.ok(changed: changed)
      end
    end

    # -> [{ [kind, item_id] => BigDecimal }, problems]; kind = :medication |
    # :supply (a linha leva uma chave só: as duas → `invalid_request`).
    def validate(rows)
      active = {
        catalog_item_id: active_ids(MedicationCatalogItem, rows, "catalog_item_id"),
        supply_catalog_item_id: active_ids(SupplyCatalogItem, rows, "supply_catalog_item_id")
      }
      wanted = {}
      problems = []
      rows.each_with_index do |row, index|
        next problems << problem("minimums[#{index}]", :invalid_request) unless row.is_a?(Hash)
        next problems << problem("minimums[#{index}]", :invalid_request) if row.key?("supply_catalog_item_id") && row.key?("catalog_item_id")

        field = row.key?("supply_catalog_item_id") ? "supply_catalog_item_id" : "catalog_item_id"
        item_id = row[field]
        key = [ field == "supply_catalog_item_id" ? :supply : :medication, item_id ]
        valid = item_id.is_a?(String) && active.fetch(field.to_sym).include?(item_id)
        if !valid
          problems << problem("minimums[#{index}].#{field}", :invalid_item)
        elsif wanted.key?(key)
          problems << problem("minimums[#{index}].#{field}", :invalid_request)
        end
        minimum = Quantity.parse(row["minimum"], allow_zero: true)
        problems << problem("minimums[#{index}].minimum", :invalid_quantity) if minimum.nil?
        wanted[key] = minimum if valid && minimum && !wanted.key?(key)
      end
      [ wanted, problems ]
    end

    def active_ids(model, rows, field)
      candidates = rows.filter_map { |row| row[field] if row.is_a?(Hash) && row[field].is_a?(String) }.uniq
      model.where(id: candidates, status: "active").pluck(:id).to_set
    end

    # Grava a lista pedida e leva a 0 o que sobrou (as duas chaves). -> true
    # quando a lista efetiva (os maiores que zero) mudou.
    def replace(location, wanted, by, supplies:)
      current = StockMinimum.where(stock_location_id: location.id).where("catalog_item_id IS NOT NULL OR supply_catalog_item_id IS NOT NULL")
                            .pluck(:catalog_item_id, :supply_catalog_item_id, :minimum)
                            .to_h { |medication, supply, value| [ supply ? [ :supply, supply ] : [ :medication, medication ], value ] }
      # Q19: com `pharmacy_supplies` fora de uso o mínimo de insumo já gravado fica como está.
      current = current.reject { |(kind, _id), _value| kind == :supply } unless supplies
      before = current.select { |_key, value| value.positive? }
      after = wanted.select { |_key, value| value.positive? }
      return false if before == after

      now = Time.current
      changed = wanted.filter_map do |key, minimum|
        next if current[key] == minimum || (current[key].nil? && minimum.zero?)

        [ key, minimum ]
      end
      changed.group_by { |(kind, _id), _minimum| kind }.each do |kind, pairs|
        column = kind == :supply ? :supply_catalog_item_id : :catalog_item_id
        rows = pairs.map { |(_kind, id), minimum| { stock_location_id: location.id, column => id, minimum: minimum, updated_by_user_id: by.id } }
        StockMinimum.upsert_all(rows, unique_by: kind == :supply ? :idx_stock_minimums_supply : :idx_stock_minimums_item)
      end
      (before.keys - wanted.keys).group_by(&:first).each do |kind, keys|
        column = kind == :supply ? :supply_catalog_item_id : :catalog_item_id
        StockMinimum.where(stock_location_id: location.id, column => keys.map(&:last))
                    .update_all(minimum: 0, updated_by_user_id: by.id, updated_at: now)
      end
      true
    end

    def problem(path, error) = { path: path, error: error.to_s }

    private_class_method :validate, :active_ids, :replace, :problem
  end
end
