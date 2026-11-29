# Módulo 27 (insumos), Task 2: o catálogo de materiais da plataforma — o CATMAT
# das classes 6515 e 6550 (tira, lanceta, seringa, agulha de caneta, bolsa de
# estomia...). Tabelas próprias, não as do catálogo de medicamentos (D1): a
# release de insumo e a de medicamento são independentes (cada uma com a sua
# ativa e a sua importação em curso). Um item por código CATMAT, estável e
# nunca apagado (trigger). Dado público, sem dado de pessoa. Irreversível.
class CreateSupplyCatalog < ActiveRecord::Migration[8.1]
  # Espelho de Supplies::Catalog::GROUPS e CLASS_CODES (a migração nunca lê o app).
  GROUPS = %w[glucose_strip lancet insulin_syringe pen_needle ostomy_bag ostomy_accessory other].freeze
  CLASS_CODES = [ 6515, 6550 ].freeze

  def text_in(column, values)
    "#{column}::text = ANY (ARRAY[#{values.map { |v| "'#{v}'::text" }.join(', ')}])"
  end

  def up
    create_table :supply_catalog_releases, id: :uuid, default: -> { "gen_random_uuid()" } do |t|
      t.string :source, null: false, default: "catmat_6515_6550"
      t.string :imported_by, null: false, limit: 80
      t.datetime :imported_at, null: false
      t.string :status, null: false, default: "importing"
      t.integer :items_count, null: false, default: 0
      t.integer :hidden_count, null: false, default: 0
      t.integer :added_count, null: false, default: 0
      t.integer :changed_count, null: false, default: 0
      t.integer :removed_count, null: false, default: 0
      t.datetime :activated_at
      t.timestamps
      t.index :status, unique: true, where: "((status)::text = 'active'::text)", name: "idx_supply_catalog_releases_one_active"
      t.index :status, unique: true, where: "((status)::text = 'importing'::text)", name: "idx_supply_catalog_releases_one_importing"
      t.check_constraint text_in("status", %w[importing active superseded failed]), name: "ck_supply_catalog_releases_status"
      t.check_constraint "(status::text = 'active'::text) <= (activated_at IS NOT NULL)", name: "ck_supply_catalog_releases_activation"
    end

    create_table :supply_catalog_items, id: :uuid, default: -> { "gen_random_uuid()" } do |t|
      t.integer :catmat_code, null: false
      t.integer :class_code, null: false
      t.integer :pdm_code
      t.text :pdm_name, null: false
      t.text :description, null: false
      t.string :supply_unit, null: false, limit: 20
      t.boolean :unit_review, null: false, default: false
      t.string :sigtap_code, limit: 10
      t.string :group, null: false
      t.string :status, null: false, default: "active"
      t.boolean :hidden, null: false, default: false
      t.text :search_text, null: false
      t.uuid :first_release_id, null: false
      t.uuid :last_release_id, null: false
      t.datetime :source_updated_at
      t.timestamps
      t.index :catmat_code, unique: true, name: "idx_supply_catalog_items_catmat_code"
      t.index %i[status hidden], name: "idx_supply_catalog_items_searchable"
      t.index :group, name: "idx_supply_catalog_items_group"
      t.check_constraint "catmat_code > 0", name: "ck_supply_catalog_items_catmat_code"
      t.check_constraint "class_code IN (#{CLASS_CODES.join(', ')})", name: "ck_supply_catalog_items_class_code"
      t.check_constraint "sigtap_code IS NULL OR sigtap_code::text ~ '^[0-9]{10}$'::text", name: "ck_supply_catalog_items_sigtap_code"
      t.check_constraint text_in("\"group\"", GROUPS), name: "ck_supply_catalog_items_group"
      t.check_constraint text_in("status", %w[active removed]), name: "ck_supply_catalog_items_status"
    end
    add_foreign_key :supply_catalog_items, :supply_catalog_releases, column: :first_release_id
    add_foreign_key :supply_catalog_items, :supply_catalog_releases, column: :last_release_id

    execute File.read(Rails.root.join("db/platform_triggers.sql"))
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end
end
