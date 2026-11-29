# Modelo de aparelho do comodato (módulo 27; contrato §5; D13): glicosímetro
# ou leitor de glicose, gravado pelo municipal_admin (DeviceModels::Save). O
# nome é único sem caixa; a tira compatível é um material do catálogo da
# plataforma (`compatible_supply_catalog_item_id`, sem FK). Nunca some; todo
# UPDATE sobe `version` em 1 (trigger).
class DeviceModel < ApplicationRecord
  KINDS = Supplies::Catalog::DEVICE_KINDS

  has_many :loans, class_name: "DeviceLoan", inverse_of: :device_model, dependent: :restrict_with_error

  scope :active, -> { where(active: true) }
end
