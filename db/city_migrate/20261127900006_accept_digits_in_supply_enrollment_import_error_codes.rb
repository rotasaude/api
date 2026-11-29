# Módulo 27 insumos (correção achada na prova no navegador): a trava de formato
# dos códigos de erro da linha da importação dos pacientes
# (ck_supply_enrollment_import_rows_error_codes, 20261127900005) só aceitava
# [a-z_], mas SupplyEnrollmentImports::Validator::CODES tem `invalid_cid10`, e
# o INSERT da linha com CID-10 inválido estourava CheckViolation (500). A
# trava passa a aceitar dígito; o resto (sem NULL, 2 a 40 caracteres por
# código, sem maiúscula nem espaço) fica igual. Remove e recria com o mesmo
# nome. A 20261127900005 já está aplicada e não se edita. Irreversível.
class AcceptDigitsInSupplyEnrollmentImportErrorCodes < ActiveRecord::Migration[8.1]
  CONSTRAINT = "ck_supply_enrollment_import_rows_error_codes".freeze

  def up
    remove_check_constraint :supply_enrollment_import_rows, name: CONSTRAINT
    add_check_constraint :supply_enrollment_import_rows,
                         "array_position(error_codes, NULL::text) IS NULL AND " \
                         "array_to_string(error_codes, ','::text) ~ '^([a-z0-9_]{2,40}(,[a-z0-9_]{2,40})*)?$'::text",
                         name: CONSTRAINT

    execute File.read(Rails.root.join("db/city_triggers.sql"))
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end
end
