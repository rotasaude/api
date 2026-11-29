# GET /pharmacy/device_models (módulo 27; contrato §5; D13, Q12): os modelos de
# aparelho ATIVOS, por nome, para quem entrega (dispensador em algum local
# `unit` ativo; senão 403), `{ items, next_before: null }`, cada um com a tira
# compatível (<item> do insumo, ou null). Exige `pharmacy_supplies`
# utilizável (403 feature_disabled com a chave). Sem query.
module Pharmacy
  class DeviceModelsController < BaseController
    before_action :require_supplies!

    def index
      return forbid unless dispenser_anywhere?
      return unless query_only!

      models = DeviceModel.active.order(:name, :id).to_a
      catalog = DeviceLoans::Json.catalog_for(models)
      render json: { items: models.map { |model| DeviceLoans::Json.model(model, catalog: catalog) }, next_before: nil }
    end
  end
end
