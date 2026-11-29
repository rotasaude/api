# Constantes do módulo 27 (insumos na farmácia). Valores fixados pelo plano
# (Valor 2); as tasks seguintes leem daqui, nunca repetem.
module Supplies
  module Catalog
    CLASS_CODES = [ 6515, 6550 ].freeze
    SOURCE = "catmat_6515_6550".freeze
    GROUPS = %w[glucose_strip lancet insulin_syringe pen_needle ostomy_bag ostomy_accessory other].freeze
    PROGRAMS = %w[diabetes ostomy].freeze
    # A bolsa de estomia: o grupo que fatura (Billing::FromSupply), confere o
    # ponto de estomia (Pharmacy::DispenseSupplies) e não volta (RecordReturn).
    OSTOMY_BAG = "ostomy_bag".freeze
    PROGRAM_GROUPS = { "diabetes" => %w[glucose_strip lancet insulin_syringe pen_needle], "ostomy" => %w[ostomy_bag ostomy_accessory] }.freeze
    INSULIN_TYPES = %w[nph regular analog none].freeze
    STOMA_TYPES = %w[colostomy ileostomy urostomy other].freeze
    PER_DAY = (0..10)
    VALIDITY_MONTHS = (3..12)
    EXTERNAL_MAX_MONTHS = 3
    INACTIVE_AFTER_DAYS = 180
    PERIOD_DAYS = 30
    PERIOD_RANGE = (1..365)
    QUOTA_QUANTITY = (1..9_999)
    MAX_RULES = 100
    MAX_ITEMS = 20
    ENROLLER_CBO_PREFIXES = %w[225 2235].freeze
    REPORT_COUNCILS = %w[CRM COREN].freeze
    COLLECTOR_NAME = (3..120)
    COLLECTOR_DOCUMENT = %r{\A[0-9A-Za-z./-]{4,30}\z}
    SERIAL = %r{\A[0-9A-Za-z./-]{1,40}\z}
    POLICE_REPORT = %r{\A[0-9A-Za-z./-]{1,40}\z}
    DEVICE_KINDS = %w[glucometer cgm_reader].freeze
    LOAN_STATUSES = %w[active returned replaced lost].freeze
    ENROLLMENT_STATUSES = %w[active inactive closed].freeze
    ORIGINS = %w[consultation external_report import].freeze
    EVENT_KINDS = %w[opened renewed closed inactivated].freeze
    # Os seis do contrato §9 (a dispensação reaproveita dispensation.recorded/returned).
    DOMAIN_EVENTS = %w[supply_enrollment.opened supply_enrollment.renewed supply_enrollment.closed supply_enrollment.inactivated
                       device_loan.changed supply_enrollment_import.applied].freeze
  end
end
