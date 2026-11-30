# Dígito verificador (13ª posição) do número de APAC/AIH (módulo 26b; Q8, Q19).
#
# NÃO OFICIAL — gate de go-live. Não existe fórmula publicada: as Portarias SAS
# 492/2008, 916/2006 e 737/2010 dizem só que a 13ª posição é calculada pelo
# programa "DR SYSTEM"; o layout de exportação da APAC
# (vendor/regulation/2026-11-30/layout_Exportacao_APAC.pdf, sem versão; campos em
# apac_layout_2026-07-08.csv) traz "12 dígitos para sequencia e 1 para dígito
# verificador", sem algoritmo. Regra adotada pela Q19 (contrato 26b): os 12
# primeiros dígitos, como inteiro, mod 11; resto 10 vira 0. Fontes comunitárias
# independentes: blog "Meu hospital" (2011) e comentário de leitor (MOD(n;11),
# 10 → 0), e o repositório matheusbraga-dev/GerarNumeroAIH (main.py) — ver
# vendor/regulation/2026-11-30/check_digit_vectors.txt e
# evidencias/2026-11-29-mod26b-preparo/26b-fontes.md. Antes da primeira remessa,
# conferir com números reais (Autorizador do DATASUS ou APAC/AIH já processadas).
module Regulation
  module CheckDigit
    TWELVE = /\A\d{12}\z/

    module_function

    # twelve: os 12 primeiros dígitos (texto). -> o DV, um dígito (texto).
    def for(twelve)
      raise ArgumentError, "check digit needs exactly 12 digits" unless twelve.is_a?(String) && twelve.match?(TWELVE)

      remainder = twelve.to_i % 11
      (remainder == 10 ? 0 : remainder).to_s
    end
  end
end
