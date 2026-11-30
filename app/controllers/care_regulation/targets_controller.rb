# GET /regulation/targets?type=&q=&limit= (contrato §13 G3; R2): busca de
# especialidade (CBO) ou procedimento SIGTAP regulável, para quem pede
# (health_professional) e para a regulação. Sem trilha: é catálogo.
# Módulo 26b (Valor 5, Q6; pré-voo B4): `kind` (bpa | apac | oci | aih) é chave
# a mais, sem query_only! (o parâmetro da busca segue `q`); fora disso → 422
# invalid_request path kind. Com `kind`, cada item traz `authorization_kind`;
# sem `kind`, a resposta é a do 26a. Kind por laudo exige o interruptor
# care_regulation_apac utilizável, senão []. GET /regulation/targets/compatible
# ?principal=&q=&limit= (Q28, Q33): os secundários compatíveis com o principal
# (Q24), na mesma forma, filtrados por `q` como a busca; `limit` 1..50, padrão
# 20, fora disso 422 invalid_request path limit; mesmo acesso; interruptor do
# laudo inutilizável → [].
module CareRegulation
  class TargetsController < BaseController
    ROLES = %w[health_professional care_regulator municipal_admin].freeze
    PROCEDURE_LIMIT = 20
    COMPATIBLE_LIMIT = 50 # Q33: na SIGTAP 202611 há OCI com 44 secundários

    before_action { forbid unless ROLES.any? { |role| Current.user.has_role?(role) } }

    def index
      type = params[:type]
      return render_failure(Result.fail(:invalid_request, details: { path: "type" })) unless Catalog::TYPES.include?(type)

      query = params[:q]
      return render_failure(Result.fail(:invalid_request, details: { path: "q" })) unless query.nil? || query.is_a?(String)
      return render_error("invalid_query") if type == "procedure" && query.to_s.strip.length < Targets::MIN_QUERY

      kind = params.key?(:kind) ? params[:kind] : nil
      return render_failure(Result.fail(:invalid_request, details: { path: "kind" })) unless
        kind.nil? || Regulation::ApacCatalog::KINDS.include?(kind)

      limit = target_limit(type)
      return unless limit

      found = laudo_blocked?(kind) ? [] : Targets.search(type: type, query: query, limit: limit, kind: kind || "bpa")
      render_targets(found, type, with_kind: !kind.nil?)
    end

    def compatible
      limit = compatible_limit
      return render_failure(Result.fail(:invalid_request, details: { path: "limit" })) unless limit

      query = params[:q]
      return render_failure(Result.fail(:invalid_request, details: { path: "q" })) unless query.nil? || query.is_a?(String)

      result = Targets.compatible(principal: params[:principal], limit: limit, query: query)
      return render_failure(result) if result.failure?

      found = Regulation::ApacGate.usable?(Current.city) ? result.payload.fetch(:targets) : []
      render_targets(found, "procedure", with_kind: false)
    end

    private

    # 1..COMPATIBLE_LIMIT; ausente = PROCEDURE_LIMIT; inválido → nil.
    def compatible_limit
      return PROCEDURE_LIMIT if params[:limit].nil? || params[:limit] == ""

      value = params[:limit].is_a?(String) ? Integer(params[:limit], 10, exception: false) : nil
      value if value&.between?(1, COMPATIBLE_LIMIT)
    end

    def laudo_blocked?(kind) = Regulation::ApacCatalog::LAUDO_KINDS.include?(kind) && !Regulation::ApacGate.usable?(Current.city)

    def render_targets(found, type, with_kind:)
      nurse_codes = NurseRequestableItem.where(target_type: type).pluck(:target_code).to_set
      render json: { targets: found.map { |target| entry(target, nurse_codes.include?(target.code), with_kind) } }
    end

    # Especialidade: 1..MAX_LIMIT e, sem `limit`, a lista inteira (cabe em
    # MAX_LIMIT; o targets_yaml_spec garante). Procedimento: 1..20 e, sem
    # `limit`, 20. Fora disso → 422 invalid_limit (nada é cortado em silêncio).
    def target_limit(type)
      max = type == "procedure" ? PROCEDURE_LIMIT : MAX_LIMIT
      return max if params[:limit].blank?

      value = Integer(params[:limit].to_s, 10, exception: false)
      return value if value&.between?(1, max)

      render_error("invalid_limit")
      nil
    end

    def entry(target, nurse_allowed, with_kind)
      item = { type: target.type, code: target.code, name: target.name, group: target.group, nurse_allowed: nurse_allowed }
      with_kind ? item.merge(authorization_kind: target.authorization_kind) : item
    end
  end
end
