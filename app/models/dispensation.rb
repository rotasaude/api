# Dispensação (ADR 0045): pela receita do 19c (clinical_document) ou pela
# externa, uma das duas; quem dispensou e com que papel; retenção e o número
# da notificação cifrado. Só a re-cifra regrava (trigger). Nada do paciente em
# inspect, to_s, pretty_print ou as_json.
# Módulo 27 insumos (contrato §4): a terceira origem é a inscrição num
# programa de insumos (uma das três); só nela, quem retira (nome e documento,
# cifrados, juntos).
class Dispensation < ApplicationRecord
  encrypts :notification_number, :collector_name, :collector_document

  belongs_to :stock_location
  belongs_to :patient
  belongs_to :clinical_document, optional: true
  belongs_to :external_prescription, optional: true
  belongs_to :supply_enrollment, optional: true, inverse_of: :dispensations
  belongs_to :dispensed_by_user, class_name: "User"
  has_many :items, class_name: "DispensationItem", inverse_of: :dispensation

  def inspect = "#<Dispensation id=#{id}>"
  def to_s = inspect
  def pretty_print(pp) = pp.text(inspect)
  def as_json(*) = { "id" => id }
end
