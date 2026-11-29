# Uma importação do CATMAT 6515/6550 (módulo 27; D1): contagens da diferença;
# uma ativa. Escrita só por Supplies::CatalogImport; transições por trigger.
class SupplyCatalogRelease < PlatformRecord
  STATUSES = %w[importing active superseded failed].freeze

  validates :status, inclusion: { in: STATUSES }
  validates :imported_by, :imported_at, presence: true

  scope :active, -> { where(status: "active") }

  def self.current = active.order(activated_at: :desc).first
end
