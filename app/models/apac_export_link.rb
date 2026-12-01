# O que uma versão da remessa APAC contou (módulo 26b; follow-up 2 da Task 12;
# Q52): remessa × autorização × realizado, com as unidades do realizado que a
# APAC levou. Só ids e a contagem. Gravada na transação da geração
# (Regulation::GenerateApacExport); só acréscimo (trigger). A remessa da
# competência C lê as da versão mais nova de cada OUTRA competência da unidade
# (Regulation::ApacRemittance): a APAC não entra de novo, e as unidades do
# realizado que ela levou contam como usadas. Invariante (Q61), por UNIDADE:
# nenhuma unidade de um realizado em duas remessas vigentes (o realizado de
# quantidade 3 pode ter unidades em APACs de remessas diferentes).
class ApacExportLink < ApplicationRecord
  belongs_to :apac_export
  belongs_to :regulation_authorization
  belongs_to :performed_procedure
end
