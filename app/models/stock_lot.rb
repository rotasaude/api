# Lote de um item do catálogo CATMAT (ADR 0045): número único por item na
# cidade, validade e a unidade de dispensação gravada na primeira entrada
# (Desvio 1). Só acréscimo (trigger). O saldo é por local: a soma dos
# movimentos (local, lote). Módulo 29 (ADR 0047, Desvio 3): o lote de
# imunobiológico (item_kind) não tem CATMAT, tem o código do imunobiológico e
# o fabricante pela `key` estável do catálogo (§15 V19: nunca o código RNDS;
# pode ser nulo), sempre em doses (CHECK). Módulo 35a (ADR 0054; contrato §4):
# o lote vector_control só tem o produto da vigilância ambiental (sem CATMAT,
# imunobiológico nem fabricante; CHECK); a unidade de dispensação é a do
# produto, conferida no comando. Módulo 27 insumos: o lote supply tem o
# material do catálogo da plataforma (`supply_catalog_item_id`, sem FK) e o
# CATMAT, nunca o AMPP (CHECK); número único por material.
class StockLot < ApplicationRecord
  belongs_to :created_by_user, class_name: "User"
  belongs_to :vector_product, optional: true, inverse_of: :stock_lots
  has_many :movements, class_name: "StockMovement", inverse_of: :stock_lot
  has_many :blocks, class_name: "StockLotBlock", inverse_of: :stock_lot

  # Dados do envio à BNAFAR (módulo 27b): preenchem-se depois, uma vez (trigger
  # stock_lots_bnafar_guard; o preço pode trocar), e cada escrita sobe
  # bnafar_version.
  BNAFAR_COLUMNS = %w[unit_price_cents manufacturer_cnpj manufacturer_international anvisa_registration health_program ium
                      ampp_code].freeze

  def bnafar_fields = attributes.slice(*BNAFAR_COLUMNS)

  def immunobiological? = item_kind == "immunobiological"
  def vector_control? = item_kind == "vector_control"
  def supply? = item_kind == "supply"

  # Item do catálogo da plataforma: o medicamento ou o material.
  def item_id = catalog_item_id || supply_catalog_item_id

  def expired?(today = Time.zone.today) = expires_on < today
end
