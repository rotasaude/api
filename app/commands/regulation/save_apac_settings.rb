# Grava os ajustes da regulação por laudo (módulo 26b; contrato §4; Q13;
# Valor 11): o momento da autorização (`before`: o número sai na autorização;
# `after`: a autorização fica em revisão). Concorrência otimista:
# `expected_version` (ausente → expected_version_required; diferente da gravada
# → apac_settings_changed). Sem mudança não sobe a versão. Sem evento de
# domínio (ApacCatalog::DOMAIN_EVENTS não tem um) e sem Platform.audit: quem
# trocou fica em updated_by_user_id.
module Regulation
  module SaveApacSettings
    KEYS = %w[authorization_moment].freeze

    module_function

    # attrs: corpo JSON sem expected_version (chaves texto). -> Result.ok(settings:) |
    # fail(:expected_version_required | :apac_settings_changed) | fail(:invalid_request, details: { path: })
    def call(attrs:, expected_version:, by:, now: Time.current)
      return Result.fail(:expected_version_required) if expected_version.nil?
      return refuse("expected_version") unless expected_version.is_a?(Integer)

      attrs = attrs.to_h.stringify_keys
      unknown = (attrs.keys - KEYS).first
      return refuse(unknown.to_s[0, 64]) if unknown

      moment = attrs["authorization_moment"]
      return refuse("authorization_moment") unless ApacCatalog::MOMENTS.include?(moment)

      RegulationApacSetting.transaction do
        setting = RegulationApacSetting.current
        setting.lock!
        next Result.fail(:apac_settings_changed) if setting.version != expected_version
        next Result.ok(settings: setting) if setting.authorization_moment == moment

        setting.update!(authorization_moment: moment, version: setting.version + 1, updated_at: now, updated_by_user_id: by.id)
        Result.ok(settings: setting)
      end
    end

    def refuse(path) = Result.fail(:invalid_request, details: { path: path })
    private_class_method :refuse
  end
end
