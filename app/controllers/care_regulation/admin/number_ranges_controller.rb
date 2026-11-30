# GET/POST /regulation/admin/number_ranges e PATCH …/:id (módulo 26b; contrato
# §4, Q8, Q10, Valor 11): as faixas de numeração da SES. Só municipal_admin;
# POST e PATCH com step-up; o PATCH só troca `active`. Rota só do laudo: pede
# care_regulation_apac utilizável (403 feature_disabled). Lista no envelope
# `{ items }`.
module CareRegulation
  module Admin
    class NumberRangesController < BaseController
      before_action :require_care_regulation_apac!
      before_action { forbid unless admin? }
      before_action :require_step_up!, only: %i[create update]

      def index
        ranges = AuthorizationNumberRange.order(:kind, :year, :fifth_digit, :first_number, :id)
        render json: { items: ranges.map { |range| Regulation::ApacJson.range(range) } }
      end

      def create
        result = Regulation::SaveNumberRange.call(attrs: body, by: Current.user)
        return render_failure(result) if result.failure?

        render json: Regulation::ApacJson.range(result.payload.fetch(:range)), status: :created
      end

      def update
        range = uuid?(params[:id]) && AuthorizationNumberRange.find_by(id: params[:id])
        return not_found unless range

        result = Regulation::SaveNumberRange.call(attrs: body, by: Current.user, range: range)
        return render_failure(result) if result.failure?

        render json: Regulation::ApacJson.range(result.payload.fetch(:range))
      end
    end
  end
end
