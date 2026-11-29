# GET /pharmacy/locations/:id/pharmacists (módulo 27; Q10; plano do api, Task
# 11): quem pode liberar a exceção de cota no local — os usuários com o papel
# `pharmacist` VÁLIDO no local (Membership ativa e vínculo ativo,
# Pharmacy::Access), `{ items: [ { user_id, name } ], next_before: null }` em
# ordem de nome (o do perfil profissional), sem e-mail nem CPF. Só quem
# dispensa no local `unit` ativo; senão 403 missing_role. Local inexistente →
# 404.
module Pharmacy
  class LocationPharmacistsController < BaseController
    def index
      location = uuid?(params[:id]) ? StockLocation.find_by(id: params[:id]) : nil
      return not_found unless location
      return forbid unless dispenser_at?(location)

      candidates = User.where(id: StockLocationStaff.active.where(stock_location_id: location.id, role: "pharmacist").select(:user_id))
                       .includes(:professional).to_a
      items = candidates.select { |user| Access.allowed?(user: user, location: location, roles: %w[pharmacist]) }
                        .map { |user| { user_id: user.id, name: user.professional&.professional_name } }
                        .sort_by { |row| [ row[:name].to_s, row[:user_id] ] }
      render json: { items: items, next_before: nil }
    end
  end
end
