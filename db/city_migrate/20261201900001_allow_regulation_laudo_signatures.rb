# Módulo 26b, Task 15 (assinatura do laudo, rotasaude.regulation_laudo.v1): a
# 20261130900001 abriu o RegulationLaudo só em signature_requests; a assinatura
# GRAVADA (signatures, ck_signatures_document_type) seguia com os quatro tipos
# do 19b/19c/21b e recusaria a do laudo. A trava passa a aceitar o
# RegulationLaudo. Remove e recria com o mesmo nome. A 20261130900001 não se
# edita. Irreversível.
class AllowRegulationLaudoSignatures < ActiveRecord::Migration[8.1]
  CONSTRAINT = "ck_signatures_document_type".freeze
  # Espelho de Signatures::DocumentTypes no dia desta migração (a migração não
  # lê código da aplicação: a lista do banco fica fixa).
  DOCUMENT_TYPES = %w[Consultation ConsultationAddendum ClinicalDocument LabReport RegulationLaudo].freeze

  def up
    remove_check_constraint :signatures, name: CONSTRAINT
    add_check_constraint :signatures, "document_type::text = ANY (ARRAY[#{DOCUMENT_TYPES.map { |type| "'#{type}'::text" }.join(', ')}])",
                         name: CONSTRAINT

    execute File.read(Rails.root.join("db/city_triggers.sql"))
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end
end
