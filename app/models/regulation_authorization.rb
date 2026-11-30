# Autorização de um pedido de regulação numa oferta (ADR 0044; contrato §13 G1):
# uma linha por autorização. A cota usada da oferta é a contagem das não
# liberadas; cancelar antes do atendimento libera (released_at e
# release_reason, uma vez); falta e atendimento não liberam. Nunca é apagada
# (trigger). O motivo de pular a fila é cifrado e não sai em inspect, to_s,
# pretty_print nem as_json.
#
# Módulo 26b (contrato §4; Q8, Q9, Q17; pré-voo B2): por laudo, a autorização
# ganha número (13 dígitos, só `issued`), estágio, validade, financiamento, o
# retrato da reserva inicial (`fpo_line_id` e `reserved_cents`, fixos desde o
# INSERT: a reserva viva mora em fpo_reservations), o autorizador e o motivo
# de passar do teto (cifrado, fora de inspect e as_json como o de pular).
class RegulationAuthorization < ApplicationRecord
  encrypts :skip_reason, :ceiling_override_reason

  belongs_to :regulation_request, inverse_of: :authorizations
  belongs_to :care_offer
  belongs_to :authorized_by_user, class_name: "User"
  belongs_to :fpo_line, optional: true
  belongs_to :authorizer_professional, class_name: "Professional", optional: true
  has_many :fpo_reservations, dependent: :restrict_with_error

  scope :unreleased, -> { where(released_at: nil) }

  def inspect = "#<RegulationAuthorization id=#{id} regulation_request_id=#{regulation_request_id} care_offer_id=#{care_offer_id}>"
  def to_s = inspect
  def pretty_print(pp) = pp.text(inspect)
  def as_json(*) = { "id" => id, "regulation_request_id" => regulation_request_id, "care_offer_id" => care_offer_id }
end
