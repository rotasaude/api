# Retirada de insumos pela inscrição num programa (módulo 27; contrato §4; D10,
# Q10; plano do api, Task 11): sai do lote da farmácia da unidade o material da
# cota do ciclo, um `dispensing` por linha, com o grupo copiado do material.
#
# `enrollment` é a SupplyEnrollment lida FORA da transação; `catalog` = {
# supply_catalog_item_id => SupplyCatalogItem } (o catálogo da plataforma, lido
# fora) cobre os materiais do corpo. `items`: `[ { supply_catalog_item_id,
# lot_id, quantity } ]`, chaves String. `collector`: `{ name, document }` ou nil.
# `override`: `{ reason, pharmacist_user_id?, code? }` ou nil. `billing` (o
# `procedure_billing`, lido fora) liga as conferências de faturamento da bolsa
# de estomia (Task 13; D11).
#
# Ordem das recusas:
#   1. `items` 1..MAX_ITEMS → invalid_request `items`, sozinha;
#   1a. (Task 13; D12) com linha de material `ostomy_bag`, a unidade do local
#      sem `ostomy_service` → not_ostomy_service `location_id`, sozinha e
#      sempre (com ou sem faturamento); relida sob a trava do local;
#   2. a inscrição (lida fora; relida sob a trava): `enrollment_not_active`
#      (não `active`) e `enrollment_expired` (`valid_until` < hoje), path
#      `enrollment_id`, sozinhas;
#   3. a exceção pedida pelo auxiliar, SOZINHA: sem `pharmacist_user_id` → 403
#      override_requires_pharmacist (path `override.pharmacist_user_id`);
#      farmacêutico sem o papel no local, código ausente ou que não verifica →
#      422 override_code_invalid (path `override.code`; Q24: nunca 401, que o
#      dashboard lê como sessão vencida). O passo do TOTP é calculado UMA vez
#      aqui e consumido SOB as travas (repetido ou nulo → o mesmo 422; N6: a
#      recusa posterior desfaz o consumo, aceito). O farmacêutico que dispensa
#      vale pela própria sessão (o `pharmacist_user_id` e o `code` são
#      ignorados);
#   4. todas as demais de uma vez (`error`/`path` da primeira e `problems`), por
#      linha e depois quem retira e a exceção. Por linha: material ativo do
#      catálogo (invalid_item `items[i].supply_catalog_item_id`), grupo fora da
#      cota da inscrição (item_not_in_program, mesmo path), lote que não existe
#      ou de outro material (invalid_item `items[i].lot_id`), lote vencido
#      (lot_expired), quantidade inteira positiva (invalid_quantity); o saldo
#      do lote pela soma por lote (insufficient_balance `items[i].quantity`) e
#      a cota do ciclo pela soma por grupo, na ordem das linhas (quota_exceeded
#      `items[i].quantity` na linha que estoura e nas seguintes do grupo), salvo
#      a exceção. Com `override` no corpo (mesmo com motivo inválido) a cota não
#      recusa: o problema é o da exceção. Quem retira: `collector.name` (3..120,
#      aparado) e `collector.document` (COLLECTOR_DOCUMENT), invalid_request.
#      Exceção: `override.reason` 10..500 (aparado), invalid_request.
#
#   5. (Task 13; D11) só com `billing` e linha `ostomy_bag`, depois de todas
#      as anteriores passarem e SOB as travas, todas de uma vez: paciente sem
#      CNS (patient_without_cns `enrollment_id`) e, por linha de bolsa, o
#      código SIGTAP do material sem o BPA-I na release da competência
#      (supply_without_sigtap `items[i].supply_catalog_item_id`) e o teto
#      (sigtap_max_quantity `items[i].quantity`, na linha que estoura e nas
#      seguintes do código).
#
# Quando há recusa antes da trava, saldo e cota são apurados sem trava só para
# virem juntos; o veredito da escrita é o relido SOB as travas.
#
# Faturamento da bolsa (rulings B2, Q14/Q25 da Task 13). A competência é o mês
# local (fuso da cidade) de `now`; a release é a de Terminology::Sigtap.
# release_for (a do mês ou a última ativa anterior; nenhuma → todo código é
# supply_without_sigtap). O código vale com o procedimento na release e o
# instrumento "02" (Billing::FromSupply.bpa_i_code?, a mesma conferência da
# produção). O teto é o `max_quantity` dessa release (nulo = sem teto): soma
# os dispensation_items `ostomy_bag` do paciente, em qualquer local, com
# material do mesmo código, cuja dispensação caiu no mês local, mais as
# linhas da entrega. Conta os ITENS e não os procedimentos (que nascem depois
# do commit, no Billing::SupplyProductionJob) e roda sob a trava da
# inscrição (uma ativa por paciente e programa), então duas entregas não
# furam o teto juntas. A bolsa não volta (Task 12): nada a abater. SIGTAP e
# catálogo (plataforma) são lidos FORA da transação da cidade (Ceiling).
#
# Ordem de travas (Q24; fix round 1 da Task 11): PACIENTE → INSCRIÇÃO → LOTES
# → LOCAL, a mesma direção da Finalize (Task 9) e do RecordExternal (Task 10),
# que travam paciente FOR UPDATE → inscrições FOR UPDATE:
#   1. o paciente FOR KEY SHARE (o mesmo modo que o FK de
#      dispensations.patient_id pediria depois). Sem ele, a retirada seguraria a
#      inscrição e esperaria o paciente no FK, enquanto o RecordExternal segura
#      o paciente e espera a inscrição: deadlock. KEY SHARE (não FOR UPDATE)
#      não conflita com o KEY SHARE que a dispensação de medicamento (27a)
#      pede no FK com os lotes já travados;
#   2. a inscrição FOR UPDATE; sob ela, estado, cota (SupplyPrograms::Balance,
#      com o `now` do comando) e saldo relidos;
#   3. lock_lots! — FOR UPDATE em TODOS os lotes, em ordem de id;
#   4. lock_location! (FOR SHARE no local e na unidade) → location_inactive.
#
# Grava a Dispensation com `supply_enrollment_id` (e quem retira) ANTES dos
# itens (o guarda do item exige a inscrição), um DispensationItem por linha
# (`supply_catalog_item_id`, `supply_group`; o motivo e o farmacêutico só nas
# linhas acima do saldo), o movimento `dispensing`, `last_withdrawal_at` (o
# UPDATE que não sobe a versão, A16) e `dispensation.recorded` só com ids.
# Nome e documento de quem retira, motivo e código nunca em Result, evento,
# erro ou inspect.
module Pharmacy
  module DispenseSupplies
    UUID = /\A\h{8}-\h{4}-\h{4}-\h{4}-\h{12}\z/
    REASON = (10..500)

    # Linha validada. Material e quantidade: nada em inspect, to_s,
    # pretty_print nem as_json.
    Row = Data.define(:index, :entry, :lot, :quantity) do
      def inspect = "#<Pharmacy::DispenseSupplies::Row #{index}>"
      def to_s = inspect
      def pretty_print(pp) = pp.text(inspect)
      def as_json(*) = { "index" => index }
    end

    # Quem retira e a exceção já validados: sem o conteúdo em inspect.
    Collector = Data.define(:name, :document) do
      def inspect = "#<Pharmacy::DispenseSupplies::Collector>"
      def to_s = inspect
      def pretty_print(pp) = pp.text(inspect)
      def as_json(*) = {}
    end

    Override = Data.define(:reason, :user, :step) do
      def inspect = "#<Pharmacy::DispenseSupplies::Override>"
      def to_s = inspect
      def pretty_print(pp) = pp.text(inspect)
      def as_json(*) = {}
    end

    # As leituras da plataforma para o faturamento da bolsa, feitas fora da
    # transação: o código que vale por linha de bolsa (nil = sem BPA-I), o
    # teto por código e os materiais de bolsa de cada código. Sem conteúdo
    # em inspect.
    Ceiling = Data.define(:codes, :limits, :item_codes) do
      def inspect = "#<Pharmacy::DispenseSupplies::Ceiling>"
      def to_s = inspect
      def pretty_print(pp) = pp.text(inspect)
      def as_json(*) = {}
    end

    OSTOMY_BAG = Supplies::Catalog::OSTOMY_BAG

    class Refused < StandardError
      attr_reader :result

      def initialize(result)
        @result = result
        super("supply dispensation refused")
      end
    end

    module_function

    # -> Result.ok(dispensation:) | fail(<primeiro erro>, details: { path:, problems: }) |
    # fail(:override_requires_pharmacist | :override_code_invalid, details: { path: }) | fail(:location_inactive, details: { path: })
    def call(location:, enrollment:, items:, collector:, override:, by:, role:, catalog:, billing:, now: Time.current)
      raise ArgumentError, "unknown dispenser role" unless Catalog::DISPENSER_ROLES.include?(role)

      today = now.in_time_zone.to_date
      return failure([ problem("items", :invalid_request) ]) unless items.is_a?(Array) && items.size.between?(1, Supplies::Catalog::MAX_ITEMS)
      bags = ostomy_bag?(items, catalog)
      return failure([ not_ostomy_service ]) if bags && !ostomy_service?(location)

      state = enrollment_problem(enrollment, today)
      return failure([ state ]) if state

      authorized = authorize_override(override, location: location, by: by, role: role)
      return authorized if authorized.is_a?(Result)

      lines = parse_lines(items, catalog, enrollment, today)
      collected, collector_problems = parse_collector(collector)
      reason, reason_problems = parse_reason(override)
      problems = lines.flat_map(&:last)
      rows = lines.filter_map(&:first)
      if problems.any? || collector_problems.any? || reason_problems.any?
        balances = Ledger.balances(location_id: location.id, lot_ids: rows.map { |row| row.lot.id })
        quota = SupplyPrograms::Balance.all(enrollment, now: now)
        found = state_problems(rows, balances, quota, exception: !override.nil?).first
        return failure(by_line(problems + found, items.size) + collector_problems + reason_problems)
      end

      exception = authorized && Override.new(reason: reason, user: authorized.first, step: authorized.last)
      ceiling = billing && bags ? ceiling_for(rows, today) : nil
      persist(location: location, enrollment: enrollment, rows: rows, collector: collected, exception: exception, by: by, role: role,
              now: now, today: today, ceiling: ceiling)
    end

    # ---- bolsa de estomia (Task 13) ----------------------------------------

    def ostomy_bag?(items, catalog)
      items.any? do |raw|
        entry = raw.is_a?(Hash) && raw["supply_catalog_item_id"].is_a?(String) ? catalog[raw["supply_catalog_item_id"]] : nil
        entry.is_a?(SupplyCatalogItem) && entry.group == OSTOMY_BAG
      end
    end

    def ostomy_service?(location)
      location.health_unit_id.present? && HealthUnit.where(id: location.health_unit_id).pick(:ostomy_service) == true
    end

    # Fora da transação (plataforma): SIGTAP da competência e materiais.
    def ceiling_for(rows, today)
      bags = rows.select { |row| row.entry.group == OSTOMY_BAG }
      cache = Billing::SigtapCache.new
      release = cache.release(today.strftime("%Y%m"))
      codes = bags.to_h do |row|
        code = row.entry.sigtap_code
        [ row.index, Billing::FromSupply.bpa_i_code?(cache, release, code) ? code : nil ]
      end
      valid = codes.values.compact.uniq
      limits = valid.to_h { |code| [ code, cache.max_quantity(release, code) ] }
      item_codes = valid.empty? ? {} : SupplyCatalogItem.where(group: OSTOMY_BAG, sigtap_code: valid).pluck(:id, :sigtap_code).to_h
      Ceiling.new(codes: codes, limits: limits, item_codes: item_codes)
    end

    # Sob as travas: CNS, código e teto, todos de uma vez (o paciente antes
    # das linhas).
    def billing_problems(rows, ceiling, patient, today)
      found = []
      found << problem("enrollment_id", :patient_without_cns) if patient.cns.blank?
      delivered = delivered_in_month(patient.id, ceiling.item_codes, today)
      used = Hash.new(BigDecimal("0"))
      rows.each do |row|
        next unless ceiling.codes.key?(row.index)

        code = ceiling.codes[row.index]
        if code.nil?
          found << problem("items[#{row.index}].supply_catalog_item_id", :supply_without_sigtap)
          next
        end

        used[code] += row.quantity
        limit = ceiling.limits[code]
        found << problem("items[#{row.index}].quantity", :sigtap_max_quantity) if limit && delivered[code] + used[code] > limit
      end
      found
    end

    # { código => quantidade } dos itens de bolsa do paciente no mês local.
    def delivered_in_month(patient_id, item_codes, today)
      totals = Hash.new(BigDecimal("0"))
      return totals if item_codes.empty?

      month = today.beginning_of_month
      DispensationItem.joins(:dispensation)
                      .where(supply_group: OSTOMY_BAG, supply_catalog_item_id: item_codes.keys,
                             dispensations: { patient_id: patient_id, dispensed_at: month.in_time_zone...month.next_month.in_time_zone })
                      .group(:supply_catalog_item_id).sum(:quantity)
                      .each { |id, quantity| totals[item_codes.fetch(id)] += quantity }
      totals
    end

    # ---- validação (sem trava) ---------------------------------------------

    def enrollment_problem(enrollment, today)
      return problem("enrollment_id", :enrollment_not_active) unless enrollment.active?

      problem("enrollment_id", :enrollment_expired) if enrollment.valid_until < today
    end

    # -> [ farmacêutico que libera (User), passo do TOTP | nil ], nil sem
    # exceção, ou o Result da recusa. O farmacêutico que dispensa libera pela
    # própria sessão (sem passo). O passo é calculado só aqui e reaproveitado
    # na gravação: um segundo cálculo poderia sair nulo na virada da janela.
    def authorize_override(override, location:, by:, role:)
      return nil unless override.is_a?(Hash)
      return [ by, nil ] if role == "pharmacist"

      id = override["pharmacist_user_id"]
      return Result.fail(:override_requires_pharmacist, details: { path: "override.pharmacist_user_id" }) if id.nil?

      pharmacist = id.is_a?(String) && id.match?(UUID) ? User.find_by(id: id) : nil
      return code_invalid unless pharmacist && pharmacist.id != by.id && Access.allowed?(user: pharmacist, location: location, roles: %w[pharmacist])

      step = step_for(pharmacist, override)
      step ? [ pharmacist, step ] : code_invalid
    end

    # O passo de 30 s que o código verifica, ou nil (só o TOTP; nunca o código
    # de recuperação).
    def step_for(user, override)
      code = override["code"]
      code.is_a?(String) ? Mfa::Verify.totp_step_for(user, code) : nil
    end

    # -> [ [ Row | nil, [ problem ] ] ] na ordem das linhas.
    def parse_lines(items, catalog, enrollment, today)
      lot_ids = items.filter_map { |raw| raw["lot_id"] if raw.is_a?(Hash) && raw["lot_id"].is_a?(String) && raw["lot_id"].match?(UUID) }
      lots = StockLot.where(id: lot_ids.uniq).index_by(&:id)
      groups = Array(enrollment.quotas).map { |quota| quota["group"] }
      items.each_with_index.map do |raw, index|
        next [ nil, [ problem("items[#{index}]", :invalid_request) ] ] unless raw.is_a?(Hash)

        parse_line(raw, index, catalog, lots, groups, today)
      end
    end

    def parse_line(raw, index, catalog, lots, groups, today)
      prefix = "items[#{index}]"
      problems = []
      id = raw["supply_catalog_item_id"]
      entry = id.is_a?(String) ? catalog[id] : nil
      entry = nil unless entry.is_a?(SupplyCatalogItem) && entry.status == "active"
      if entry.nil?
        problems << problem("#{prefix}.supply_catalog_item_id", :invalid_item)
      elsif !groups.include?(entry.group)
        problems << problem("#{prefix}.supply_catalog_item_id", :item_not_in_program)
      end

      lot = raw["lot_id"].is_a?(String) ? lots[raw["lot_id"]] : nil
      if lot.nil? || !lot.supply? || (entry && lot.supply_catalog_item_id != entry.id)
        problems << problem("#{prefix}.lot_id", :invalid_item)
        lot = nil
      elsif lot.expired?(today)
        # O dia da validade ainda vale; o lote imutável não precisa de trava.
        problems << problem("#{prefix}.lot_id", :lot_expired)
      end

      quantity = Quantity.parse(raw["quantity"])
      quantity = nil unless quantity&.frac&.zero?
      problems << problem("#{prefix}.quantity", :invalid_quantity) unless quantity

      [ problems.empty? ? Row.new(index: index, entry: entry, lot: lot, quantity: quantity) : nil, problems ]
    end

    # -> [ Collector | nil, [ problem ] ]
    def parse_collector(raw)
      return [ nil, [] ] if raw.nil?
      return [ nil, [ problem("collector", :invalid_request) ] ] unless raw.is_a?(Hash)

      name = raw["name"].is_a?(String) ? raw["name"].strip : nil
      document = raw["document"].is_a?(String) ? raw["document"].strip : nil
      problems = []
      problems << problem("collector.name", :invalid_request) unless name && Supplies::Catalog::COLLECTOR_NAME.cover?(name.length)
      problems << problem("collector.document", :invalid_request) unless document&.match?(Supplies::Catalog::COLLECTOR_DOCUMENT)
      [ problems.empty? ? Collector.new(name: name, document: document) : nil, problems ]
    end

    # -> [ motivo aparado | nil, [ problem ] ]
    def parse_reason(raw)
      return [ nil, [] ] if raw.nil?
      return [ nil, [ problem("override", :invalid_request) ] ] unless raw.is_a?(Hash)

      reason = raw["reason"].is_a?(String) ? raw["reason"].strip : nil
      reason && REASON.cover?(reason.length) ? [ reason, [] ] : [ nil, [ problem("override.reason", :invalid_request) ] ]
    end

    # -> [ [ problem ], { index => true } das linhas acima da cota ]. Saldo do
    # lote pela soma por lote; cota pela soma por grupo, contra o `available` do
    # ciclo; acima da cota sem exceção → quota_exceeded.
    def state_problems(rows, balances, quota, exception:)
      used_lot = Hash.new(BigDecimal("0"))
      used_group = Hash.new(BigDecimal("0"))
      above = {}
      problems = rows.flat_map do |row|
        path = "items[#{row.index}].quantity"
        found = []
        used_lot[row.lot.id] += row.quantity
        found << problem(path, :insufficient_balance) if used_lot[row.lot.id] > balances.fetch(row.lot.id, BigDecimal("0"))
        group = row.entry.group
        used_group[group] += row.quantity
        cycle = quota[group]
        if cycle.nil?
          found << problem("items[#{row.index}].supply_catalog_item_id", :item_not_in_program)
        elsif used_group[group] > cycle.available
          above[row.index] = true
          found << problem(path, :quota_exceeded) unless exception
        end
        found
      end
      [ problems, above ]
    end

    # Recusas das linhas na ordem das linhas (estáveis dentro da linha).
    def by_line(problems, size)
      problems.uniq.each_with_index.sort_by do |found, position|
        index = found[:path][/\Aitems\[(\d+)\]/, 1]
        [ index ? index.to_i : size, position ]
      end.map(&:first)
    end

    # ---- gravação (sob as travas) ------------------------------------------

    def persist(**args)
      Dispensation.transaction(requires_new: true) { write(**args) }
    rescue Refused => e
      e.result
    end

    def write(location:, enrollment:, rows:, collector:, exception:, by:, role:, now:, today:, ceiling: nil)
      patient = Patient.lock("FOR KEY SHARE").find(enrollment.patient_id)
      locked = SupplyEnrollment.lock.find(enrollment.id)
      lots = Ledger.lock_lots!(rows.map { |row| row.lot.id })
      Ledger.lock_location!(location.id)
      # Sob o FOR SHARE da unidade: o ponto não é desligado no meio.
      refuse!(failure([ not_ostomy_service ])) if rows.any? { |row| row.entry.group == OSTOMY_BAG } && !ostomy_service?(location)
      state = enrollment_problem(locked, today)
      refuse!(failure([ state ])) if state

      balances = Ledger.balances(location_id: location.id, lot_ids: lots.keys)
      problems, above = state_problems(rows, balances, SupplyPrograms::Balance.all(locked, now: now), exception: !exception.nil?)
      refuse!(failure(problems)) if problems.any?
      billed = ceiling ? billing_problems(rows, ceiling, patient, today) : []
      refuse!(failure(billed)) if billed.any?
      # O passo do TOTP do farmacêutico (o auxiliar pediu): uma vez só; sem
      # passo, recusa (falha fechada).
      refuse!(code_invalid) if exception && role != "pharmacist" && !(exception.step && exception.user.consume_totp_step!(exception.step))

      dispensation = Dispensation.create!(stock_location: location, patient_id: locked.patient_id, supply_enrollment: locked, dispensed_by_user: by,
                                          dispensed_by_role: role, dispensed_at: now, collector_name: collector&.name,
                                          collector_document: collector&.document)
      rows.each do |row|
        lot = lots.fetch(row.lot.id)
        over = above[row.index] ? { quota_override_reason: exception.reason, override_by_user_id: exception.user.id } : {}
        item = DispensationItem.create!(dispensation: dispensation, supply_catalog_item_id: lot.supply_catalog_item_id, supply_group: row.entry.group,
                                        stock_lot: lot, quantity: row.quantity, **over)
        Ledger.record!(location: location, lot: lot, kind: "dispensing", quantity: row.quantity, by: by, document: item, at: now)
      end
      locked.update!(last_withdrawal_at: now)
      DomainEvents.publish("dispensation.recorded", dispensation_id: dispensation.id, user_id: by.id)
      Result.ok(dispensation: dispensation)
    rescue Ledger::Inactive
      refuse!(Result.fail(:location_inactive, details: { path: "location_id" }))
    rescue Ledger::Insufficient => e
      # O trigger do banco, o cinto: só com o livro fora da trava.
      row = rows.find { |candidate| candidate.lot.id == e.lot_id } or raise KeyError, "insufficient balance on a lot outside the dispensation"
      refuse!(failure([ problem("items[#{row.index}].quantity", :insufficient_balance) ]))
    end

    # Desfaz a transação inteira e devolve a recusa.
    def refuse!(result) = raise(Refused, result)

    # ---- resultado ---------------------------------------------------------

    def code_invalid = Result.fail(:override_code_invalid, details: { path: "override.code" })
    def not_ostomy_service = problem("location_id", :not_ostomy_service)

    def problem(path, error) = { path: path, error: error.to_s }

    def failure(problems)
      first = problems.first
      Result.fail(first[:error], details: { path: first[:path], problems: problems })
    end

    private_class_method :enrollment_problem, :authorize_override, :step_for, :parse_lines, :parse_line, :parse_collector, :parse_reason,
                         :state_problems, :by_line, :persist, :write, :refuse!, :code_invalid, :problem, :failure, :ostomy_bag?,
                         :ostomy_service?, :ceiling_for, :billing_problems, :delivered_in_month, :not_ostomy_service
  end
end
