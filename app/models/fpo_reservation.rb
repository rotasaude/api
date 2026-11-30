# Reserva de teto de uma autorização numa linha da FPO (módulo 26b; Q9; Valor
# 8). A viva não foi liberada nem movida; liberar (`released_at`) ou mover
# para outra competência (`moved_to_reservation_id`) acontece uma vez, e o
# resto nunca muda; nunca some (trigger).
class FpoReservation < ApplicationRecord
  belongs_to :fpo_line, inverse_of: :reservations
  belongs_to :regulation_authorization
  belongs_to :moved_to_reservation, class_name: "FpoReservation", optional: true

  scope :live, -> { where(released_at: nil, moved_to_reservation_id: nil) }
end
