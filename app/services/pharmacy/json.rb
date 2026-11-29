# Formas JSON da farmácia (ADR 0045; contrato §2 e H1): `<item>`, `<lot>` e
# `<location>`. Só estoque e catálogo: nenhum dado de paciente passa por aqui,
# exceto nas formas NOMINAIS (<prescription_view> e <dispensation>), cujo
# chamador grava a trilha.
#
# `item.unit` é a unidade da CONCENTRAÇÃO ("mg", a do catálogo); a unidade de
# dispensação ("comprimido") vai em `item.dispensing_unit`: a gravada no lote
# quando há lote, a da regra (Pharmacy::DispensingUnit.for) quando não há.
module Pharmacy
  module Json
    module_function

    # { id, name, kind, health_unit: { id, name } | nil, active }
    def location(location)
      unit = location.health_unit
      { id: location.id, name: location.name, kind: location.kind,
        health_unit: unit && { id: unit.id, name: unit.name }, active: location.active }
    end

    # Locais para a administração (contrato §3): <location> + `cnes`, `bnafar_type` + `staff` ativo
    # `[ { user_id, name, role } ]`, sem e-mail. O nome vem do perfil
    # profissional (quem não tem perfil, como o almoxarife, vai com `name: null`).
    def admin_locations(locations)
      locations = locations.to_a
      links = StockLocationStaff.active.includes(user: :professional).where(stock_location_id: locations.map(&:id)).group_by(&:stock_location_id)
      locations.map do |row|
        staff = (links[row.id] || []).map do |link|
          { user_id: link.user_id, name: link.user.professional&.professional_name, role: link.role }
        end
        # Módulo 27b: `cnes` (o enviado à BNAFAR: o próprio nos dois centrais, o
        # da unidade nos demais) e `bnafar_type` (DM01).
        location(row).merge(cnes: row.bnafar_cnes, bnafar_type: ::Bnafar::LocationTypes.for(row),
                            staff: staff.sort_by { |member| [ member[:name].to_s, member[:role], member[:user_id] ] })
      end
    end

    # <item>: `dispensing_unit` é obrigatório (lote, busca, mínimos, posição…).
    def item(catalog_item, dispensing_unit:)
      { catalog_item_id: catalog_item.id, catmat_code: catalog_item.catmat_code, name: catalog_item.label, unit: catalog_item.unit,
        dispensing_unit: dispensing_unit, controlled: catalog_item.controlled, controlled_list: catalog_item.controlled_list, vmp_code: catalog_item.vmp_code }
    end

    # <item> pela regra do YAML (fora de lote).
    def catalog_item(catalog_item) = item(catalog_item, dispensing_unit: DispensingUnit.for(catalog_item))

    # <item> de imunobiológico (§15 V4/V18; D5 do dashboard): sem CATMAT, com o
    # código e o nome do catálogo da sala, sempre em doses. As chaves do <item>
    # de medicamento ficam (nulas ou fixas) e entram `immunobiological_code` e
    # `item_kind`; o <item> de medicamento não muda.
    def immunobiological_item(code)
      { catalog_item_id: nil, catmat_code: nil, immunobiological_code: code, item_kind: Stock::Domain::IMMUNOBIOLOGICAL,
        name: Vaccination::Immunobiologicals.find(code)&.name, unit: "dose", dispensing_unit: "dose", controlled: false, controlled_list: nil }
    end

    # <item> do insumo de campo (módulo 35a, Q8/D-8): sem CATMAT, com o produto
    # do vector_products; a unidade de dispensação é a `unit` do produto. As
    # chaves do <item> de medicamento ficam (nulas ou fixas).
    def vector_item(product)
      { catalog_item_id: nil, catmat_code: nil, vector_product_id: product.id, code: product.code,
        item_kind: Stock::Domain::VECTOR_CONTROL, name: product.name, unit: product.unit, dispensing_unit: product.unit,
        controlled: false, controlled_list: nil }
    end

    # <item> do insumo (módulo 27, Q9/D9): o material do catálogo da plataforma
    # (SupplyCatalogItem), com o CATMAT e o grupo de programa; a unidade é a de
    # fornecimento do material e a de dispensação, a do lote (ou a do material,
    # fora de lote). As chaves do <item> de medicamento ficam (nulas ou fixas,
    # `vmp_code` também: N10) e entram `supply_catalog_item_id`, `item_kind` e
    # `group`; o <item> de medicamento não muda.
    def supply_item(item, dispensing_unit:)
      { catalog_item_id: nil, catmat_code: item.catmat_code, supply_catalog_item_id: item.id, item_kind: "supply", name: item.description,
        unit: item.supply_unit, dispensing_unit: dispensing_unit, group: item.group, controlled: false, controlled_list: nil, vmp_code: nil }
    end

    # <lot>: `catalog` é { item_id => MedicationCatalogItem | SupplyCatalogItem }
    # (veja `catalog_for`; o lote de insumo pelo `supply_catalog_item_id`). A
    # unidade de dispensação é a do LOTE, gravada na primeira entrada; `item.unit` continua sendo a da concentração. Lote de
    # imunobiológico (§15 V19): o <item> acima, o nome do fabricante pelo
    # catálogo (a `key` gravada no lote; sem achar, o nome gravado) e a
    # `manufacturer_key`; nunca o código RNDS do fabricante.
    #
    # Módulo 27b: com `bnafar: true` (posição e extrato) o lote leva `bnafar:
    # { version, missing }`: a versão do complemento e o que falta para o envio.
    def lot(lot, catalog:, bnafar: false)
      body = if lot.immunobiological? then immunobiological_lot(lot)
             elsif lot.vector_control? then vector_lot(lot)
             elsif lot.supply?
               { id: lot.id, item: supply_item(catalog.fetch(lot.supply_catalog_item_id), dispensing_unit: lot.dispensing_unit),
                 lot_number: lot.lot_number, expires_on: lot.expires_on.iso8601, manufacturer: lot.manufacturer }
             else
               { id: lot.id, item: item(catalog.fetch(lot.catalog_item_id), dispensing_unit: lot.dispensing_unit),
                 lot_number: lot.lot_number, expires_on: lot.expires_on.iso8601, manufacturer: lot.manufacturer }
             end
      return body unless bnafar

      vmp = if lot.immunobiological? || lot.vector_control? then :lookup
            elsif lot.supply? then nil
            else catalog[lot.catalog_item_id]&.vmp_code
            end
      body.merge(bnafar: { version: lot.bnafar_version, missing: ::Bnafar::LotFields.missing(lot, vmp_code: vmp) })
    end

    def vector_lot(lot)
      { id: lot.id, item: vector_item(lot.vector_product), lot_number: lot.lot_number, expires_on: lot.expires_on.iso8601,
        manufacturer: lot.manufacturer }
    end

    def immunobiological_lot(lot)
      maker = Vaccination::Immunobiologicals.find(lot.immunobiological_code)&.manufacturer(lot.manufacturer_key)
      { id: lot.id, item: immunobiological_item(lot.immunobiological_code), lot_number: lot.lot_number, expires_on: lot.expires_on.iso8601,
        manufacturer: maker&.name || lot.manufacturer, manufacturer_key: lot.manufacturer_key }
    end

    # Entrada gravada (nota, doação ou abertura): `{ id, kind, location, items, at }`,
    # sem envelope. Um item por movimento, na ordem do pedido, com a quantidade
    # em duas casas. `movements` carrega o lote (`stock_lot`).
    def entry(entry, movements:, catalog:)
      { id: entry.id, kind: entry.kind, location: location(entry.stock_location),
        items: movements.map { |movement| { lot: lot(movement.stock_lot, catalog: catalog), quantity: Quantity.dump(movement.quantity) } },
        at: entry.created_at.iso8601 }
    end

    # Transferência (contrato §5/H2): `{ id, from, to, status, sent_at, received_at,
    # items: [ { lot, quantity_sent, quantity_received|null, difference|null } ] }`,
    # sem envelope. `difference` = enviado - recebido (duas casas), nulo enquanto
    # não foi recebida. O motivo da diferença só vai com `reasons: true` (o
    # detalhe, para quem pode receber no destino): é texto livre, nunca na lista.
    # `transfer` carrega itens (com o lote) e os dois locais (com a unidade).
    # Itens em ordem estável: número do lote, id.
    def transfer(transfer, catalog:, reasons: false)
      items = transfer.items.sort_by { |item| [ item.stock_lot.lot_number, item.stock_lot_id ] }.map do |item|
        received = item.quantity_received
        row = { lot: lot(item.stock_lot, catalog: catalog), quantity_sent: Quantity.dump(item.quantity_sent),
                quantity_received: received && Quantity.dump(received),
                difference: received && Quantity.dump(item.quantity_sent - received) }
        reasons ? row.merge(reason: item.difference_reason) : row
      end
      { id: transfer.id, from: location(transfer.from_location), to: location(transfer.to_location), status: transfer.status,
        sent_at: transfer.sent_at.iso8601, received_at: transfer.received_at&.iso8601, items: items }
    end

    # Saída externa (módulo 27b, contrato §4): `{ id, location, exit_type, destination_kind,
    # destination_code, version, recorded_at, items: [ { lot, quantity } ] }`, sem envelope. O
    # motivo (texto livre, cifrado) só vai com `reason: true` (o detalhe e a gravação), nunca na
    # lista. `row` carrega o local (com a unidade) e os itens (com o lote). Itens em ordem
    # estável: número do lote, id.
    def external_exit(row, catalog:, reason: false)
      items = row.items.sort_by { |item| [ item.stock_lot.lot_number, item.stock_lot_id ] }.map do |item|
        { lot: lot(item.stock_lot, catalog: catalog), quantity: item.quantity }
      end
      body = { id: row.id, location: location(row.stock_location), exit_type: row.exit_type, destination_kind: row.destination_kind,
               destination_code: row.destination_code, version: row.version, recorded_at: row.recorded_at.iso8601, items: items }
      reason ? body.merge(reason: row.reason) : body
    end

    # Ajuste (contrato §6/H2/H12): `{ id, location, lot, kind, status, quantity,
    # counted_quantity|null, balance_at_request, reason, requested_by: { user_id,
    # name }, decided_by: { user_id, name }|null, decision_reason|null, created_at }`,
    # sem envelope. `quantity` é o EFEITO no estoque, com sinal (o delta da
    # contagem; perda e vencimento saem negativos, como o movimento). O motivo é
    # texto livre: só no corpo. `adjustment` carrega o local (com a unidade), o
    # lote e os dois usuários (com o perfil, para o nome). Lote de
    # imunobiológico (§15 V4): mais `loss_code` (motivo SIES, nulo fora de
    # perda e vencimento); o <adjustment> de medicamento não muda.
    def adjustment(adjustment, catalog:)
      body = adjustment_body(adjustment, catalog)
      adjustment.stock_lot.immunobiological? ? body.merge(loss_code: adjustment.loss_code) : body
    end

    def adjustment_body(adjustment, catalog)
      decider = adjustment.decided_by_user
      { id: adjustment.id, location: location(adjustment.stock_location), lot: lot(adjustment.stock_lot, catalog: catalog),
        kind: adjustment.kind, status: adjustment.status, quantity: Quantity.dump(adjustment.quantity),
        counted_quantity: adjustment.counted_quantity && Quantity.dump(adjustment.counted_quantity),
        balance_at_request: Quantity.dump(adjustment.balance_at_request), reason: adjustment.reason,
        requested_by: person(adjustment.requested_by_user), decided_by: decider && person(decider),
        decision_reason: adjustment.decision_reason, created_at: adjustment.created_at.iso8601 }
    end

    # { user_id, name } (o nome é o do perfil profissional; sem perfil, null).
    def person(user) = { user_id: user.id, name: user.professional&.professional_name }

    # <prescription_view> (contrato §2, H3, H12): a receita para a farmácia. NOMINAL
    # (o chamador grava a trilha). `summary` = Dispensed.summary; `today` é o dia
    # da cidade. `valid_until` e `expired` valem POR ITEM; no topo, `valid_until`
    # é o maior dos itens e `expired` só quando TODOS venceram (Desvio 8); sem
    # item, `valid_until` é a emissão e `expired` segue o relógio. O
    # paciente sai só com `has_cpf` e `cns_masked`; nunca CPF, CNS nem a
    # identificação do paciente do 19d. `item` é o <item> do catálogo (null no
    # texto livre), com a unidade de dispensação da regra.
    def prescription_view(prescription, patient:, summary:, settings:, today:, catalog: {})
      items = prescription.items.map { |item| prescription_item(item, summary.fetch(item.id), settings: settings, today: today, entry: catalog[item.catalog_item_id]) }
      short_code = prescription.kind == "digital" ? ClinicalDocuments::Codes.display(prescription.record.short_code) : nil
      # Receita sem itens (não nasce pelas rotas, mas não derruba): vale até o dia da emissão.
      valid_until = prescription.items.map(&:valid_until).max || prescription.issued_on
      expired = items.empty? ? Validity.expired?(valid_until, today: today) : items.all? { |row| row[:expired] }
      { kind: prescription.kind, id: prescription.id, short_code: short_code, issued_on: prescription.issued_on.iso8601,
        valid_until: valid_until.iso8601, expired: expired,
        cancelled: prescription.cancelled, prescriber: prescription.prescriber,
        patient: { id: patient.id, display_name: patient.display_name, **Patients::IdentifierJson.call(patient) }, items: items }
    end

    # Item da receita com o que já saiu. `next_allowed_on` só no item contínuo
    # com retirada anterior (a última + o intervalo da cidade).
    def prescription_item(item, summary, settings:, today:, entry: nil)
      next_allowed = item.continuous && summary[:last_on] ? summary[:last_on] + settings.continuous_interval_days : nil
      { id: item.id, catalog_item_id: item.catalog_item_id, item: entry && catalog_item(entry), free_text: item.free_text,
        printed_description: item.printed_description, quantity: Quantity.dump(item.quantity), quantity_unit: item.quantity_unit,
        dosage_instructions: item.dosage_instructions, continuous: item.continuous, controlled: item.controlled,
        retention_required: item.retention_required, valid_until: item.valid_until.iso8601,
        expired: Validity.expired?(item.valid_until, today: today), dispensed_total: Quantity.dump(summary[:total]),
        last_dispensed_on: summary[:last_on]&.iso8601, next_allowed_on: next_allowed&.iso8601, completed: summary[:completed] }
    end

    # Relações que `dispensation` lê (para o includes de quem chama).
    DISPENSATION_PRELOAD = [ { stock_location: :health_unit }, { dispensed_by_user: :professional }, { items: :stock_lot }, :supply_enrollment ].freeze

    # <dispensation> (contrato §2, H2, H12): NOMINAL (quem lista grava a trilha).
    # `{ id, location, prescription: { kind, id }, patient: { id, display_name,
    # has_cpf, cns_masked }, by: { name, role }, at, items, retention }`; cada
    # item `{ id, prescription_item_id, catalog_item_id, item: <item>|null,
    # lot_id, lot: { id, lot_number, expires_on }, quantity, returned_total,
    # mapped_from_free_text }`, com a unidade de dispensação do LOTE.
    # `prescription_item_id` é o id do item da receita (do 19c ou da externa), o
    # mesmo da <prescription_view>. `retention` só quando `retained`
    # (`{ notification_number|null }`), senão null. `returned` = devolvido por
    # item (Dispensed.returned_totals; lido aqui quando não vem).
    #
    # Módulo 27 insumos (Task 11; Q10, D5 do dashboard): a retirada pela
    # inscrição sai com `prescription: null`, `supply_enrollment: { id,
    # program }` e `collector: { name } | null` (nunca o documento de quem
    # retira, nem o motivo da exceção); o item dela, com `supply_catalog_item_id`
    # e o <item> do insumo (Json.supply_item), `catalog_item_id` e
    # `prescription_item_id` nulos. `catalog` é { item_id => MedicationCatalogItem
    # | SupplyCatalogItem } (Json.catalog_for). A de medicamento não muda (sem
    # as chaves novas).
    def dispensation(dispensation, catalog:, patient:, returned: nil)
      rows = dispensation.items.sort_by { |row| [ row.created_at, row.id ] }
      returned ||= Dispensed.returned_totals(rows.map(&:id))
      { id: dispensation.id, location: location(dispensation.stock_location), **dispensation_origin(dispensation),
        patient: { id: patient.id, display_name: patient.display_name, **Patients::IdentifierJson.call(patient) },
        by: { name: dispensation.dispensed_by_user.professional&.professional_name, role: dispensation.dispensed_by_role },
        at: dispensation.dispensed_at.iso8601,
        items: rows.map { |row| dispensation_item(row, catalog: catalog, returned: returned.fetch(row.id, BigDecimal("0"))) },
        retention: dispensation.retained ? { notification_number: dispensation.notification_number } : nil }
    end

    # A receita (19c ou externa) ou, no módulo 27, a inscrição e quem retirou.
    def dispensation_origin(dispensation)
      enrollment = dispensation.supply_enrollment
      if enrollment
        return { prescription: nil, supply_enrollment: { id: enrollment.id, program: enrollment.program },
                 collector: dispensation.collector_name ? { name: dispensation.collector_name } : nil }
      end

      { prescription: { kind: dispensation.clinical_document_id ? "digital" : "external",
                        id: dispensation.clinical_document_id || dispensation.external_prescription_id } }
    end

    def dispensation_item(row, catalog:, returned:)
      lot = row.stock_lot
      body = { id: row.id, prescription_item_id: row.prescription_item_id || row.external_prescription_item_id, catalog_item_id: row.catalog_item_id }
      if row.supply_catalog_item_id
        entry = catalog[row.supply_catalog_item_id]
        body.merge!(supply_catalog_item_id: row.supply_catalog_item_id,
                    item: entry.is_a?(SupplyCatalogItem) ? supply_item(entry, dispensing_unit: lot.dispensing_unit) : nil)
      else
        entry = catalog[row.catalog_item_id]
        body[:item] = entry && item(entry, dispensing_unit: lot.dispensing_unit)
      end
      body.merge(lot_id: lot.id, lot: { id: lot.id, lot_number: lot.lot_number, expires_on: lot.expires_on.iso8601 },
                 quantity: Quantity.dump(row.quantity), returned_total: Quantity.dump(returned), mapped_from_free_text: row.mapped_from_free_text)
    end

    # Paciente achado pela busca de pessoa (contrato §2, L8 do 24a): só
    # `has_cpf` e `cns_masked`, nunca o CPF nem o CNS inteiros.
    def patient_lookup(patient) = { patient_id: patient.id, display_name: patient.display_name, **Patients::IdentifierJson.call(patient) }

    # Candidato a duplicado: a forma do módulo 25 (sem CNS nem mãe).
    def duplicate(patient)
      { patient_id: patient.id, display_name: patient.display_name, birth_date: patient.birth_date, has_cpf: patient.cpf.present? }
    end

    # Os cinco parâmetros da cidade, como o contrato §3.
    def settings(setting) = Catalog::SETTING_RANGES.keys.index_with { |key| setting.public_send(key) }

    # Itens do catálogo da plataforma por id: os medicamentos e (módulo 27) os
    # materiais, uma consulta por catálogo (uuid: os ids nunca colidem). Quem
    # valida uma linha confere a classe (o id de um material não é medicamento).
    def catalog_for(ids)
      ids = ids.compact.uniq
      return {} if ids.empty?

      medication_catalog_for(ids).merge(SupplyCatalogItem.where(id: ids).index_by(&:id))
    end

    # Só os medicamentos (rotas que não aceitam insumo: receita e dispensação).
    def medication_catalog_for(ids) = MedicationCatalogItem.where(id: ids.compact.uniq).index_by(&:id)
  end
end
