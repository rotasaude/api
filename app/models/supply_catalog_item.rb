# Um material do catálogo da plataforma (módulo 27): um por código CATMAT,
# estável, nunca apagado. `group` é o grupo de programa (Supplies::Groups);
# `unit_review` = a unidade de fornecimento do PDM não foi inequívoca.
class SupplyCatalogItem < PlatformRecord
  STATUSES = %w[active removed].freeze

  belongs_to :first_release, class_name: "SupplyCatalogRelease"
  belongs_to :last_release, class_name: "SupplyCatalogRelease"

  scope :searchable, -> { where(status: "active", hidden: false) }
end
