# Movimento de estoque (ADR 0045): só acréscimo (a re-cifra do motivo passa
# pela marca de CityEncryption). Quantidade com sinal pelo tipo; um documento
# por movimento (entrada, transferência, item de dispensação ou ajuste); o
# saldo (local, lote) nunca negativo (trigger). O motivo é cifrado e não sai
# em inspect, to_s, pretty_print nem as_json. Módulo 29 (ADR 0047, Desvio 7):
# abertura de frasco e dose de unidose (e a devolução dela) têm o frasco ou a
# dose por documento; o código do imunobiológico é cópia do lote (trigger).
# Módulo 35a (ADR 0054; A-1): a baixa do boletim e o estorno dela têm a medida
# por documento; o produto é cópia do lote (trigger).
# Módulo 35b (ADR 0054): a dose antirrábica (baixa e estorno) e a coleira têm
# a dose ou a coleira por documento.
# Módulo 27b: a saída externa tem a saída por documento; o desfazer da abertura
# (`opening_reversal`) tem a entrada de abertura.
# Módulo 27 insumos: o material do catálogo da plataforma é cópia do lote
# (trigger), a quarta chave de item.
class StockMovement < ApplicationRecord
  encrypts :reason

  belongs_to :stock_location
  belongs_to :stock_lot, inverse_of: :movements
  belongs_to :stock_entry, optional: true, inverse_of: :movements
  belongs_to :stock_transfer, optional: true
  belongs_to :dispensation_item, optional: true
  belongs_to :stock_adjustment, optional: true
  belongs_to :vial_opening, optional: true
  belongs_to :immunization, optional: true
  belongs_to :urgency_administration, optional: true
  belongs_to :vector_inspection_measure, optional: true, inverse_of: :movements
  belongs_to :rabies_vaccination, optional: true, inverse_of: :movements
  belongs_to :collar, optional: true, inverse_of: :movements
  belongs_to :stock_external_exit, optional: true, inverse_of: :movements
  belongs_to :recorded_by_user, class_name: "User"

  # Item do catálogo da plataforma: o medicamento ou o material.
  def item_id = catalog_item_id || supply_catalog_item_id

  def inspect = "#<StockMovement id=#{id} kind=#{kind}>"
  def to_s = inspect
  def pretty_print(pp) = pp.text(inspect)
  def as_json(*) = { "id" => id }
end
