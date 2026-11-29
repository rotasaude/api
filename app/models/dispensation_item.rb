# Item dispensado (ADR 0045): o item da receita (19c ou externa), o item do
# catálogo, o lote e a quantidade; o movimento dispensing aponta para cá. Só
# acréscimo (trigger). Nada clínico em inspect, to_s, pretty_print ou as_json.
# Módulo 27 insumos (contrato §4; D7): na dispensação por inscrição, o
# material do catálogo da plataforma (`supply_catalog_item_id`) no lugar do
# medicamento, sem item de receita, com o grupo copiado (`supply_group`); a
# exceção de cota leva o motivo (cifrado; só a re-cifra regrava) e quem liberou.
class DispensationItem < ApplicationRecord
  encrypts :quota_override_reason

  belongs_to :dispensation, inverse_of: :items
  belongs_to :prescription_item, optional: true
  belongs_to :external_prescription_item, optional: true
  belongs_to :stock_lot
  belongs_to :override_by_user, class_name: "User", optional: true
  has_many :movements, class_name: "StockMovement", inverse_of: :dispensation_item

  def inspect = "#<DispensationItem id=#{id}>"
  def to_s = inspect
  def pretty_print(pp) = pp.text(inspect)
  def as_json(*) = { "id" => id }
end
