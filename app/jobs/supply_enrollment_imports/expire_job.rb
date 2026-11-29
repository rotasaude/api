# Retenção da importação dos pacientes dos programas (módulo 27, Task 16;
# Q30): a importação conferida (`validated`; a `uploaded` não fica gravada,
# o Upload a confere na mesma transação) que não foi aplicada nem descartada
# em EXPIRES_AFTER vira `discarded` (version + 1), sem o arquivo cifrado e sem
# as linhas. Q31 (I4, opção b): a aplicação interrompida no meio (alguma
# linha `applied`) expira do mesmo jeito, mas as linhas ficam (o trigger só
# deixa apagar as da importação descartada sem linha aplicada), com as
# inscrições abertas; as pendentes não são mais aplicadas. Diário, cidade por cidade, com o
# `supply_programs` ligado ou não: a retenção da §9 não depende do
# interruptor (desligar nunca guarda dado por mais tempo). Sem evento (o
# Discard também não publica).
#
# Trava a importação com FOR UPDATE SKIP LOCKED (um apply em curso a segura e
# ela fica para a rodada seguinte) e confere o corte de novo sob a trava.
module SupplyEnrollmentImports
  class ExpireJob < ApplicationJob
    prepend EachCityJob
    queue_as :housekeeping

    EXPIRES_AFTER = 7.days

    def perform
      cutoff = Time.current - EXPIRES_AFTER
      SupplyEnrollmentImport.where(status: "validated").where("created_at < ?", cutoff).order(:id).pluck(:id).each { |id| expire!(id, cutoff) }
    end

    private

    def expire!(id, cutoff)
      SupplyEnrollmentImport.transaction do
        import = SupplyEnrollmentImport.where(id: id, status: "validated").where("created_at < ?", cutoff).lock("FOR UPDATE SKIP LOCKED").first
        next unless import

        rows = SupplyEnrollmentImportRow.where(supply_enrollment_import_id: import.id)
        partly_applied = rows.exists?(status: "applied")
        import.update!(status: "discarded", file_data: nil, version: import.version + 1)
        rows.delete_all unless partly_applied
      end
    end
  end
end
