# GET/POST /pharmacy/admin/device_models, PATCH /pharmacy/admin/device_models/:id
# (módulo 27; contrato §5; D13, Q12): os modelos de aparelho do comodato, todos
# (ativos e inativos), por nome. Só o municipal_admin; escrita com step-up.
# POST `{ name, kind, supplier, compatible_supply_catalog_item_id, active }`;
# PATCH as mesmas chaves (só as enviadas mudam) e `expected_version` (409
# device_model_changed). Devolve o <device_model> sem envelope; a lista em `{
# items, next_before: null }`. Exige `pharmacy_supplies` utilizável.
module Pharmacy
  module Admin
    class DeviceModelsController < BaseController
      before_action { forbid unless admin? }
      before_action :require_supplies!
      before_action :require_step_up!, only: %i[create update]

      def index
        render json: { items: rendered(DeviceModel.order(:name, :id).to_a), next_before: nil }
      end

      def create
        result = DeviceModels::Save.call(attrs: body, by: Current.user)
        return render_failure(result) if result.failure?

        render json: rendered([ result.payload.fetch(:model) ]).first, status: :created
      end

      def update
        model = uuid?(params[:id]) ? DeviceModel.find_by(id: params[:id]) : nil
        return not_found unless model

        result = DeviceModels::Save.call(model: model, attrs: body.except("expected_version"), expected_version: body_param("expected_version"),
                                         by: Current.user)
        return render_failure(result) if result.failure?

        render json: rendered([ result.payload.fetch(:model) ]).first
      end

      private

      # As tiras compatíveis numa consulta à plataforma, fora da transação.
      def rendered(models)
        catalog = DeviceLoans::Json.catalog_for(models)
        models.map { |model| DeviceLoans::Json.model(model, catalog: catalog) }
      end
    end
  end
end
