# Retirada de insumos pela inscrição (módulo 27; contrato §4; D10, Q10; plano
# do api, Task 11).
#
# POST /pharmacy/supply_dispensations — `{ location_id, enrollment_id, items:
# [ { supply_catalog_item_id, lot_id, quantity } ], collector?: { name,
# document }, override?: { reason, pharmacist_user_id?, code? } }`, só no corpo
# JSON (chave na query → 422). Exige `pharmacy_supplies` e, Q31 (I5), também
# `supply_programs` utilizáveis (403 feature_disabled com a chave, nessa
# ordem, antes do teto do código: a retirada pela inscrição é o programa). `pharmacist` ou `pharmacy_assistant` do local
# `unit` ativo; senão 403 missing_role. O papel gravado é `pharmacist` quando o
# usuário tem os dois no local. Inscrição inexistente → 404 not_found; id
# malformado → 422 `enrollment_id`. 201 com o <dispensation> (`prescription:
# null`, `supply_enrollment`, `collector: { name } | null`), sem envelope. A
# exceção do auxiliar: 403 override_requires_pharmacist ou 422
# override_code_invalid (com `path`; Q24: nunca 401), sozinhas. O código TOTP
# do farmacêutico, como nas rotas de MFA e login, vale 10 tentativas em 3
# minutos (429 too_many_requests): por usuário E por farmacêutico alvo (dois
# auxiliares não dividem os chutes). Só a requisição com `override.code` conta.
# Q24: a chave dos dois baldes leva a cidade; o `pharmacist_user_id` que não é
# uuid cai no balde do próprio usuário na cidade (nunca num balde único da
# plataforma). Cada override_code_invalid grava a auditoria de plataforma
# `supply_dispensation.override_rejected` só com ids (a cidade, quem tentou, o
# farmacêutico alvo quando uuid, a inscrição e o local; nunca o código), AQUI,
# depois da recusa: fora da transação que o comando desfaz. O catálogo dos
# materiais e o `procedure_billing` são lidos AQUI, fora da transação. Sem
# trilha nova: a lista das inscrições (GET /pharmacy/supply_enrollments) já
# deixou.
module Pharmacy
  class SupplyDispensationsController < BaseController
    PRELOAD = Json::DISPENSATION_PRELOAD

    OVERRIDE_CODE_LIMIT = { to: 10, within: 3.minutes, only: :create, store: RateLimitStore, if: :override_code?,
                            with: -> { render json: { error: "too_many_requests" }, status: :too_many_requests } }.freeze

    before_action :require_supplies!
    before_action :require_supply_programs!
    rate_limit name: "pharmacy_supply_override_code_user", by: -> { override_user_key }, **OVERRIDE_CODE_LIMIT
    rate_limit name: "pharmacy_supply_override_code_pharmacist", by: -> { override_pharmacist_key }, **OVERRIDE_CODE_LIMIT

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
      if result.failure?
        override_rejected!(enrollment, location) if result.reason == :override_code_invalid
        return render_failure(result)
      end

      saved = Dispensation.includes(*PRELOAD).find(result.payload.fetch(:dispensation).id)
      render json: Json.dispensation(saved, catalog: catalog, patient: Patient.find(saved.patient_id)), status: :created
    end

    private

    # O corpo traz um código de exceção (o que o teto do TOTP conta).
    def override_code?
      override = body_param("override")
      override.is_a?(Hash) && !override["code"].nil?
    end

    # Os baldes do teto, na cidade (Q24): o usuário (ou o IP) e o farmacêutico
    # alvo; o alvo que não é uuid vai no balde do usuário.
    def override_user_key = "#{Current.city.id}:#{Current.user&.id || request.remote_ip}"

    def override_pharmacist_key
      id = override_pharmacist_id
      id ? "#{Current.city.id}:#{id}" : "#{override_user_key}:invalid"
    end

    def override_pharmacist_id
      override = body_param("override")
      id = override.is_a?(Hash) ? override["pharmacist_user_id"] : nil
      uuid?(id) ? id : nil
    end

    # Q24: o código errado registrado, só com ids e fora da transação desfeita.
    def override_rejected!(enrollment, location)
      Platform.audit("supply_dispensation.override_rejected",
                     city_id: Current.city.id, user_id: Current.user.id, pharmacist_user_id: override_pharmacist_id,
                     enrollment_id: enrollment.id, location_id: location.id)
    end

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
