# Produção da bolsa de estomia (módulo 27 insumos; contrato §6; D11, D12;
# rulings Q14/Q25 da Task 13): uma linha BPA-I por item `ostomy_bag`
# dispensado pela inscrição, source `supply`, com o paciente da dispensação,
# o profissional responsável do ponto de estomia (CBO do vínculo nele, Staff),
# a unidade do local como estabelecimento, o dia local da entrega, a
# quantidade inteira, o CID da inscrição e caráter eletivo. O código SIGTAP é
# o do material (catálogo da plataforma) e só vale se a release da
# competência — a do mês ou, sem ela, a última ativa anterior
# (Terminology::Sigtap.release_for) — o tem com o instrumento BPA-I ("02");
# senão o item é pulado, sem erro, como a quantidade fora de
# PerformedProcedure::QUANTITY. Idempotente por item (consulta + índice
# único em dispensation_item_id). A crítica é a de sempre (Billing::Critic).
#
# Reconferência (Q26): o faturamento pode ter sido ligado entre a entrega
# (que então passou sem as conferências dele) e este job, e o retry do
# ResponsibleMissing alarga a janela. Por isso o job refaz o que a entrega
# com faturamento ligado conferiria e só cria a linha se, ao mesmo tempo, o
# paciente tem CNS, o código é BPA-I na release e a quantidade, somada às
# linhas `supply` já faturadas (recorded) do paciente com o mesmo código no
# mês local de `performed_on` e às anteriores desta dispensação, cabe no
# `max_quantity` (nulo = sem teto). Conta sob a trava da entrega, na ordem da
# Pharmacy::DispenseSupplies (paciente KEY SHARE → inscrição FOR UPDATE):
# dois jobs do mesmo paciente não passam juntos. A falha pula o item: sem
# linha, sem retry, sem erro; o log leva só os ids e o motivo
# (patient_without_cns, supply_without_sigtap, invalid_quantity,
# sigtap_max_quantity). Devolve as contagens { created:, skipped: }.
#
# Falhas, sempre só com ids (o CID da inscrição é cifrado e nunca sai em
# mensagem, log ou evento):
# - o ponto sem responsável → ResponsibleMissing: o consumidor falha, o
#   evento fica pendente e a nova tentativa (Billing::SupplyProductionJob,
#   retry_on) grava depois de definido;
# - erro do banco no INSERT → InsertFailed sem a causa (o DETAIL do Postgres
#   traz a linha, com CID e paciente).
module Billing
  module FromSupply
    class ResponsibleMissing < StandardError; end
    class InsertFailed < StandardError; end

    GROUP = Supplies::Catalog::OSTOMY_BAG
    BPA_I = "02".freeze

    module_function

    # dispensation: Dispensation pela inscrição -> { created: Integer, skipped: Integer }
    def call(dispensation)
      items = DispensationItem.where(dispensation_id: dispensation.id, supply_group: GROUP).order(:created_at, :id).to_a
      return { created: 0, skipped: 0 } if items.empty?

      # Plataforma (SIGTAP e catálogo) antes das travas da cidade.
      performed_on = dispensation.dispensed_at.in_time_zone.to_date
      cache = SigtapCache.new
      release = cache.release(performed_on.strftime("%Y%m"))
      codes = SupplyCatalogItem.where(id: items.map(&:supply_catalog_item_id).uniq).pluck(:id, :sigtap_code).to_h
      valid = codes.values.uniq.select { |code| bpa_i_code?(cache, release, code) }
      limits = valid.to_h { |code| [ code, cache.max_quantity(release, code) ] }
      DispensationItem.transaction { bill(dispensation, items, codes, limits, performed_on) }
    end

    # Sob a trava da entrega: o que ainda não virou linha, conferido de novo.
    def bill(dispensation, items, codes, limits, performed_on)
      patient = Patient.lock("FOR KEY SHARE").find(dispensation.patient_id)
      SupplyEnrollment.lock.find(dispensation.supply_enrollment_id)
      done = PerformedProcedure.where(dispensation_item_id: items.map(&:id)).pluck(:dispensation_item_id).to_set
      pending = items.reject { |item| done.include?(item.id) }
      return { created: 0, skipped: 0 } if pending.empty?

      billed = billed_in_month(patient.id, limits.keys, performed_on)
      billable = pending.select do |item|
        reason = skip_reason(item, patient, codes[item.supply_catalog_item_id], limits, billed)
        skipped!(dispensation, item, reason) if reason
        reason.nil?
      end
      return { created: 0, skipped: pending.size } if billable.empty?

      unit = HealthUnit.find_by(id: StockLocation.where(id: dispensation.stock_location_id).pick(:health_unit_id))
      responsible = unit&.ostomy_responsible_professional&.user
      raise ResponsibleMissing, "ostomy_responsible_missing dispensation_id=#{dispensation.id}" unless responsible

      establishment = Establishment.for_unit(unit)
      facts = { patient: patient, establishment: establishment, professional: responsible,
                cbo_code: Staff.cbo_for(responsible, establishment), performed_on: performed_on, cid10: cid10(dispensation) }
      billable.each { |item| insert!(item, codes.fetch(item.supply_catalog_item_id), facts) }
      { created: billable.size, skipped: pending.size - billable.size }
    end

    # O motivo de pular o item, ou nil. `billed` acumula o que este job já
    # aceitou (as linhas anteriores da mesma dispensação contam no teto).
    def skip_reason(item, patient, code, limits, billed)
      return "patient_without_cns" if patient.cns.blank?
      return "supply_without_sigtap" unless limits.key?(code)

      quantity = item.quantity.to_i
      return "invalid_quantity" unless PerformedProcedure::QUANTITY.cover?(quantity) && item.quantity.frac.zero?

      limit = limits[code]
      return "sigtap_max_quantity" if limit && billed[code] + quantity > limit

      billed[code] += quantity
      nil
    end

    # { código => quantidade } das linhas `supply` ainda válidas do paciente no
    # mês local (performed_on é o dia local da entrega).
    def billed_in_month(patient_id, codes, performed_on)
      totals = Hash.new(0)
      return totals if codes.empty?

      month = performed_on.beginning_of_month..performed_on.end_of_month
      PerformedProcedure.recorded.where(source: "supply", patient_id: patient_id, sigtap_code: codes, performed_on: month)
                        .group(:sigtap_code).sum(:quantity).each { |code, quantity| totals[code] += quantity.to_i }
      totals
    end

    # Só ids e o motivo (nunca CID, CNS, código SIGTAP ou quantidade).
    def skipped!(dispensation, item, reason)
      Rails.logger.warn("[Billing::FromSupply] skipped dispensation_id=#{dispensation.id} dispensation_item_id=#{item.id} reason=#{reason}")
    end

    # O código existe na release (a da competência ou a última ativa anterior)
    # com o instrumento BPA-I — a mesma regra do Billing::Critic#instrument.
    # Também a conferência da entrega (Pharmacy::DispenseSupplies).
    def bpa_i_code?(cache, release, code)
      return false if release.nil? || code.blank?

      cache.procedure(release, code).present? && cache.instruments(release, code).include?(BPA_I)
    end

    # O CID da inscrição (decifrado só aqui; nil quando não é código válido).
    def cid10(dispensation)
      cid = ClinicalTerms.cid10_code(SupplyEnrollment.find(dispensation.supply_enrollment_id).cid10)
      cid == :invalid ? nil : cid
    end

    def insert!(item, code, facts)
      Record.insert!(**facts, source: "supply", sigtap_code: code, quantity: item.quantity.to_i, character: "elective", recorded_by: nil,
                              dispensation_item: item)
    rescue ActiveRecord::StatementInvalid => e
      # `cause: nil`: o erro do PG (com a linha recusada) não vai junto para o log do job.
      raise InsertFailed, "dispensation_item_id=#{item.id} #{e.class.name}", cause: nil
    end

    private_class_method :bill, :skip_reason, :billed_in_month, :skipped!, :cid10, :insert!
  end
end
