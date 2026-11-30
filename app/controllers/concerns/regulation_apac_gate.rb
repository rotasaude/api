# Rotas da regulação por laudo (módulo 26b): interruptor desligado ou inutilizável
# → 403 feature_disabled. Vem depois de `require_care_regulation!` no controller.
module RegulationApacGate
  private

  def require_care_regulation_apac!
    return if Regulation::ApacGate.usable?(Current.city)

    render json: { error: "feature_disabled", feature: Regulation::ApacGate::KEY }, status: :forbidden
  end
end
