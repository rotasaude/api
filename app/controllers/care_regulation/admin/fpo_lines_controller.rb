# GET/POST /regulation/admin/fpo_lines e PATCH …/:id (módulo 26b; contrato §4;
# Q9, Q10, Q13; Valor 11): o espelho da FPO, linha a linha. GET também ao
# care_regulator (Q13); POST e PATCH só municipal_admin, com step-up. Rota só
# do laudo: pede care_regulation_apac utilizável (403 feature_disabled).
#
# Lista no envelope `{ items, next_before }`, na ordem competência, código, id;
# filtros `competence` (AAAAMM) e `care_provider_id`, `limit` (padrão 50,
# máximo 100) e `before` (cursor opaco devolvido em `next_before`). Recusas de
# campo: 422 invalid_request com `path` (Regulation::SaveFpoLine).
module CareRegulation
  module Admin
    class FpoLinesController < BaseController
      LIST_PARAMS = %w[competence care_provider_id before limit].freeze
      CURSOR_MAX = 256

      before_action :require_care_regulation_apac!
      before_action(only: :index) { forbid unless admin? || regulator? }
      before_action(except: :index) { forbid unless admin? }
      before_action :require_step_up!, only: %i[create update]

      def index
        return unless query_only!(*LIST_PARAMS)

        limit = page_limit or return
        scope = filtered(FpoLine.all) or return
        if params.key?(:before)
          cursor = decode_cursor(params[:before]) or return render_error("invalid_cursor")
          scope = scope.where("(fpo_lines.competence, fpo_lines.code, fpo_lines.id) > (?, ?, ?)", *cursor)
        end
        rows = scope.includes(:care_provider).order(:competence, :code, :id).limit(limit + 1).to_a
        page = rows.first(limit)
        render json: { items: Regulation::ApacJson.fpo_lines(page),
                       next_before: rows.size > limit ? encode_cursor(page.last) : nil }
      end

      def create
        result = Regulation::SaveFpoLine.call(attrs: body, by: Current.user)
        return render_failure(result) if result.failure?

        render json: Regulation::ApacJson.fpo_lines([ result.payload.fetch(:line) ]).first, status: :created
      end

      def update
        line = uuid?(params[:id]) && FpoLine.find_by(id: params[:id])
        return not_found unless line

        result = Regulation::SaveFpoLine.call(attrs: body.except("expected_version"), by: Current.user, line: line,
                                              expected_version: body_param("expected_version"))
        return render_failure(result) if result.failure?

        render json: Regulation::ApacJson.fpo_lines([ result.payload.fetch(:line) ]).first
      end

      private

      # Devolve nil depois de responder 422.
      def filtered(scope)
        competence = params[:competence]
        if competence.present?
          return invalid("competence") unless Regulation::FpoRules.competence?(competence)

          scope = scope.where(competence: competence)
        end
        provider_id = params[:care_provider_id]
        return scope if provider_id.blank?
        return invalid("care_provider_id") unless uuid?(provider_id)

        scope.where(care_provider_id: provider_id)
      end

      def invalid(path)
        render json: { error: "invalid_request", path: path }, status: :unprocessable_entity
        nil
      end

      def encode_cursor(line) = Base64.urlsafe_encode64(JSON.generate([ line.competence, line.code, line.id ]), padding: false)

      # -> [competence, code, id] | nil
      def decode_cursor(raw)
        return nil unless raw.is_a?(String) && raw.length.between?(1, CURSOR_MAX)

        tuple = JSON.parse(Base64.urlsafe_decode64(raw))
        return nil unless tuple.is_a?(Array) && tuple.size == 3 && Regulation::FpoRules.competence?(tuple[0]) &&
                          tuple[1].is_a?(String) && tuple[1].match?(Regulation::FpoRules::DIGITS) && uuid?(tuple[2])

        tuple
      rescue ArgumentError, JSON::ParserError
        nil
      end
    end
  end
end
