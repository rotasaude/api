# GET/PUT /pharmacy/admin/supply_quota_rules (módulo 27; contrato §4, D8, Q8):
# o conjunto de regras de cota de um programa. Só o municipal_admin; PUT com
# step-up. `{ program, version, rules: [ { id, position, group, kind, quantity,
# factor_field, period_days, cap, profile_match } ] }` (só as ativas, por
# `position`); PUT `{ program, expected_version, rules }` (sem o `id`, que é
# ignorado). Exige `pharmacy_supplies` utilizável.
module Pharmacy
  module Admin
    class SupplyQuotaRulesController < BaseController
      before_action { forbid unless admin? }
      before_action :require_supplies!
      before_action :require_step_up!, only: :update
      before_action :require_program!

      def show = render(json: payload)

      def update
        expected = body_param("expected_version")
        return render_refusal("expected_version", "expected_version_required") if expected.nil?

        result = SupplyPrograms::SaveRules.call(program: @program, rules: body_param("rules"), expected_version: expected, by: Current.user)
        return render_failure(result) if result.failure?

        render json: payload
      end

      private

      def require_supplies!
        return if Supplies::Gate.usable?(Current.city)

        render json: { error: "feature_disabled", feature: Supplies::Gate::KEY }, status: :forbidden
      end

      def require_program!
        @program = request.get? ? params[:program] : body_param("program")
        render_refusal("program") unless Supplies::Catalog::PROGRAMS.include?(@program)
      end

      # A versão é lida ANTES das regras: uma troca que comite entre as duas leituras
      # devolve regras mais novas que a versão, e o PUT com ela dá 409 (nunca
      # sobrescreve regra que o cliente não viu).
      def payload
        version = SupplyQuotaRuleSet.version_of(@program)
        rules = SupplyQuotaRule.active.where(program: @program).order(:position).map do |rule|
          { id: rule.id, position: rule.position, group: rule.group, kind: rule.kind, quantity: rule.quantity, factor_field: rule.factor_field,
            period_days: rule.period_days, cap: rule.cap, profile_match: rule.profile_match }
        end
        { program: @program, version: version, rules: rules }
      end
    end
  end
end
