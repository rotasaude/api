# Módulo 26b, Task 1 (contrato §2; pré-voo B5, A-c5, A-n3): a SIGTAP da
# plataforma passa a guardar o faturamento da competência — valores SH e SP,
# financiamento e rubrica (programa FAEC) do procedimento; o catálogo de
# financiamentos (tb_financiamento) e de atributos (tb_detalhe); as
# compatibilidades principal × secundário com os dois instrumentos
# (rl_procedimento_compativel) e as habilitações (rl_procedimento_habilitacao).
# Os índices únicos seguem o dado real da 202611 (B5): o mesmo par volta com
# TP_COMPATIBILIDADE diferente, e a mesma habilitação com NU_GRUPO_HABILITACAO
# diferente. Releases antigas ficam com nulo e sem linhas. As tabelas novas são
# imutáveis pelo mesmo guard dos demais códigos (db/platform_triggers.sql).
# Irreversível.
class AddSigtapBillingData < ActiveRecord::Migration[8.1]
  def up
    add_column :sigtap_procedures, :amount_sh_cents, :integer
    add_column :sigtap_procedures, :amount_sp_cents, :integer
    add_column :sigtap_procedures, :financing_code, :string, limit: 2
    add_column :sigtap_procedures, :rubric_code, :string, limit: 6

    create_table :sigtap_financings, force: :cascade do |t|
      t.uuid :release_id, null: false
      t.string :code, limit: 2, null: false
      t.text :name, null: false
      t.index %i[release_id code], unique: true, name: "idx_sigtap_financings_unique"
    end

    create_table :sigtap_attributes, force: :cascade do |t|
      t.uuid :release_id, null: false
      t.string :code, limit: 3, null: false
      t.text :name, null: false
      t.index %i[release_id code], unique: true, name: "idx_sigtap_attributes_unique"
    end

    create_table :sigtap_procedure_compatibilities, force: :cascade do |t|
      t.uuid :release_id, null: false
      t.string :principal_code, limit: 10, null: false
      t.string :principal_instrument_code, limit: 2, null: false
      t.string :secondary_code, limit: 10, null: false
      t.string :secondary_instrument_code, limit: 2, null: false
      t.string :compatibility_type, limit: 1, null: false
      t.integer :max_quantity
      t.index %i[release_id principal_code principal_instrument_code secondary_code secondary_instrument_code compatibility_type],
              unique: true, name: "idx_sigtap_procedure_compatibilities_unique"
    end

    create_table :sigtap_procedure_habilitations, force: :cascade do |t|
      t.uuid :release_id, null: false
      t.string :procedure_code, limit: 10, null: false
      t.string :habilitation_code, limit: 4, null: false
      t.string :habilitation_group, limit: 4
      t.index "release_id, procedure_code, habilitation_code, COALESCE(habilitation_group, ''::character varying)",
              unique: true, name: "idx_sigtap_procedure_habilitations_unique"
    end

    %i[sigtap_financings sigtap_attributes sigtap_procedure_compatibilities sigtap_procedure_habilitations].each do |table|
      add_foreign_key table, :terminology_releases, column: :release_id
    end

    execute File.read(Rails.root.join("db/platform_triggers.sql"))
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end
end
