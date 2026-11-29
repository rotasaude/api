# Cria ou altera um modelo de aparelho do comodato (módulo 27; contrato §5;
# D13, Q12). `attrs`: `{ name, kind, supplier, compatible_supply_catalog_item_id,
# active }`; na alteração, só as chaves enviadas mudam e `expected_version` é
# obrigatório (409 `device_model_changed` se outra pessoa gravou antes). O
# nome (3 a 120, sem espaço nas pontas) é único sem caixa: o índice
# idx_device_models_name, no savepoint, vira 422 `device_model_name_taken`
# path `name`. A tira compatível é um material ATIVO do grupo `glucose_strip`
# do catálogo da plataforma, lido AQUI, antes da transação da cidade. Todas
# as recusas de forma voltam de uma vez (`error`/`path` da primeira e
# `problems`). Evento `pharmacy.settings_changed` (subject `device_models`),
# só ids.
module DeviceModels
  module Save
    KEYS = %w[name kind supplier compatible_supply_catalog_item_id active].freeze
    UUID = DeviceLoans::Input::UUID
    NAME = (3..120)
    SUPPLIER_MAX = 120
    STRIP_GROUP = "glucose_strip".freeze

    module_function

    # -> Result.ok(model:) | fail(<primeiro erro>, details: { path:, problems: }) | fail(:device_model_changed)
    def call(attrs:, by:, model: nil, expected_version: nil)
      return refuse([ problem("expected_version", :expected_version_required) ]) if model && !expected_version.is_a?(Integer)

      values, problems = validate(merged(model, attrs), model)
      return refuse(problems) if problems.any?

      DeviceModel.transaction(requires_new: true) do
        saved = model ? update!(model, values, expected_version) : DeviceModel.create!(values)
        next Result.fail(:device_model_changed) unless saved

        DomainEvents.publish("pharmacy.settings_changed", subject: "device_models", device_model_id: saved.id, user_id: by.id)
        Result.ok(model: saved)
      end
    rescue ActiveRecord::RecordNotUnique => e
      raise unless e.message.include?("idx_device_models_name")

      refuse([ problem("name", :device_model_name_taken) ])
    end

    # O modelo atual com as chaves enviadas por cima; no cadastro, `active` vale true sem a chave.
    def merged(model, attrs)
      attrs = attrs.is_a?(Hash) ? attrs.to_h.transform_keys(&:to_s).slice(*KEYS) : {}
      base = model ? KEYS.index_with { |key| model.public_send(key) } : { "active" => true }
      base.merge(attrs)
    end

    # A tira já gravada não é conferida de novo (o material pode ter saído do
    # catálogo depois): só a que muda.
    def validate(attrs, model)
      problems = []
      name = attrs["name"].is_a?(String) ? attrs["name"].strip : nil
      problems << problem("name", :invalid_request) unless name && NAME.cover?(name.length)
      problems << problem("kind", :invalid_request) unless DeviceModel::KINDS.include?(attrs["kind"])
      supplier = attrs["supplier"].is_a?(String) ? attrs["supplier"].strip.presence : attrs["supplier"]
      problems << problem("supplier", :invalid_request) unless supplier.nil? || (supplier.is_a?(String) && supplier.length <= SUPPLIER_MAX)
      compatible = attrs["compatible_supply_catalog_item_id"]
      kept = compatible.nil? || compatible == model&.compatible_supply_catalog_item_id
      problems << problem("compatible_supply_catalog_item_id", :invalid_request) unless kept || strip?(compatible)
      problems << problem("active", :invalid_request) unless [ true, false ].include?(attrs["active"])
      values = { name: name, kind: attrs["kind"], supplier: supplier, compatible_supply_catalog_item_id: compatible, active: attrs["active"] }
      [ values, problems ]
    end

    # Material ativo do grupo da tira, no banco da plataforma.
    def strip?(id)
      id.is_a?(String) && id.match?(UUID) && SupplyCatalogItem.exists?(id: id, status: "active", group: STRIP_GROUP)
    end

    # Travado e conferido; nil se outra pessoa gravou antes.
    def update!(model, values, expected_version)
      locked = DeviceModel.lock.find(model.id)
      return nil unless locked.version == expected_version

      locked.update!(values.merge(version: locked.version + 1))
      locked
    end

    def problem(path, error) = { path: path, error: error.to_s }

    def refuse(problems)
      first = problems.first
      Result.fail(first[:error].to_sym, details: { path: first[:path], problems: problems })
    end

    private_class_method :merged, :validate, :strip?, :update!, :problem, :refuse
  end
end
