# Inativação em 180 dias (módulo 27; pré-voo A16): a inscrição `active` sem
# retirada nem (re)ativação há mais de INACTIVE_AFTER_DAYS vira `inactive`. O
# corte é GREATEST(last_withdrawal_at, activated_at) < agora - 180 dias; a
# renovação e a reativação pela farmácia gravam `activated_at: agora`, por isso
# reiniciam a contagem. Diário, cidade por cidade, só com `supply_programs`
# utilizável (lido antes de tocar nas inscrições).
#
# Trava só a inscrição (FOR UPDATE SKIP LOCKED, lotes de BATCH_SIZE por id); não
# trava o paciente. Os outros caminhos travam paciente → inscrição e o SKIP LOCKED
# não espera, então não há deadlock. Sob a trava o corte é conferido de novo: uma
# retirada ou renovação que commitou entre a leitura do lote e a trava mantém a
# inscrição ativa. Idempotente: a segunda rodada não acha a inscrição.
module SupplyPrograms
  class InactivateJob < ApplicationJob
    prepend EachCityJob
    queue_as :housekeeping

    BATCH_SIZE = 500
    LAST_ACTIVITY = "GREATEST(last_withdrawal_at, activated_at)".freeze

    def perform
      return unless Gate.usable?(Current.city) # interruptor: lido antes das inscrições

      now = Time.current
      cutoff = now - Supplies::Catalog::INACTIVE_AFTER_DAYS.days
      cursor = nil
      loop do
        scope = SupplyEnrollment.where(status: "active").where("#{LAST_ACTIVITY} < ?", cutoff)
        scope = scope.where("id > ?", cursor) if cursor
        ids = scope.order(:id).limit(BATCH_SIZE).pluck(:id)
        break if ids.empty?

        inactivate!(ids, cutoff: cutoff, now: now)
        cursor = ids.last
      end
    end

    private

    # Inativa as do lote que, sob a trava, seguem ativas e abaixo do corte da
    # rodada; devolve quantas. As que outra transação segura ficam para a
    # rodada seguinte.
    def inactivate!(ids, cutoff:, now:)
      SupplyEnrollment.transaction do
        rows = SupplyEnrollment.where(id: ids, status: "active").where("#{LAST_ACTIVITY} < ?", cutoff)
                               .order(:id).lock("FOR UPDATE SKIP LOCKED").to_a
        rows.each do |enrollment|
          enrollment.update!(status: "inactive", version: enrollment.version + 1)
          SupplyEnrollmentEvent.create!(supply_enrollment: enrollment, kind: "inactivated", at: now)
          DomainEvents.publish("supply_enrollment.inactivated", supply_enrollment_id: enrollment.id)
        end
        rows.size
      end
    end
  end
end
