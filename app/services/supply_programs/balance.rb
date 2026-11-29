# Saldo do ciclo de cada cota da inscrição (módulo 27; contrato §4; Review
# Focus 1; Task 10 N3). Retiradas = os itens das dispensações DESTA inscrição
# (`supply_enrollment_id`) com o `supply_group` da cota, líquidos de devolução
# (Pharmacy::Dispensed.returned_totals), só os de líquido > 0, em ordem de
# `dispensed_at`. O ciclo começa no dia local (fuso da cidade) da primeira
# retirada; uma retirada no dia `>= início + period_days` abre ciclo novo nesse
# dia. Hoje dentro do ciclo: `available = quantity − entregue` (nunca abaixo de
# 0: a exceção do farmacêutico pode passar da cota), `period_end` = o último
# dia do ciclo (`início + period_days − 1`). Sem ciclo vigente hoje: `available
# = quantity`, `period_start`/`period_end` nulos — a sobra não acumula. A
# devolução abate a retirada original, que fica no ciclo dela. Soma todas as
# unidades (decisão 16). Não muda o Pharmacy::Dispensed do medicamento.
# Q23: a conta é em DATAS no fuso da cidade (`in_time_zone` no Time.zone que o
# CityConnection.with põe), nunca em instantes: a retirada das 23h30 locais
# conta naquele dia local; o ciclo do dia 1 vai até o dia 30 inclusive.
module SupplyPrograms
  module Balance
    Cycle = Data.define(:quantity, :delivered, :available, :period_start, :period_end)
    ZERO = BigDecimal("0")

    module_function

    # -> Cycle | nil (grupo fora da cota da inscrição)
    def for(enrollment, group, now: Time.current) = all(enrollment, now: now)[group]

    # -> { group => Cycle }, na ordem da cota; numa consulta (mais uma das devoluções).
    def all(enrollment, now: Time.current)
      quotas = Array(enrollment.quotas)
      return {} if quotas.empty?

      today = now.in_time_zone.to_date
      lines = withdrawals(enrollment, quotas.map { |quota| quota["group"] })
      quotas.to_h do |quota|
        [ quota["group"], cycle(quota["quantity"].to_i, quota["period_days"].to_i, lines.fetch(quota["group"], []), today) ]
      end
    end

    # { group => [[dia local, líquido]] } em ordem de dispensed_at.
    def withdrawals(enrollment, groups)
      rows = DispensationItem.joins(:dispensation).where(dispensations: { supply_enrollment_id: enrollment.id }, supply_group: groups)
                             .order("dispensations.dispensed_at", :id)
                             .pluck(:id, :supply_group, :quantity, "dispensations.dispensed_at")
      returned = Pharmacy::Dispensed.returned_totals(rows.map(&:first))
      rows.each_with_object(Hash.new { |hash, key| hash[key] = [] }) do |(id, group, quantity, at), result|
        net = quantity - returned.fetch(id, ZERO)
        result[group] << [ at.in_time_zone.to_date, net ] if net.positive?
      end
    end

    def cycle(quantity, period_days, lines, today)
      start = nil
      delivered = ZERO
      lines.each do |day, net|
        if start.nil? || day >= start + period_days
          start = day
          delivered = ZERO
        end
        delivered += net
      end
      return Cycle.new(quantity: quantity, delivered: ZERO, available: quantity.to_d, period_start: nil, period_end: nil) unless start && today < start + period_days

      Cycle.new(quantity: quantity, delivered: delivered, available: [ quantity - delivered, ZERO ].max, period_start: start,
                period_end: start + period_days - 1)
    end

    private_class_method :withdrawals, :cycle
  end
end
