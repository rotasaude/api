# Remessa APAC da rede própria (módulo 26b; Task 12; contrato §7; Q10, Q23,
# Q36; papel `municipal_admin` ou `billing_clerk` — Billing::Access.reader?,
# senão 403 missing_role; rota só do laudo: care_regulation_apac utilizável,
# senão 403 feature_disabled):
#   GET  /regulation/apac_exports?health_unit_id=&competence=
#     → { items: [<apac_export>] }, da competência mais nova e da versão mais
#       nova; filtros opcionais (health_unit_id uuid, competence AAAAMM; outro
#       valor → 422 invalid_request com o path). Sem o arquivo, sem trilha;
#   POST /regulation/apac_exports  { health_unit_id, competence }, com step-up
#     (401 mfa_required) → 201 <apac_export> + amount_cents (o valor SIGTAP da
#       remessa, fora da lista: não é gravado) + skipped ([{ authorization_id,
#       reason }]: as APAC deixadas fora do arquivo, Q46, sem dado pessoal);
#       422 invalid_request (path), not_own_provider (path health_unit_id),
#       nothing_to_export (com `skipped`); 409 settings_missing
#       (Regulation::GenerateApacExport);
#   GET  /regulation/apac_exports/:id/file
#     → o arquivo (application/octet-stream, APAC-<cnes>-<competência>-v<n>.txt,
#       sem cache); conteúdo que não bate com o sha256 gravado → 409
#       integrity_mismatch e nada sai. Trilha (CareRegulation::Trail.listed!)
#       dos pedidos cujas APAC estão no arquivo (o número lido do registro 14).
# <apac_export> = { id, competence, health_unit: { id, name }, apacs, sha256,
# layout_version, version, generated_at, generated_by: { name } }.
# Na URL só ids, unidade e competência; o conteúdo nunca em log.
module CareRegulation
  class ApacExportsController < BaseController
    CREATE_KEYS = %w[health_unit_id competence].freeze
    COMPETENCE = Regulation::GenerateApacExport::COMPETENCE
    BODY_KIND = "14".freeze
    NUMBER = (8...21) # apa_num, posições 9–21 do registro 14

    before_action :require_care_regulation_apac!
    before_action { forbid unless Billing::Access.reader?(Current.user) }
    before_action :require_step_up!, only: :create

    def index
      return unless query_only!("health_unit_id", "competence")

      scope = ApacExport.all
      unit_id = request.query_parameters["health_unit_id"]
      if unit_id
        return render(json: { error: "invalid_request", path: "health_unit_id" }, status: :unprocessable_entity) unless uuid?(unit_id)

        scope = scope.where(health_unit_id: unit_id)
      end
      competence = request.query_parameters["competence"]
      if competence
        return render(json: { error: "invalid_request", path: "competence" }, status: :unprocessable_entity) unless
          competence.is_a?(String) && competence.match?(COMPETENCE)

        scope = scope.where(competence: competence)
      end
      exports = scope.select(ApacExport.column_names - %w[file]).preload(:health_unit, generated_by_user: :professional)
                     .order(competence: :desc, version: :desc, id: :desc).to_a
      render json: { items: exports.map { |export| item(export) } }
    end

    def create
      return unless query_only!

      unknown = (body.keys - CREATE_KEYS).first
      return render(json: { error: "invalid_request", path: unknown.to_s[0, KEY_PATH_MAX] }, status: :unprocessable_entity) if unknown

      unit_id = body_param("health_unit_id")
      unit = uuid?(unit_id) ? HealthUnit.find_by(id: unit_id) : nil
      return render(json: { error: "invalid_request", path: "health_unit_id" }, status: :unprocessable_entity) unless unit

      result = Regulation::GenerateApacExport.call(health_unit: unit, competence: body_param("competence"), by: Current.user)
      return render_failure(result) if result.failure?

      export = ApacExport.preload(:health_unit, generated_by_user: :professional).find(result.payload.fetch(:export).id)
      render json: item(export).merge(amount_cents: result.payload.fetch(:amount_cents), skipped: result.payload.fetch(:skipped)),
             status: :created
    end

    def file
      return unless query_only!

      export = uuid?(params[:id]) ? ApacExport.includes(:health_unit).find_by(id: params[:id]) : nil
      return not_found unless export

      bytes = export.bytes
      # Decifrado ≠ sha256 gravado → nada sai (nem conteúdo, nem trilha).
      return render(json: { error: "integrity_mismatch" }, status: :conflict) unless Digest::SHA256.hexdigest(bytes) == export.sha256

      ids = request_ids(bytes)
      Trail.listed!(user: Current.user, regulation_request_ids: ids) if ids.any?
      response.headers["Cache-Control"] = "no-store"
      send_data bytes, type: "application/octet-stream", disposition: "attachment",
                       filename: "APAC-#{export.health_unit.cnes}-#{export.competence}-v#{export.version}.txt"
    end

    private

    def item(export)
      { id: export.id, competence: export.competence, health_unit: { id: export.health_unit.id, name: export.health_unit.name },
        apacs: export.apacs, sha256: export.sha256, layout_version: export.layout_version, version: export.version,
        generated_at: export.generated_at.utc.iso8601, generated_by: { name: export.generated_by_user&.professional&.professional_name } }
    end

    # Os pedidos das APAC do arquivo, pelo número do registro 14.
    def request_ids(bytes)
      numbers = bytes.split("\r\n").filter_map { |line| line[NUMBER] if line.start_with?(BODY_KIND) }
      RegulationAuthorization.where(number: numbers).distinct.pluck(:regulation_request_id)
    end
  end
end
