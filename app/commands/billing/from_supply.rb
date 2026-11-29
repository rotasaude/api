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

    GROUP = "ostomy_bag".freeze
    BPA_I = "02".freeze

    module_function

    # dispensation: Dispensation pela inscrição -> { created: Integer }
    def call(dispensation)
      items = DispensationItem.where(dispensation_id: dispensation.id, supply_group: GROUP).order(:created_at, :id).to_a
      done = PerformedProcedure.where(dispensation_item_id: items.map(&:id)).pluck(:dispensation_item_id).to_set
      pending = items.reject { |item| done.include?(item.id) }
      return { created: 0 } if pending.empty?

      performed_on = dispensation.dispensed_at.in_time_zone.to_date
      cache = SigtapCache.new
      release = cache.release(performed_on.strftime("%Y%m"))
      codes = SupplyCatalogItem.where(id: pending.map(&:supply_catalog_item_id).uniq).pluck(:id, :sigtap_code).to_h
      billable = pending.select do |item|
        bpa_i_code?(cache, release, codes[item.supply_catalog_item_id]) && PerformedProcedure::QUANTITY.cover?(item.quantity.to_i)
      end
      return { created: 0 } if billable.empty?

      unit = HealthUnit.find_by(id: StockLocation.where(id: dispensation.stock_location_id).pick(:health_unit_id))
      responsible = unit&.ostomy_responsible_professional&.user
      raise ResponsibleMissing, "ostomy_responsible_missing dispensation_id=#{dispensation.id}" unless responsible

      establishment = Establishment.for_unit(unit)
      facts = { patient: dispensation.patient, establishment: establishment, professional: responsible,
                cbo_code: Staff.cbo_for(responsible, establishment), performed_on: performed_on, cid10: cid10(dispensation) }
      billable.each { |item| insert!(item, codes.fetch(item.supply_catalog_item_id), facts) }
      { created: billable.size }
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

    private_class_method :cid10, :insert!
  end
end
