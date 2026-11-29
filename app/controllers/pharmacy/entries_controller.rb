# POST /pharmacy/receipts e POST /pharmacy/openings (contrato §3 e H12): entrada
# por nota ou doação (almoxarife do local) e inventário de abertura
# (almoxarife ou farmacêutico do local). 201 com o objeto da entrada, SEM
# envelope. Sem step-up: ele só existe no admin e nos ajustes.
#
# Ordem: o local (422 se não existir), o papel (403 sozinho, antes de validar
# qualquer coisa), local ativo (409 cedo, como os mínimos; o comando confere de
# novo sob trava) e então o comando, que junta todas as recusas em `problems`
# (inclusive `document`, `document.kind` e `items`). Todo 422 traz `problems`. O catálogo da plataforma é lido AQUI, fora da transação.
#
# Módulo 29 (Desvio 5): o local de vacina (rede de frio, sala) entra com o
# interruptor `vaccination` (o do domínio do local, conferido logo depois do
# local e antes do papel); na sala, o papel é o da equipe (Pharmacy::Access).
# A sala NÃO recebe nota nem doação (§7, Desvio 6: só chega por transferência
# da rede de frio): `receipts` num `vaccine_room` → 403 missing_role, antes do
# papel. O inventário inicial da sala é só do `room_lead` (traduzido para
# `stock_keeper`; a técnica, `pharmacy_assistant`, não passa).
#
# Módulo 27 insumos (Q9): a linha pode trazer `supply_catalog_item_id` (o
# material do catálogo da plataforma); o interruptor `pharmacy_supplies` é lido
# AQUI, fora da transação, e vai ao comando como `supplies:`.
module Pharmacy
  class EntriesController < BaseController
    RECEIPT_KINDS = %w[invoice donation].freeze

    skip_before_action :require_pharmacy!
    before_action :require_stock_feature!
    before_action :load_location

    def receipt
      return forbid if @location.vaccine_room?
      return forbid unless allowed?(%w[stock_keeper])
      return render_error(:location_inactive, :conflict) unless @location.active

      document = body_param("document")
      # `document.kind` fora de invoice/donation (inclusive opening) segue como
      # nil: o comando recusa junto com o resto (`problems`).
      record(document.is_a?(Hash) && RECEIPT_KINDS.include?(document["kind"]) ? document["kind"] : nil)
    end

    def opening
      return forbid unless allowed?(%w[stock_keeper pharmacist])
      return render_error(:location_inactive, :conflict) unless @location.active

      record("opening")
    end

    private

    def load_location
      id = body_param("location_id")
      @location = uuid?(id) ? StockLocation.find_by(id: id) : nil
      return render_refusal("location_id") unless @location

      stock_feature_for!(@location)
    end

    def allowed?(roles) = Access.allowed?(user: Current.user, location: @location, roles: roles)

    def record(kind)
      items = body_param("items")
      # Módulo 27b: o interruptor do envio é lido AQUI, fora da transação da cidade.
      required = ::Bnafar::Gate.required_for?(Current.city, @location)
      supplies = Supplies::Gate.usable?(Current.city)
      result = RecordEntry.call(location: @location, kind: kind, document: body_param("document"), items: items, by: Current.user,
                                catalog: catalog_for(items), bnafar_required: required, supplies: supplies)
      return render_failure(result) if result.failure?

      entry = result.payload.fetch(:entry)
      movements = result.payload.fetch(:movements)
      catalog = Json.catalog_for(movements.map(&:item_id))
      render json: Json.entry(entry, movements: movements, catalog: catalog), status: :created
    end

    # Itens dos catálogos das linhas, uma consulta por catálogo (só os ids que
    # parecem uuid e só as primeiras linhas: o resto o comando recusa por
    # tamanho): o medicamento e o material.
    def catalog_for(items)
      return {} unless items.is_a?(Array)

      ids = items.first(Catalog::MAX_ENTRY_ITEMS).flat_map do |row|
        row.is_a?(Hash) ? row.values_at("catalog_item_id", "supply_catalog_item_id").select { |id| uuid?(id) } : []
      end
      Json.catalog_for(ids)
    end
  end
end
