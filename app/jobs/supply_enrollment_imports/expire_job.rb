# Retenção da importação dos pacientes dos programas (módulo 27, Task 16;
# Q30): a importação conferida (`validated`; a `uploaded` não fica gravada,
# o Upload a confere na mesma transação) que não foi aplicada nem descartada
# em EXPIRES_AFTER vira `discarded` (version + 1), sem o arquivo cifrado e sem
# as linhas (o trigger só deixa apagar as linhas da importação descartada sem
# linha aplicada). A aplicação interrompida no meio (alguma linha `applied`)
# não expira: fica para retomar. Diário, cidade por cidade, só com
# `supply_programs` utilizável (lido antes de tocar nas importações). Sem
# evento (o Discard também não publica).
#
# Trava a importação com FOR UPDATE SKIP LOCKED (um apply em curso a segura e
# ela fica para a rodada seguinte) e confere o corte de novo sob a trava.
module SupplyEnrollmentImports
  class ExpireJob < ApplicationJob
    prepend EachCityJob
    queue_as :housekeeping

    EXPIRES_AFTER = 7.days

    def perform
      return unless SupplyPrograms::Gate.usable?(Current.city) # interruptor: lido antes das importações

      cutoff = Time.current - EXPIRES_AFTER
      SupplyEnrollmentImport.where(status: "validated").where("created_at < ?", cutoff).order(:id).pluck(:id).each { |id| expire!(id, cutoff) }
    end

    private

    def expire!(id, cutoff)
      SupplyEnrollmentImport.transaction do
        import = SupplyEnrollmentImport.where(id: id, status: "validated").where("created_at < ?", cutoff).lock("FOR UPDATE SKIP LOCKED").first
        next unless import

        rows = SupplyEnrollmentImportRow.where(supply_enrollment_import_id: import.id)
        next if rows.exists?(status: "applied")

        import.update!(status: "discarded", file_data: nil, version: import.version + 1)
        rows.delete_all
      end
    end
  end
end
