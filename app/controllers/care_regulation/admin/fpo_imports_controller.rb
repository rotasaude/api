# Importação conferida da FPO (módulo 26b; contrato §4; Q2, Q10; Valor 11), no
# molde do saldo inicial do 27b. Só municipal_admin; rota só do laudo
# (care_regulation_apac utilizável, senão 403 feature_disabled).
#
#   GET  /regulation/admin/fpo_imports/template.csv   o cabeçalho da planilha
#   POST /regulation/admin/fpo_imports                { file_base64 } → 201 <import>
#   GET  /regulation/admin/fpo_imports/:id            <import>
#   GET  /regulation/admin/fpo_imports/:id/rows?before=&limit=
#        { rows, next_before } — as linhas conferidas pela ordem da planilha
#        (onda final 3), por cursor opaco (limit 1..100, padrão 50:
#        invalid_limit; before inválido: invalid_cursor)
#   POST /regulation/admin/fpo_imports/:id/apply      { expected_version } com step-up
#   POST /regulation/admin/fpo_imports/:id/discard    { expected_version }
#
# O arquivo chega em base64 num corpo JSON; acima de 5 MB decodificados (ou o
# corpo maior que o base64 disso) → 413 file_too_large; base64 inválido,
# ausente ou planilha recusada → 422 invalid_file (`path` `file_base64`).
# Nenhuma resposta traz o arquivo nem o hash dele; a importação (create, show,
# apply, discard) sai com o relatório resumido, sem as linhas (onda final 3).
module CareRegulation
  module Admin
    class FpoImportsController < BaseController
      MAX_BASE64_BYTES = ((OpeningImports::Reader::MAX_BYTES + 2) / 3) * 4
      MAX_BODY_BYTES = MAX_BASE64_BYTES + 1_024
      PATH = "file_base64".freeze

      before_action :require_care_regulation_apac!
      before_action { forbid unless admin? }
      before_action :require_step_up!, only: :apply
      before_action :load_import, only: %i[show apply discard]
      before_action :load_import_summary, only: :rows

      def template
        send_data "#{Regulation::FpoCsv::HEADER.join(';')}\r\n", type: "text/csv; charset=utf-8", filename: "fpo.csv",
                                                                 disposition: "attachment"
      end

      def create
        return file_too_large if request.content_length.to_i > MAX_BODY_BYTES || request.raw_post.bytesize > MAX_BODY_BYTES

        raw = body_param(PATH)
        return invalid_file unless raw.is_a?(String) && raw.present?
        return file_too_large if raw.bytesize > MAX_BASE64_BYTES

        bytes = decode(raw) or return invalid_file
        result = Regulation::UploadFpoImport.call(bytes: bytes, by: Current.user)
        return render_failure(result) if result.failure?

        render json: Regulation::ApacJson.fpo_import(result.payload.fetch(:import)), status: :created
      end

      def show
        render json: Regulation::ApacJson.fpo_import(@import)
      end

      # As linhas lidas no banco, só a página (jsonb_array_elements), sem
      # carregar a planilha inteira.
      def rows
        return unless query_only!("before", "limit")

        limit = page_limit
        return unless limit

        before = request.query_parameters["before"]
        after_line = before.present? ? Cursor.decode_line(before) : 0
        page = FpoImport.connection.select_values(FpoImport.sanitize_sql([ <<~SQL.squish, @import.id, after_line, limit + 1 ]))
          SELECT item FROM fpo_imports, jsonb_array_elements(fpo_imports.rows) AS item
           WHERE fpo_imports.id = ? AND (item ->> 'line')::int > ? ORDER BY (item ->> 'line')::int LIMIT ?
        SQL
        fetched = page.map { |raw| raw.is_a?(String) ? JSON.parse(raw) : raw }
        shown = fetched.first(limit)
        refused = Array(@import.report["refused_lines"]).to_set
        next_before = Cursor.encode_line(shown.last["line"]) if fetched.size > limit
        render json: { rows: shown.map { |row| Regulation::ApacJson.fpo_import_row(row, refused) }, next_before: next_before }
      rescue Cursor::Invalid
        render_error("invalid_cursor")
      end

      def apply = act(Regulation::ApplyFpoImport)
      def discard = act(Regulation::DiscardFpoImport)

      private

      def load_import
        @import = uuid?(params[:id]) ? FpoImport.find_by(id: params[:id]) : nil
        not_found unless @import
      end

      def load_import_summary
        @import = uuid?(params[:id]) ? FpoImport.select(:id, :report).find_by(id: params[:id]) : nil
        not_found unless @import
      end

      def act(command)
        result = command.call(import: @import, expected_version: body_param("expected_version"), by: Current.user)
        return render_failure(result) if result.failure?

        render json: Regulation::ApacJson.fpo_import(result.payload.fetch(:import))
      end

      def file_too_large = render(json: { error: "file_too_large", path: PATH }, status: :content_too_large)
      def invalid_file = render(json: { error: "invalid_file", path: PATH }, status: :unprocessable_entity)

      def decode(raw)
        Base64.strict_decode64(raw)
      rescue ArgumentError
        nil
      end
    end
  end
end
