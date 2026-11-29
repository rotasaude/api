# Importação dos pacientes atuais dos programas de insumos (módulo 27, Task
# 16; contrato §3; D14, Q12; rulings A13). REST na cidade, sessão do
# dashboard; no molde do saldo inicial do 27b (OpeningImportsController).
#
#   GET  /pharmacy/supply_enrollment_imports/template.csv      o cabeçalho D14
#   POST /pharmacy/supply_enrollment_imports                   { file_base64 } → 201 <import>
#   GET  /pharmacy/supply_enrollment_imports/:id?before=&limit=&status= <import> com as linhas
#   POST /pharmacy/supply_enrollment_imports/:id/apply         { expected_version } com step-up
#   POST /pharmacy/supply_enrollment_imports/:id/discard       { expected_version }
#
# Quem: só o `municipal_admin` (outro → 403 `missing_role`), com o `pharmacy`
# e o `supply_programs` utilizáveis (403 `feature_disabled` com a chave). Sem
# desfazer (Q12) e sem lista: a tela abre a importação que acabou de enviar.
#
# O arquivo chega em base64 num corpo JSON (filtrado do log). Acima de 2 MB
# decodificados (ou de 5.000 linhas) → 413 `file_too_large`, como no saldo
# inicial (FAILURE_STATUS). Nenhuma resposta traz o arquivo, o
# hash dele, o CPF, o CNS, o CID nem o perfil: a linha só tem o número, a
# situação e os códigos. Nenhum dado do paciente achado no banco (nem o id da
# inscrição), por isso sem trilha `person_viewed!` (Q30). As linhas paginam pela ordem da planilha
# (`before` é o cursor opaco de continuação, `next_before` na resposta).
module Pharmacy
  class SupplyEnrollmentImportsController < BaseController
    NO_NAME = "—".freeze
    # 4 × ⌈2 MB / 3⌉ de base64 e folga para o envelope JSON.
    MAX_BASE64_BYTES = ((SupplyEnrollmentImports::Reader::MAX_BYTES + 2) / 3) * 4
    MAX_BODY_BYTES = MAX_BASE64_BYTES + 1_024
    ROW_STATUSES = SupplyEnrollmentImportRow::STATUSES

    before_action :require_supply_programs!
    before_action { forbid unless performed? || admin? }
    before_action :load_import, only: %i[show apply discard]

    def template
      send_data "#{SupplyEnrollmentImports::Reader::HEADER.join(';')}\r\n", type: "text/csv; charset=utf-8", filename: "pacientes-programas.csv",
                                                                            disposition: "attachment"
    end

    def create
      return file_too_large if request.content_length.to_i > MAX_BODY_BYTES || request.raw_post.bytesize > MAX_BODY_BYTES

      raw = body_param("file_base64")
      return render_refusal("file_base64", "invalid_file") unless raw.is_a?(String) && raw.present?
      return file_too_large if raw.bytesize > MAX_BASE64_BYTES

      bytes = decode(raw) or return render_refusal("file_base64", "invalid_file")
      result = SupplyEnrollmentImports::Upload.call(bytes: bytes, by: Current.user, now: Time.current)
      return render_failure(result) if result.failure?

      @import = result.payload.fetch(:import)
      render_import(status: :created)
    end

    def show
      return unless query_only!(:before, :limit, :status)

      render_import
    end

    def apply
      require_step_up!
      return if performed?

      act(SupplyEnrollmentImports::Apply, now: Time.current)
    end

    def discard
      act(SupplyEnrollmentImports::Discard)
    end

    private

    def load_import
      @import = uuid?(params[:id]) ? SupplyEnrollmentImport.find_by(id: params[:id]) : nil
      not_found unless @import
    end

    def act(command, **extra)
      result = command.call(import: @import, expected_version: body_param("expected_version"), by: Current.user, **extra)
      return render_failure(result) if result.failure?

      @import = result.payload.fetch(:import)
      render_import
    end

    def file_too_large = render(json: { error: "file_too_large", path: "file_base64" }, status: :payload_too_large)

    def decode(raw)
      Base64.strict_decode64(raw)
    rescue ArgumentError
      nil
    end

    def summary(import)
      { id: import.id, status: import.status, version: import.version, rows_total: import.rows_total, rows_valid: import.rows_valid,
        created_at: import.created_at.iso8601, applied_at: import.applied_at&.iso8601,
        uploaded_by: { name: import.uploaded_by_user.professional&.professional_name || NO_NAME } }
    end

    # Q32: o relatório gravado é o retrato da conferência; `rows_applied` vem
    # das linhas `applied` em qualquer situação (um COUNT), para a importação
    # descartada depois da aplicação interrompida nunca mostrar "0 aplicadas".
    def report_of(import)
      applied = SupplyEnrollmentImportRow.where(supply_enrollment_import_id: import.id, status: "applied").count
      import.report.to_h.merge("rows_applied" => applied)
    end

    # <import>: o resumo, o relatório (contagens e códigos) e uma página das linhas.
    def render_import(status: :ok)
      limit = page_limit or return
      filter = params[:status]
      return render_refusal("status") if filter.present? && !ROW_STATUSES.include?(filter)

      cursor = params.key?(:before) ? Cursor.decode(params[:before]) : nil
      after = cursor&.size == 1 ? Integer(cursor.first, 10, exception: false) : nil
      return render_refusal("before", "invalid_cursor") if params.key?(:before) && after.nil?

      scope = SupplyEnrollmentImportRow.where(supply_enrollment_import_id: @import.id)
      scope = scope.where(status: filter) if filter.present?
      scope = scope.where("line > ?", after) if after
      rows = scope.order(:line).limit(limit + 1).to_a
      page = rows.first(limit)
      render status: status, json: summary(@import).merge(
        report: report_of(@import), rows: page.map { |row| row.slice(:line, :status, :error_codes) },
        next_before: rows.size > limit ? Cursor.encode([ page.last.line ]) : nil
      )
    end
  end
end
