# Constantes do módulo 26b (regulação por laudo: APAC, OCI e AIH). Valor 3 do plano.
module Regulation
  module ApacCatalog
    KINDS = %w[bpa apac oci aih].freeze
    LAUDO_KINDS = %w[apac oci aih].freeze
    RANGE_KIND = { "apac" => "apac", "oci" => "apac", "aih" => "aih" }.freeze
    FIFTH_DIGITS = { "apac" => %w[2 7 6 9], "aih" => %w[1 5 8] }.freeze
    STAGES = %w[issued awaiting_review review_denied].freeze
    FINANCINGS = %w[mac faec credits other].freeze
    CEILING_FINANCINGS = %w[mac faec credits].freeze # other não reserva teto (Q9)
    FINANCING_DEFAULT = { "04" => "faec", "06" => "mac" }.freeze # outro código → "other" (Q9)
    # Fonte orçamentária da APAC de créditos (Q9; pré-voo A-n14): os códigos de
    # config/regulation/budget_sources.yml (01–04, o CHECK do banco repete).
    BUDGET_SOURCES = YAML.safe_load_file(Rails.root.join("config/regulation/budget_sources.yml"))
                         .fetch("sources").map { |row| row.fetch("code") }.freeze
    # Ordem = especificidade; valor = tamanho do código.
    FPO_LEVELS = { "procedure" => 10, "organization_form" => 6, "subgroup" => 4, "group" => 2 }.freeze
    CEILING_PROVIDER_KINDS = %w[own contracted consortium].freeze
    MOMENTS = %w[before after].freeze
    ROLES = %w[principal secondary].freeze
    PERFORMED_SOURCES = %w[performed_procedure manual].freeze
    CHARACTERS = %w[elective urgent].freeze
    CLINICAL_SUMMARY = (20..4000)
    FINDINGS_MAX = 4000
    PROCEDURE_QUANTITY = (1..999)
    MAX_PROCEDURES = 30
    OCI_MIN_SECONDARIES = 2
    ONCOLOGY_ALERT_DAYS = 25
    VALIDITY_EXTRA_MONTHS = { "apac" => 1, "oci" => 1 }.freeze
    AIH_AFTER_DISCHARGE_MONTHS = 3
    OFFER_MONTHS_AHEAD = 2
    OCI_OUTCOMES = %w[concluded not_concluded].freeze
    # Q24: TP_COMPATIBILIDADE que conta como compatível — o 1; e também o 5 quando o
    # principal é do grupo 09 (OCI). Regulation::LaudoTargets.compatible_types escolhe.
    COMPATIBLE_TYPES = %w[1].freeze
    OCI_COMPATIBLE_TYPES = %w[1 5].freeze
    DOMAIN_EVENTS = %w[regulation_authorization.issued regulation_authorization.review_denied
                       fpo_reservation.created fpo_reservation.released fpo_reservation.moved
                       oci.closed apac_export.generated oci_queue_export.generated].freeze
  end
end
