# Entrada de estoque num local (ADR 0045; plano do api, Desvios 1, 4 e 5):
# nota (`invoice`), doação (`donation`) ou inventário de abertura (`opening`).
#
# `items` é a lista de linhas `{ "catalog_item_id", "lot_number", "expires_on",
# "manufacturer"?, "quantity"?, "package"?: { "units_per_package", "packages" } }`
# com chaves String (é o que o controlador entrega). `catalog` é
# `{ catalog_item_id => MedicationCatalogItem }`, lido FORA da transação: o item
# precisa estar `active`; `hidden` vale (o catálogo esconde da busca, não do
# estoque). `document` (`number`, `supplier`) vale na nota e na doação; a
# abertura o ignora.
#
# Quantidade: com `package`, é `units_per_package × packages` (inteiros 1..10000,
# produto até 99999,99); com `quantity` junto, os dois têm de bater. Sem
# `package`, só `quantity` (String como no papel, Pharmacy::Quantity). Nunca
# arredonda.
#
# Todas as recusas voltam de uma vez: `error`/`path` do primeiro e `problems:
# [ { path, error } ]` com todos (H8/H12), também as estruturais (`items`,
# `document.kind`, `document`): todo 422 traz `problems` com pelo menos um.
# `kind` é o do endpoint; o controlador manda nil quando `document.kind` do
# corpo não é invoice/donation. Nada é gravado se houver recusa,
# inclusive o lote que a tentativa criou: tudo numa transação que volta.
#
# Ordem de travas (a do módulo, veja Pharmacy::Ledger): lotes → local.
#   1. lotes novos nascem em ordem fixa de (item, número), por INSERT ... ON
#      CONFLICT DO NOTHING no índice único idx_stock_lots_number: quem perde a
#      corrida espera o outro commitar e relê o lote dele. Ordem fixa evita que
#      duas notas com os mesmos lotes novos em ordem inversa se esperem;
#   2. lock_lots! — FOR UPDATE em TODOS os lotes da escrita, em ordem de id,
#      antes de qualquer movimento (o INSERT em stock_movements pede FOR KEY SHARE
#      no lote);
#   3. lock_location! — FOR SHARE no local;
#   4. StockEntry → StockOpening por item (abertura) → um movimento por linha.
# A abertura valendo uma vez por (local, item) é do índice único
# idx_stock_openings_once: a corrida de duas aberturas vira opening_exists.
#
# Evento `stock_receipt.recorded` só com ids (stock_entry_id, user_id).
#
# Módulo 29 (ADR 0047, Desvios 3–5; §15 V4, V18, V19): o domínio do local
# (Stock::Domain) decide a linha. Em local de vacina (rede de frio e sala) a
# linha é `{ "immunobiological_code", "manufacturer_key", "lot_number",
# "expires_on", "quantity"?, "package": { "units_per_package", "packages" } }`,
# em doses: `package` é obrigatório e `units_per_package` são as doses por
# frasco do catálogo (frascos fechados); `manufacturer_key` da lista do
# produto (`manufacturer_not_in_catalog`); código fora do catálogo →
# `immunobiological_unknown`. O lote grava a `manufacturer_key` e o nome do
# fabricante, nunca o código RNDS (V19). Linha de medicamento em local de vacina,
# ou de vacina em local de medicamento → `item_not_allowed_here` (path da
# linha, `items[i]`), sozinha na linha. O lote de vacina é único por (código,
# número); a abertura, por (local, código).
#
# Módulo 35a (ADR 0054, Q4; A-12): no local `vector_control` a linha é
# `{ "vector_product_id", "lot_number", "expires_on", "manufacturer"?,
# "quantity" }` (sem embalagem), de produto ATIVO do vector_products
# (`invalid_item`, path `items[i].vector_product_id`); o lote grava a `unit` do
# produto como unidade de dispensação. Linha de outro domínio, nos dois
# sentidos → `item_not_allowed_here`. Os produtos das linhas são travados FOR
# SHARE antes dos lotes (produto → lotes → local): a troca de unidade ou carga
# do produto (VectorControl::SaveProduct, FOR UPDATE) não passa entre a
# leitura e o primeiro lote. O lote é único por (produto, número).
#
# Módulo 27b (Task 5; contrato §2, Q7, Q15, Q17, Q21): cada linha aceita os
# campos BNAFAR do lote (::Bnafar::LotFields; dentro de `Pharmacy` o domínio é
# sempre `::Bnafar`, a constante solta cai no namespace `Pharmacy::Bnafar`).
# Com `bnafar_required:` (lido pelo controlador FORA da transação, a partir do
# interruptor do domínio do local) os obrigatórios do envio são exigidos, com
# `path` `items[i].campo`. Lote novo grava os campos; lote existente: campo
# nulo é preenchido, o preço troca, qualquer outro já preenchido e diferente é
# `lot_mismatch` (guard do banco). Toda escrita no lote sobe `bnafar_version`
# uma vez, sob a trava do lote. Na vacina o CNPJ vem do YAML (Q21): o corpo
# não o traz.
#
# Módulo 27 insumos (Q9, D9): no domínio MEDICATION a linha traz UM de
# `catalog_item_id` (medicamento) ou `supply_catalog_item_id` (material do
# catálogo da plataforma; os dois → `invalid_request` em `items[i]`). O
# material só entra com `supplies:` (o `pharmacy_supplies`, lido pelo
# controlador FORA da transação; senão `item_not_allowed_here`) e precisa
# estar ATIVO no `catalog` (que traz os dois catálogos, Json.catalog_for; a
# classe é conferida: o id de um não vale como o outro). O lote nasce
# `item_kind: "supply"` com o CATMAT e a unidade de fornecimento do material
# como unidade de dispensação, único por (material, número); a abertura, por
# (local, material). Os campos BNAFAR valem como no medicamento, sem VMP e
# nunca com AMPP (`invalid_request`, pré-voo A7). Nos outros domínios a chave
# do material é estrangeira.
module Pharmacy
  module RecordEntry
    ISO_DATE = /\A\d{4}-\d{2}-\d{2}\z/
    # Quantidade máxima de uma linha (NUMERIC(12,2) com CHECK <= 99999.99): a
    # embalagem só produz inteiros.
    MAX_QUANTITY = BigDecimal("99999.99")

    # Prefixo da chave de item do imunobiológico (o id do catálogo é uuid: nunca colide).
    IMMUNOBIOLOGICAL_KEY = "immunobiological:".freeze
    # Prefixo da chave de item do produto da vigilância ambiental.
    VECTOR_KEY = "vector_control:".freeze
    # Prefixo da chave de item do material (módulo 27 insumos; uuid: nunca colide).
    SUPPLY_KEY = "supply:".freeze
    OPENING_INDEXES = %w[idx_stock_openings_once idx_stock_openings_immunobiological_once idx_stock_openings_vector_product_once
                         idx_stock_openings_supply_once].freeze
    # Chaves de item que não são do domínio do local (a linha inteira é recusada).
    FOREIGN_KEYS = { Stock::Domain::MEDICATION => %w[immunobiological_code vector_product_id],
                     Stock::Domain::IMMUNOBIOLOGICAL => %w[catalog_item_id vector_product_id supply_catalog_item_id],
                     Stock::Domain::VECTOR_CONTROL => %w[catalog_item_id immunobiological_code supply_catalog_item_id] }.freeze

    # Linha já validada: `item` (medicamento), `supply` (material), `product`
    # (imunobiológico, com a `manufacturer_key`) OU `vector_product` (insumo de campo).
    Row = Struct.new(:index, :item, :supply, :product, :vector_product, :lot_number, :expires_on, :manufacturer, :manufacturer_key, :quantity,
                     :package, :bnafar, keyword_init: true) do
      def item_key
        return "#{IMMUNOBIOLOGICAL_KEY}#{product.code}" if product
        return "#{VECTOR_KEY}#{vector_product.id}" if vector_product
        return "#{SUPPLY_KEY}#{supply.id}" if supply

        item.id
      end

      def key = [ item_key, lot_number ]
      def bnafar_fields = bnafar || {}
      # O fabricante que precisa bater com o lote: a key na vacina, o nome no medicamento e no insumo.
      def maker = product ? manufacturer_key : manufacturer

      def opening_path
        field = if product then "immunobiological_code"
                elsif vector_product then "vector_product_id"
                elsif supply then "supply_catalog_item_id"
                else "catalog_item_id"
                end
        "items[#{index}].#{field}"
      end
    end

    module_function

    # -> Result.ok(entry:, movements:) |
    # fail(<primeiro erro>, details: { path:, problems: [ { path:, error: } ] })
    def call(location:, kind:, document:, items:, by:, catalog:, now: Time.current, bnafar_required: false, supplies: false)
      today = now.in_time_zone.to_date
      problems = kind == "opening" ? [] : document_problems(document, kind)
      unless items.is_a?(Array) && items.size.between?(1, Catalog::MAX_ENTRY_ITEMS)
        problems << problem("items", :invalid_request)
        return failure(problems)
      end

      domain = Stock::Domain.for(location)
      products = domain == Stock::Domain::VECTOR_CONTROL ? vector_products(items) : {}
      rows, row_problems = validate_rows(items, catalog, today, domain, products, bnafar_required, supplies)
      problems += merge_by_line(row_problems, stored_lot_problems(rows))
      return failure(problems) if problems.any?

      persist(location: location, kind: kind, document: document, rows: rows, by: by, now: now)
    end

    def persist(location:, kind:, document:, rows:, by:, now:)
      result = nil
      StockEntry.transaction(requires_new: true) do
        result = write(location: location, kind: kind, document: document, rows: rows, by: by, now: now)
        raise ActiveRecord::Rollback if result.failure?
      end
      result
    rescue ActiveRecord::RecordNotUnique => e
      raise unless OPENING_INDEXES.any? { |index| e.message.include?(index) }

      # Outra abertura do mesmo item no local commitou primeiro; a transação já voltou.
      problems = opening_problems(location, rows)
      raise if problems.empty?

      failure(problems)
    end

    def write(location:, kind:, document:, rows:, by:, now:)
      inactive = lock_vector_products!(rows)
      return failure(inactive) if inactive.any?

      lots = ensure_lots(rows, by)
      mismatches = mismatch_problems(rows, lots)
      return failure(mismatches) if mismatches.any?

      locked = Ledger.lock_lots!(lots.values.map(&:id).sort)
      # Sob a trava o lote é o do banco agora (um complemento pode ter passado
      # entre a leitura e a trava): confere de novo e só então escreve.
      lots = lots.transform_values { |lot| locked.fetch(lot.id) }
      mismatches = mismatch_problems(rows, lots)
      return failure(mismatches) if mismatches.any?

      Ledger.lock_location!(location.id)
      incoherent = update_bnafar!(rows, lots)
      return failure(incoherent) if incoherent.any?

      if kind == "opening"
        existing = opening_problems(location, rows)
        return failure(existing) if existing.any?
      end

      entry = StockEntry.create!(stock_location: location, kind: kind, recorded_by_user: by, created_at: now,
                                 document_number: (document["number"] if kind != "opening"),
                                 supplier: (document["supplier"].strip if kind != "opening"))
      mark_openings(location, entry, rows) if kind == "opening"
      movements = rows.map do |row|
        Ledger.record!(location: location, lot: lots.fetch(row.key), kind: Catalog::ENTRY_MOVEMENT.fetch(kind), quantity: row.quantity,
                       by: by, document: entry, package: row.package, at: now)
      end
      DomainEvents.publish("stock_receipt.recorded", stock_entry_id: entry.id, user_id: by.id)
      Result.ok(entry: entry, movements: movements)
    rescue Ledger::Inactive
      Result.fail(:location_inactive)
    end

    # ---- validação (sem banco, fora da transação) --------------------------

    # -> [ { path:, error: } ]
    def document_problems(document, kind)
      return [ problem("document", :invalid_request) ] unless document.is_a?(Hash)

      found = []
      found << problem("document.kind", :invalid_request) unless Catalog::ENTRY_KINDS.include?(kind)
      number = document["number"]
      found << problem("document.number", :invalid_request) unless number.is_a?(String) && number.match?(Catalog::DOCUMENT_NUMBER)
      supplier = document["supplier"]
      found << problem("document.supplier", :invalid_request) unless supplier.is_a?(String) && supplier.strip.length.between?(1, Catalog::SUPPLIER_MAX)
      found
    end

    # -> [ [ Row ], [ problem ] ]. As linhas só valem sem problema algum.
    def validate_rows(items, catalog, today, domain, products, bnafar_required, supplies)
      rows = []
      problems = []
      declared = {}
      items.each_with_index do |raw, index|
        next problems << problem("items[#{index}]", :invalid_request) unless raw.is_a?(Hash)

        row, found = validate_row(raw, index, catalog, today, domain, products, bnafar_required, supplies)
        problems.concat(found)
        next unless row

        problems.concat(repeated_lot_problems(row, declared))
        rows << row
      end
      [ rows, problems ]
    end

    # -> [ Row | nil, [ problem ] ]
    def validate_row(raw, index, catalog, today, domain, products, bnafar_required, supplies)
      prefix = "items[#{index}]"
      foreign = FOREIGN_KEYS.fetch(domain).any? { |key| !raw[key].nil? }
      return [ nil, [ problem(prefix, :item_not_allowed_here) ] ] if foreign

      return validate_immunobiological_row(raw, index, today, bnafar_required) if domain == Stock::Domain::IMMUNOBIOLOGICAL

      if domain == Stock::Domain::VECTOR_CONTROL
        id = raw["vector_product_id"]
        vector_product = id.is_a?(String) ? products[id.downcase] : nil
        return validate_vector_row(raw, index, (vector_product if vector_product&.active), today, bnafar_required)
      end

      supply_id = raw["supply_catalog_item_id"]
      return [ nil, [ problem(prefix, :invalid_request) ] ] if !supply_id.nil? && !raw["catalog_item_id"].nil?
      return [ nil, [ problem(prefix, :item_not_allowed_here) ] ] if !supply_id.nil? && !supplies

      problems = []
      item = supply = nil
      if supply_id.nil?
        item = catalog_entry(catalog, raw["catalog_item_id"], supply: false)
        problems << problem("#{prefix}.catalog_item_id", :invalid_item) unless item
      else
        supply = catalog_entry(catalog, supply_id, supply: true)
        problems << problem("#{prefix}.supply_catalog_item_id", :invalid_item) unless supply
      end

      problems.concat(lot_problems(raw, prefix, today))
      lot_number = raw["lot_number"]
      expires_on = parse_date(raw["expires_on"])

      manufacturer = raw["manufacturer"]
      if manufacturer.nil?
        nil
      elsif manufacturer.is_a?(String) && manufacturer.strip.length <= Catalog::MANUFACTURER_MAX
        manufacturer = manufacturer.strip.presence
      else
        problems << problem("#{prefix}.manufacturer", :invalid_request)
      end

      quantity, package, quantity_problems = quantity_and_package(raw, prefix)
      problems.concat(quantity_problems)
      bnafar, bnafar_problems = ::Bnafar::LotFields.parse(raw, prefix: prefix, stock_domain: Stock::Domain::MEDICATION, required: bnafar_required,
                                                          vmp_code: item.try(:vmp_code), supply: !supply_id.nil?)
      problems.concat(bnafar_problems)
      return [ nil, problems ] if problems.any?

      [ Row.new(index: index, item: item, supply: supply, lot_number: lot_number, expires_on: expires_on, manufacturer: manufacturer,
                quantity: quantity, package: package, bnafar: bnafar), [] ]
    end

    # Item ATIVO do catálogo, ou nil: o material (`supply: true`) é sempre um
    # SupplyCatalogItem; o medicamento é qualquer outra entrada (o catálogo de
    # medicamentos, ou o dublê dos specs), nunca o material.
    def catalog_entry(catalog, id, supply:)
      entry = id.is_a?(String) ? catalog[id] : nil
      entry if entry && entry.is_a?(SupplyCatalogItem) == supply && entry.status == "active"
    end

    # Linha do insumo de campo (35a): produto ativo, sem embalagem, quantidade
    # do papel; o fabricante (nome) opcional, como no medicamento.
    # -> [ Row | nil, [ problem ] ]
    def validate_vector_row(raw, index, vector_product, today, bnafar_required)
      prefix = "items[#{index}]"
      problems = []
      problems << problem("#{prefix}.vector_product_id", :invalid_item) unless vector_product
      problems.concat(lot_problems(raw, prefix, today))
      manufacturer, manufacturer_problems = manufacturer_of(raw, prefix)
      problems.concat(manufacturer_problems)
      problems << problem("#{prefix}.package", :invalid_request) unless raw["package"].nil?
      quantity = Quantity.parse(raw["quantity"])
      problems << problem("#{prefix}.quantity", :invalid_quantity) unless quantity
      bnafar, bnafar_problems = ::Bnafar::LotFields.parse(raw, prefix: prefix, stock_domain: Stock::Domain::VECTOR_CONTROL, required: bnafar_required,
                                                          vmp_code: nil)
      problems.concat(bnafar_problems)
      return [ nil, problems ] if problems.any?

      [ Row.new(index: index, vector_product: vector_product, lot_number: raw["lot_number"], expires_on: parse_date(raw["expires_on"]),
                manufacturer: manufacturer, quantity: quantity, bnafar: bnafar), [] ]
    end

    # -> [ String | nil, [ problem ] ]
    def manufacturer_of(raw, prefix)
      manufacturer = raw["manufacturer"]
      return [ nil, [] ] if manufacturer.nil?
      return [ manufacturer.strip.presence, [] ] if manufacturer.is_a?(String) && manufacturer.strip.length <= Catalog::MANUFACTURER_MAX

      [ nil, [ problem("#{prefix}.manufacturer", :invalid_request) ] ]
    end

    # Produtos citados nas linhas, lidos sem trava (a trava vem na escrita).
    # -> { id => VectorProduct }
    def vector_products(items)
      return {} unless items.is_a?(Array)

      ids = items.first(Catalog::MAX_ENTRY_ITEMS).filter_map do |raw|
        id = raw["vector_product_id"] if raw.is_a?(Hash)
        id.downcase if id.is_a?(String) && id.match?(/\A\h{8}-\h{4}-\h{4}-\h{4}-\h{12}\z/)
      end
      ids.empty? ? {} : VectorProduct.where(id: ids.uniq).index_by(&:id)
    end

    # Passo 0 da ordem de travas: FOR SHARE nos produtos das linhas, em ordem de
    # id, antes dos lotes (carry-over da Task 6: a unidade do lote novo é a do
    # produto relido sob a trava). O produto desativado entre a validação e a
    # trava não recebe lote: `invalid_item`, como na validação.
    # -> [ problem ] (vazio: todos ativos sob a trava)
    def lock_vector_products!(rows)
      ids = rows.filter_map { |row| row.vector_product&.id }.uniq.sort
      return [] if ids.empty?

      locked = VectorProduct.where(id: ids).order(:id).lock("FOR SHARE").index_by(&:id)
      rows.each { |row| row.vector_product = locked.fetch(row.vector_product.id) if row.vector_product }
      rows.select { |row| row.vector_product && !row.vector_product.active }
          .map { |row| problem("items[#{row.index}].vector_product_id", :invalid_item) }
    end

    # Linha de vacina (§15 V4/V19): código do catálogo, fabricante pela key da
    # lista do produto, embalagem obrigatória com as doses por frasco do
    # catálogo. -> [ Row | nil, [ problem ] ]
    def validate_immunobiological_row(raw, index, today, bnafar_required)
      prefix = "items[#{index}]"
      problems = []
      code = raw["immunobiological_code"]
      product = code.is_a?(String) ? Vaccination::Immunobiologicals.find(code) : nil
      problems << problem("#{prefix}.immunobiological_code", :immunobiological_unknown) unless product

      key = raw["manufacturer_key"]
      maker = product && key.is_a?(String) ? product.manufacturer(key) : nil
      problems << problem("#{prefix}.manufacturer_key", :manufacturer_not_in_catalog) if product && maker.nil?

      problems.concat(lot_problems(raw, prefix, today))

      quantity, package, quantity_problems = quantity_and_package(raw, prefix)
      problems.concat(quantity_problems)
      if raw["package"].nil?
        problems << problem("#{prefix}.package", :invalid_quantity)
      elsif package && product && package[:units_per_package] != product.doses_per_vial
        problems << problem("#{prefix}.package", :invalid_quantity)
      end
      bnafar, bnafar_problems = ::Bnafar::LotFields.parse(raw, prefix: prefix, stock_domain: Stock::Domain::IMMUNOBIOLOGICAL, required: bnafar_required,
                                                          vmp_code: product&.obm_vmp)
      problems.concat(bnafar_problems)
      return [ nil, problems.uniq ] if problems.any?

      [ Row.new(index: index, product: product, lot_number: raw["lot_number"], expires_on: parse_date(raw["expires_on"]),
                manufacturer: maker.name, manufacturer_key: maker.key, quantity: quantity, package: package, bnafar: bnafar), [] ]
    end

    # Número e validade do lote (comuns aos dois domínios). -> [ problem ]
    def lot_problems(raw, prefix, today)
      problems = []
      lot_number = raw["lot_number"]
      problems << problem("#{prefix}.lot_number", :invalid_request) unless lot_number.is_a?(String) && lot_number.match?(Catalog::LOT_NUMBER)

      expires_on = parse_date(raw["expires_on"])
      if expires_on.nil?
        problems << problem("#{prefix}.expires_on", :invalid_request)
      elsif expires_on < today
        problems << problem("#{prefix}.expires_on", :expired_lot)
      end
      problems
    end

    # Desvio 4. -> [ BigDecimal | nil, { units_per_package:, packages: } | nil, [ problem ] ]
    def quantity_and_package(raw, prefix)
      problems = []
      package = raw["package"]
      package_given = !package.nil?
      product = package_given ? package_product(package) : nil
      if package_given && product.nil?
        problems << problem("#{prefix}.package", :invalid_quantity)
        package = nil
      elsif package_given
        package = { units_per_package: package["units_per_package"], packages: package["packages"] }
      end

      declared = raw["quantity"]
      quantity = declared.nil? ? product : Quantity.parse(declared)
      # Embalagem recusada já foi dita: não somar uma quantidade "ausente".
      refused = quantity.nil? ? !(declared.nil? && package_given) : (product && quantity != product)
      problems << problem("#{prefix}.quantity", :invalid_quantity) if refused
      [ quantity, package, problems ]
    end

    # units_per_package × packages, ou nil quando não é um objeto com dois
    # inteiros em 1..10000 ou o produto passa do teto da coluna.
    def package_product(package)
      return nil unless package.is_a?(Hash)

      per = package["units_per_package"]
      count = package["packages"]
      return nil unless [ per, count ].all? { |value| value.is_a?(Integer) && Catalog::PACKAGE_RANGE.cover?(value) }

      product = BigDecimal(per * count)
      product <= MAX_QUANTITY ? product : nil
    end

    def parse_date(raw)
      return nil unless raw.is_a?(String) && raw.match?(ISO_DATE)

      Date.iso8601(raw)
    rescue Date::Error
      nil
    end

    # O mesmo (item, número) duas vezes no pedido, com validade ou fabricante
    # diferentes entre si, é lot_mismatch na segunda linha.
    def repeated_lot_problems(row, declared)
      first = declared[row.key]
      unless first
        declared[row.key] = row
        return []
      end

      clash = first.expires_on != row.expires_on || (row.maker && first.maker && row.maker != first.maker) ||
              ::Bnafar::LotFields.conflict?(first.bnafar_fields, row.bnafar_fields)
      clash ? [ problem("items[#{row.index}].lot_number", :lot_mismatch) ] : []
    end

    # O lote gravado é imutável: a divergência com ele vale sem trava, sobre as
    # linhas válidas, mesmo quando outra linha já falhou (todas as recusas de
    # uma vez). Dentro da transação o `write` confere de novo (a corrida).
    def stored_lot_problems(rows)
      return [] if rows.empty?

      mismatch_problems(rows, find_lots(rows.map(&:key).uniq))
    end

    # Recusas na ordem das linhas (as de campo e as do lote gravado; uma linha
    # só tem as do lote quando é válida), sem repetir path + erro.
    def merge_by_line(row_problems, stored)
      (row_problems + stored).uniq.each_with_index.sort_by { |found, position| [ found[:path][/\Aitems\[(\d+)\]/, 1].to_i, position ] }.map(&:first)
    end

    # ---- lotes e abertura (com banco, dentro da transação) -----------------

    # Lotes por (item, número): os que já existem, e os que faltam criados em
    # ordem fixa. -> { [item_id, lot_number] => StockLot }
    def ensure_lots(rows, by)
      keys = rows.map(&:key).uniq
      lots = find_lots(keys)
      missing = rows.uniq(&:key).reject { |row| lots.key?(row.key) }.sort_by(&:key)
      return lots if missing.empty?

      # Antes de gravar, as divergências com o que já existe (imutável) valem.
      return lots if mismatch_problems(rows, lots).any?

      vectors, others = missing.partition(&:vector_product)
      supply_rows, others = others.partition(&:supply)
      medications, immunobiologicals = others.partition(&:item)
      if vectors.any?
        first_declared = vectors.to_h { |row| [ row.key, rows.select { |other| other.key == row.key }.filter_map(&:manufacturer).first ] }
        StockLot.insert_all(vectors.map do |row|
          { item_kind: Stock::Domain::VECTOR_CONTROL, vector_product_id: row.vector_product.id, lot_number: row.lot_number,
            expires_on: row.expires_on, manufacturer: first_declared.fetch(row.key), dispensing_unit: row.vector_product.unit,
            created_by_user_id: by.id }.merge(bnafar_columns(rows, row.key))
        end, unique_by: :idx_stock_lots_vector_product_number)
      end
      if medications.any?
        first_declared = medications.to_h { |row| [ row.key, rows.select { |other| other.key == row.key }.filter_map(&:manufacturer).first ] }
        StockLot.insert_all(medications.map do |row|
          { catalog_item_id: row.item.id, catmat_code: row.item.catmat_code, lot_number: row.lot_number, expires_on: row.expires_on,
            manufacturer: first_declared.fetch(row.key), dispensing_unit: DispensingUnit.for(row.item), created_by_user_id: by.id }.merge(bnafar_columns(rows, row.key))
        end, unique_by: :idx_stock_lots_number)
      end
      if supply_rows.any?
        first_declared = supply_rows.to_h { |row| [ row.key, rows.select { |other| other.key == row.key }.filter_map(&:manufacturer).first ] }
        StockLot.insert_all(supply_rows.map do |row|
          { item_kind: "supply", supply_catalog_item_id: row.supply.id, catmat_code: row.supply.catmat_code, lot_number: row.lot_number,
            expires_on: row.expires_on, manufacturer: first_declared.fetch(row.key), dispensing_unit: row.supply.supply_unit,
            created_by_user_id: by.id }.merge(bnafar_columns(rows, row.key))
        end, unique_by: :idx_stock_lots_supply_number)
      end
      if immunobiologicals.any?
        StockLot.insert_all(immunobiologicals.map do |row|
          { item_kind: Stock::Domain::IMMUNOBIOLOGICAL, immunobiological_code: row.product.code, lot_number: row.lot_number,
            expires_on: row.expires_on, manufacturer: row.manufacturer, manufacturer_key: row.manufacturer_key, dispensing_unit: "dose",
            created_by_user_id: by.id }.merge(bnafar_columns(rows, row.key))
        end, unique_by: :idx_stock_lots_immunobiological_number)
      end
      find_lots(keys)
    end

    # Uma consulta por domínio: o produto cartesiano de itens × números é
    # filtrado por par.
    def find_lots(keys)
      return {} if keys.empty?

      vector_keys, other_keys = keys.map(&:first).uniq.partition { |key| key.start_with?(VECTOR_KEY) }
      supply_keys, other_keys = other_keys.partition { |key| key.start_with?(SUPPLY_KEY) }
      codes, item_ids = other_keys.partition { |key| key.start_with?(IMMUNOBIOLOGICAL_KEY) }
      numbers = keys.map(&:last).uniq
      found = []
      if vector_keys.any?
        found += StockLot.where(vector_product_id: vector_keys.map { |key| key.delete_prefix(VECTOR_KEY) }, lot_number: numbers).to_a
      end
      found += StockLot.where(catalog_item_id: item_ids, lot_number: numbers).to_a if item_ids.any?
      if supply_keys.any?
        found += StockLot.where(supply_catalog_item_id: supply_keys.map { |key| key.delete_prefix(SUPPLY_KEY) }, lot_number: numbers).to_a
      end
      found += StockLot.where(immunobiological_code: codes.map { |key| key.delete_prefix(IMMUNOBIOLOGICAL_KEY) }, lot_number: numbers).to_a if codes.any?
      found.index_by { |lot| lot_key(lot) }.slice(*keys)
    end

    def lot_key(lot)
      item = if lot.immunobiological? then "#{IMMUNOBIOLOGICAL_KEY}#{lot.immunobiological_code}"
             elsif lot.vector_control? then "#{VECTOR_KEY}#{lot.vector_product_id}"
             elsif lot.supply? then "#{SUPPLY_KEY}#{lot.supply_catalog_item_id}"
             else lot.catalog_item_id
             end
      [ item, lot.lot_number ]
    end

    # Validade ou fabricante informado que diverge do lote gravado → lot_mismatch
    # (na vacina, a `manufacturer_key`; no medicamento, o nome, quando vem).
    def mismatch_problems(rows, lots)
      rows.filter_map do |row|
        lot = lots[row.key]
        next unless lot
        stored_maker = row.product ? lot.manufacturer_key : lot.manufacturer
        # O lote anterior ao 27b sem fabricante aceita o nome do internacional (Q15).
        completes_name = lot.manufacturer.nil? && row.bnafar_fields[:manufacturer_international]
        differs = row.maker && row.maker != stored_maker && !completes_name
        next unless lot.expires_on != row.expires_on || differs || ::Bnafar::LotFields.diff(lot, row.bnafar_fields).last.any?

        problem("items[#{row.index}].lot_number", :lot_mismatch)
      end
    end

    # Campos BNAFAR de todas as linhas do lote, como colunas do INSERT (a
    # primeira linha que traz o campo vale; sem conflito, `repeated_lot_problems`).
    def bnafar_columns(rows, key)
      fields = rows.select { |row| row.key == key }.reverse.reduce({}) { |acc, row| acc.merge(row.bnafar_fields) }
      { unit_price_cents: fields[:unit_price_cents], manufacturer_cnpj: fields[:manufacturer_cnpj],
        manufacturer_international: fields[:manufacturer_international] || false, anvisa_registration: fields[:anvisa_registration],
        health_program: fields[:health_program], ium: fields[:ium], ampp_code: fields[:ampp_code] }
    end

    # Lote existente: completa o nulo e troca o preço, UM UPDATE por lote com
    # bnafar_version + 1 (o guard do banco exige). Sem mudança, sem UPDATE.
    # Antes de escrever, confere a coerência AMPP × ANVISA × VMP do lote
    # MESCLADO sob a trava (-> [ problem ], nada gravado se houver).
    def update_bnafar!(rows, lots)
      pending = rows.group_by(&:key).filter_map do |key, group|
        lot = lots.fetch(key)
        changes = group.reduce({}) { |acc, row| acc.merge(::Bnafar::LotFields.diff(lot, row.bnafar_fields).first) }
        [ lot, changes, group.first ] if changes.any?
      end
      problems = pending.flat_map do |lot, changes, row|
        vmp = row.product ? row.product.obm_vmp : row.item.try(:vmp_code)
        ::Bnafar::LotFields.coherence(lot, changes, vmp_code: vmp).map { |found| problem("items[#{row.index}].#{found[:field]}", found[:error]) }
      end
      return problems if problems.any?

      pending.each { |lot, changes, _row| lot.update!(changes.merge(bnafar_version: lot.bnafar_version + 1)) }
      []
    end

    # Itens da abertura que já têm abertura no local, uma recusa por linha.
    def opening_problems(location, rows)
      openings = StockOpening.active.where(stock_location_id: location.id)
      opened = openings.where(catalog_item_id: rows.filter_map { |row| row.item&.id }.uniq).pluck(:catalog_item_id).to_set
      opened += openings.where(immunobiological_code: rows.filter_map { |row| row.product&.code }.uniq)
                        .pluck(:immunobiological_code).map { |code| "#{IMMUNOBIOLOGICAL_KEY}#{code}" }
      opened += openings.where(vector_product_id: rows.filter_map { |row| row.vector_product&.id }.uniq)
                        .pluck(:vector_product_id).map { |id| "#{VECTOR_KEY}#{id}" }
      opened += openings.where(supply_catalog_item_id: rows.filter_map { |row| row.supply&.id }.uniq)
                        .pluck(:supply_catalog_item_id).map { |id| "#{SUPPLY_KEY}#{id}" }
      rows.select { |row| opened.include?(row.item_key) }.map { |row| problem(row.opening_path, :opening_exists) }
    end

    def mark_openings(location, entry, rows)
      rows.uniq(&:item_key).sort_by(&:item_key).each do |row|
        StockOpening.create!(stock_location: location, catalog_item_id: row.item&.id, immunobiological_code: row.product&.code,
                             vector_product_id: row.vector_product&.id, supply_catalog_item_id: row.supply&.id, stock_entry: entry)
      end
    end

    # ---- resultado ---------------------------------------------------------

    def problem(path, error) = { path: path, error: error.to_s }

    def failure(problems)
      first = problems.first
      Result.fail(first[:error], details: { path: first[:path], problems: problems })
    end

    private_class_method :persist, :write, :document_problems, :validate_rows, :validate_row, :catalog_entry, :validate_vector_row, :manufacturer_of,
                         :vector_products, :lock_vector_products!, :validate_immunobiological_row, :lot_problems,
                         :quantity_and_package, :package_product, :parse_date, :repeated_lot_problems, :stored_lot_problems, :merge_by_line,
                         :ensure_lots, :find_lots, :lot_key, :mismatch_problems, :bnafar_columns, :update_bnafar!, :opening_problems, :mark_openings, :problem, :failure
  end
end
