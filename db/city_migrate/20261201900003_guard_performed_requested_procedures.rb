# Módulo 26b, onda final (item 1): o solicitado realizado não some nem perde a
# marca — o trigger regulation_requested_procedures_performed_guard (bloco
# "Módulo 26b" do db/city_triggers.sql) recusa o DELETE da linha com
# performed_at e o UPDATE que o limpa. Esta migração só reaplica o arquivo de
# triggers: os bancos que já rodaram a 20261201900002 recebem a guarda. Sem
# mudança de tabela. Irreversível.
class GuardPerformedRequestedProcedures < ActiveRecord::Migration[8.1]
  def up
    execute File.read(Rails.root.join("db/city_triggers.sql"))
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end
end
