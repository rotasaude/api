# Retirada de insumos pela inscrição (módulo 27; contrato §4; D10, Q10; plano
# do api, Task 11).
#
# POST /pharmacy/supply_dispensations — `{ location_id, enrollment_id, items:
# [ { supply_catalog_item_id, lot_id, quantity } ], collector?: { name,
# document }, override?: { reason, pharmacist_user_id?, code? } }`, só no corpo
# JSON (chave na query → 422). Exige `pharmacy_supplies` utilizável (403
# feature_disabled com a chave). `pharmacist` ou `pharmacy_assistant` do local
# `unit` ativo; senão 403 missing_role. O papel gravado é `pharmacist` quando o
# usuário tem os dois no local. Inscrição inexistente → 404 not_found; id
# malformado → 422 `enrollment_id`. 201 com o <dispensation> (`prescription:
# null`, `supply_enrollment`, `collector: { name } | null`), sem envelope. A
# exceção do auxiliar: 403 override_requires_pharmacist ou 401
# override_code_invalid (com `path`), sozinhas. O catálogo dos materiais e o
# `procedure_billing` são lidos AQUI, fora da transação. Sem trilha nova: a
# lista das inscrições (GET /pharmacy/supply_enrollments) já deixou.
module Pharmacy
  class SupplyDispensationsController < BaseController
    PRELOAD = Json::DISPENSATION_PRELOAD

    before_action :require_supplies!

    def create
      location = body_location_or_refuse
      return unless location
      return forbid unless dispenser_at?(location)
      return unless query_only!

      raw = body_param("enrollment_id")
      return render_refusal("enrollment_id") unless uuid?(raw)

      enrollment = SupplyEnrollment.find_by(id: raw)
      return not_found unless enrollment

      items = body_param("items")
      catalog = catalog_for(items)
      result = DispenseSupplies.call(location: location, enrollment: enrollment, items: items, collector: body_param("collector"),
                                     override: body_param("override"), by: Current.user, role: role_at(location), catalog: catalog,
                                     billing: Billing::Gate.enabled?(Current.city), now: Time.current)
      return render_failure(result) if result.failure?

      saved = Dispensation.includes(*PRELOAD).find(result.payload.fetch(:dispensation).id)
      render json: Json.dispensation(saved, catalog: catalog, patient: Patient.find(saved.patient_id)), status: :created
    end

    private

    def require_supplies!
      return if performed? || Supplies::Gate.usable?(Current.city)

      render json: { error: "feature_disabled", feature: Supplies::Gate::KEY }, status: :forbidden
    end

    # O papel que vale na gravação: o farmacêutico, se o usuário também é um.
    def role_at(location)
      Access.allowed?(user: Current.user, location: location, roles: %w[pharmacist]) ? "pharmacist" : "pharmacy_assistant"
    end

    # Os materiais do corpo (só ids uuid, só as primeiras linhas: o resto o
    # comando recusa por tamanho), numa consulta ao catálogo da plataforma.
    def catalog_for(items)
      ids = Array(items).first(Supplies::Catalog::MAX_ITEMS)
                        .filter_map { |row| row["supply_catalog_item_id"] if row.is_a?(Hash) && uuid?(row["supply_catalog_item_id"]) }
      ids.empty? ? {} : SupplyCatalogItem.where(id: ids.uniq).index_by(&:id)
    end
  end
end
