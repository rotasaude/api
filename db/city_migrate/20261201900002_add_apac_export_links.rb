# Módulo 26b, follow-up 2 da Task 12 (Q52): a ligação gravada do que cada
# versão da remessa APAC contou — remessa × autorização × realizado, com as
# unidades do realizado que a APAC levou. Só ids e a contagem (nenhum dado
# pessoal, nada cifrado). Gravada na mesma transação da geração, só INSERT;
# o trigger (db/city_triggers.sql, bloco "Módulo 26b") recusa UPDATE, DELETE
# e TRUNCATE. Substitui o replay que decifrava as remessas para recontar.
# Sem backfill. A 20261130900001 e a 20261201900001 não se editam.
# Irreversível.
class AddApacExportLinks < ActiveRecord::Migration[8.1]
  def up
    create_table :apac_export_links, id: :uuid do |t|
      t.references :apac_export, type: :uuid, null: false, foreign_key: true, index: false
      t.references :regulation_authorization, type: :uuid, null: false, foreign_key: true, index: true
      t.references :performed_procedure, type: :uuid, null: false, foreign_key: true, index: true
      t.integer :units, null: false
    end
    add_index :apac_export_links, %i[apac_export_id regulation_authorization_id performed_procedure_id], unique: true,
                                                                                                          name: "idx_apac_export_links_unique"
    add_check_constraint :apac_export_links, "units >= 1", name: "ck_apac_export_links_units"

    execute File.read(Rails.root.join("db/city_triggers.sql"))
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end
end
