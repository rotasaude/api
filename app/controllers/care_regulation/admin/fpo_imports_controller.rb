# Importação conferida da FPO (módulo 26b; contrato §4; Q2, Q10; Valor 11), no
# molde do saldo inicial do 27b. Só municipal_admin; rota só do laudo
# (care_regulation_apac utilizável, senão 403 feature_disabled).
#
#   GET  /regulation/admin/fpo_imports/template.csv   o cabeçalho da planilha
#   POST /regulation/admin/fpo_imports                { file_base64 } → 201 <import>
#   GET  /regulation/admin/fpo_imports/:id            <import>
#   POST /regulation/admin/fpo_imports/:id/apply      { expected_version } com step-up
#   POST /regulation/admin/fpo_imports/:id/discard    { expected_version }
#
# O arquivo chega em base64 num corpo JSON; acima de 5 MB decodificados (ou o
# corpo maior que o base64 disso) → 413 file_too_large; base64 inválido,
# ausente ou planilha recusada → 422 invalid_file (`path` `file_base64`).
# Nenhuma resposta traz o arquivo nem o hash dele.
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

      def apply = act(Regulation::ApplyFpoImport)
      def discard = act(Regulation::DiscardFpoImport)

      private

      def load_import
        @import = uuid?(params[:id]) ? FpoImport.find_by(id: params[:id]) : nil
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
