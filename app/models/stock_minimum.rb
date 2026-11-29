# Estoque mínimo de um item num local (ADR 0045): alimenta o alerta de abaixo
# do mínimo. Nunca é apagado (trigger): mínimo zero desliga o alerta. Uma
# chave de item por linha (CHECK): medicamento, imunobiológico, produto da
# vigilância ambiental ou material (módulo 27 insumos), única no local.
class StockMinimum < ApplicationRecord
  belongs_to :stock_location
  belongs_to :updated_by_user, class_name: "User"
end
