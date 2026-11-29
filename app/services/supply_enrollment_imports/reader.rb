# Leitura da planilha dos pacientes atuais dos programas de insumos (módulo
# 27; D14, Q12). A leitura é a do saldo inicial do 27b (OpeningImports::Reader:
# UTF-8 com o BOM aceito, `;`, CRLF ou LF, aspas RFC 4180, linha em branco
# ignorada; Latin-1, cabeçalho diferente ou coluna a menos → `invalid_file`),
# com o cabeçalho D14 exato e os tetos desta planilha: acima de 2 MB
# decodificados ou de 5.000 linhas → `file_too_large`. Puro: sem banco.
#
# Cada linha: `{ line:, programa:, cpf:, … }` (texto sem os espaços das
# pontas; vazio = nil). `line` é a linha da planilha (o cabeçalho é a 1).
module SupplyEnrollmentImports
  module Reader
    HEADER = %w[programa cpf cns cid10 tipo_insulina aplicacoes_dia medicoes_dia tipo_estoma validade cnes_unidade].freeze
    MAX_BYTES = 2 * 1024 * 1024
    MAX_ROWS = 5_000

    module_function

    # -> Result.ok(rows:) | fail(:invalid_file | :file_too_large, details: { path: "file_base64" })
    def call(bytes) = OpeningImports::Reader.call(bytes, header: HEADER, max_bytes: MAX_BYTES, max_rows: MAX_ROWS)
  end
end
