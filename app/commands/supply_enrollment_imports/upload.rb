# Envio da planilha dos pacientes atuais dos programas de insumos (módulo 27;
# contrato §3; D14, Q12): lê (Reader), confere em dry_run (Validator: nenhum
# paciente nasce aqui) e grava a importação `validated` com as linhas (só a
# situação e os códigos) e o relatório (só contagens e códigos). Nenhuma
# inscrição antes do Apply. O arquivo fica cifrado em `file_data` até o apply
# ou o discard; a resposta nunca o devolve.
module SupplyEnrollmentImports
  module Upload
    BATCH = 1_000

    module_function

    # -> Result.ok(import:) | fail(:invalid_file | :file_too_large, details: { path: "file_base64" })
    def call(bytes:, by:, now: Time.current)
      read = Reader.call(bytes)
      return read if read.failure?

      lines = Validator.call(rows: read.payload.fetch(:rows), today: now.in_time_zone.to_date)
      import = SupplyEnrollmentImport.transaction do
        created = SupplyEnrollmentImport.create!(file_sha256: Digest::SHA256.hexdigest(bytes), file_data: bytes.dup.force_encoding(Encoding::UTF_8),
                                                 uploaded_by_user: by, created_at: now, updated_at: now)
        lines.each_slice(BATCH) do |slice|
          SupplyEnrollmentImportRow.insert_all!(slice.map do |line|
            { supply_enrollment_import_id: created.id, line: line.line, status: line.status, error_codes: line.error_codes, created_at: now }
          end)
        end
        created.update!(status: "validated", rows_total: lines.size, rows_valid: lines.count(&:valid?), report: created.report_snapshot,
                        version: created.version + 1)
        created
      end
      Result.ok(import: import)
    end
  end
end
