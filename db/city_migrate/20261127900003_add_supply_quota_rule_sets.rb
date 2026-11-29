# Módulo 27 insumos (Task 8, fix round 1; contrato Q21): a versão do conjunto de
# regras de cota de cada programa. Antes era o MAX(version) das regras ativas,
# que volta atrás quando o conjunto é trocado por uma lista vazia (a troca
# velha passava a conferência: ABA). A linha por programa guarda a versão, que
# só sobe (cada troca aceita, vazia ou não, soma 1) e é a trava da troca
# (SELECT ... FOR UPDATE). Nunca apagada (trigger em db/city_triggers.sql).
# Irreversível.
class AddSupplyQuotaRuleSets < ActiveRecord::Migration[8.1]
  # Espelho de Supplies::Catalog::PROGRAMS no dia desta migração.
  PROGRAMS = %w[diabetes ostomy].freeze

  def up
    create_table :supply_quota_rule_sets, id: :uuid do |t|
      t.string :program, null: false
      t.bigint :version, null: false, default: 0
      t.references :updated_by_user, type: :uuid, foreign_key: { to_table: :users }, index: false
      t.datetime :updated_at, null: false
      t.index :program, unique: true, name: "idx_supply_quota_rule_sets_program"
      t.check_constraint "program::text = ANY (ARRAY[#{PROGRAMS.map { |p| "'#{p}'" }.join(', ')}]::text[]) AND version >= 0", name: "ck_supply_quota_rule_sets"
    end

    execute File.read(Rails.root.join("db/city_triggers.sql"))
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end
end
