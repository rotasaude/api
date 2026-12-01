# GET/PUT /regulation/admin/apac_settings (módulo 26b; contrato §4; Q13;
# Valor 11): o momento da autorização. Leitura: municipal_admin ou
# care_regulator (Q13: o regulador lê o momento); escrita só municipal_admin,
# com step-up e `expected_version`. Rota só do laudo: pede care_regulation_apac
# utilizável (403 feature_disabled).
module CareRegulation
  module Admin
    class ApacSettingsController < BaseController
      before_action :require_care_regulation_apac!
      before_action { forbid unless admin? || regulator? }
      before_action(only: :update) { forbid unless admin? }
      before_action :require_step_up!, only: :update

      def show = render(json: settings_json(RegulationApacSetting.current))

      def update
        result = Regulation::SaveApacSettings.call(attrs: body.except("expected_version"), expected_version: body["expected_version"],
                                                   by: Current.user)
        return render_failure(result) if result.failure?

        render json: settings_json(result.payload.fetch(:settings))
      end

      private

      def settings_json(setting) = { authorization_moment: setting.authorization_moment, version: setting.version }
    end
  end
end
