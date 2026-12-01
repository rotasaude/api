# GET /regulation/apac_options (módulo 26b; contrato Q14; pré-voo A-c16): as
# listas das telas do laudo e da autorização, lidas dos YAMLs de
# config/regulation — motivos de saída da OCI (oci_exit_reasons.yml), clínicas
# do laudo de AIH (sih_clinics.yml), programas FAEC (faec_programs.yml) e
# fontes orçamentárias (budget_sources.yml) — cada item `{ code, name }`.
# Papéis: health_professional (clínica da AIH na consulta), care_regulator,
# municipal_admin e billing_clerk. Sem dado de paciente: sem trilha.
module CareRegulation
  class ApacOptionsController < BaseController
    ROLES = %w[health_professional care_regulator municipal_admin billing_clerk].freeze
    SOURCES = { oci_exit_reasons: [ "oci_exit_reasons.yml", "reasons" ], aih_clinics: [ "sih_clinics.yml", "clinics" ],
                faec_programs: [ "faec_programs.yml", "programs" ], budget_sources: [ "budget_sources.yml", "sources" ] }.freeze

    before_action :require_care_regulation_apac!
    before_action { forbid unless ROLES.any? { |role| Current.user.has_role?(role) } }

    def show
      return unless query_only!

      render json: self.class.options
    end

    def self.options
      @options ||= SOURCES.transform_values do |(file, key)|
        YAML.safe_load_file(Rails.root.join("config/regulation", file)).fetch(key).map do |row|
          { code: row.fetch("code"), name: row.fetch("name") }
        end.freeze
      end.freeze
    end
  end
end
