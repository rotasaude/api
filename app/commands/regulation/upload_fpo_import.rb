# Envio da planilha da FPO (módulo 26b; Q2, Q10): lê (FpoCsv.read), confere
# (FpoCsv.check) e grava a importação já `validated`, na versão 1, com as
# linhas conferidas e o relatório — de uma vez, no INSERT: a guarda do banco
# (rota_fpo_import_guard) recusa UPDATE de importação `validated` que não
# muda a situação. Nada toca as linhas da FPO (só o apply). O arquivo não é
# guardado: só o SHA-256 dele.
module Regulation
  module UploadFpoImport
    module_function

    # -> Result.ok(import:) | fail(:invalid_file | :file_too_large, details: { path: "file_base64" })
    def call(bytes:, by:)
      read = FpoCsv.read(bytes)
      return read if read.failure?

      rows = FpoCsv.check(read.payload.fetch(:rows))
      import = FpoImport.create!(status: "validated", version: 1, file_sha256: Digest::SHA256.hexdigest(bytes), rows: rows,
                                 report: FpoCsv.report(rows), uploaded_by_user: by)
      Result.ok(import: import)
    end
  end
end
