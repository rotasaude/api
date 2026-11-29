# Módulo 27 (insumos na farmácia): cidade com a farmácia e o interruptor
# `pharmacy_supplies` ligados, material do catálogo da plataforma
# (SupplyCatalogItem) e lote de insumo com saldo. Os helpers das tasks
# seguintes entram neste arquivo.
module SuppliesHelpers
  SUPPLY_DESCRIPTIONS = {
    "glucose_strip" => [ "TIRA REAGENTE", "TIRA REAGENTE, TIPO GLICEMIA CAPILAR" ],
    "lancet" => [ "LANCETA", "LANCETA, USO PARA PUNÇÃO DIGITAL, DESCARTÁVEL" ],
    "insulin_syringe" => [ "SERINGA", "SERINGA, 1 ML, AGULHA ACOPLADA, PARA INSULINA" ],
    "pen_needle" => [ "AGULHA", "AGULHA, PARA CANETA APLICADORA DE INSULINA, 4 MM" ],
    "ostomy_bag" => [ "BOLSA", "BOLSA DE COLOSTOMIA, DRENÁVEL, RECORTÁVEL" ],
    "ostomy_accessory" => [ "PROTETOR CUTÂNEO", "PROTETOR CUTÂNEO, PASTA, PARA ESTOMIA" ],
    "other" => [ "GAZE", "GAZE, TIPO HIDRÓFILA, 7,5 X 7,5 CM" ]
  }.freeze

  def supplies_city!
    city = pharmacy_city!
    Platform::Features.set!(city: city, key: Supplies::Gate::KEY, enabled: true, maintainer: ledi_maintainer!)
    CityCatalog.reset_cache!
    city
  end

  # Material ativo do catálogo da plataforma, direto na linha (sem a
  # importação do CATMAT). Sem `catmat_code`, o próximo livre a partir de 470001.
  def supply_item!(group:, catmat_code: nil, sigtap_code: nil, supply_unit: "unidade")
    release = SupplyCatalogRelease.find_by(status: "active") ||
              SupplyCatalogRelease.create!(imported_by: "rspec", imported_at: Time.current, status: "active", activated_at: Time.current)
    catmat_code ||= [ SupplyCatalogItem.maximum(:catmat_code).to_i, 470_000 ].max + 1
    pdm_name, description = SUPPLY_DESCRIPTIONS.fetch(group)
    SupplyCatalogItem.create!(catmat_code: catmat_code, class_code: 6515, pdm_name: pdm_name, description: description,
                              search_text: I18n.transliterate("#{pdm_name} #{description}").upcase.squish, group: group,
                              sigtap_code: sigtap_code, supply_unit: supply_unit, first_release: release, last_release: release)
  end

  # Lote de insumo com saldo no local, pelo caminho real (Pharmacy::RecordEntry
  # com `supplies: true`): uma nota com um lote novo do material (o lote
  # `supply` com o CATMAT e a unidade de fornecimento do material).
  def supply_lot!(location, item:, quantity: "100")
    lot_number = "S#{SecureRandom.hex(3).upcase}"
    result = Pharmacy::RecordEntry.call(
      location: location, kind: "invoice", document: { "number" => "NF-#{SecureRandom.hex(3)}", "supplier" => "Distribuidora de Teste" },
      items: [ { "supply_catalog_item_id" => item.id, "lot_number" => lot_number, "expires_on" => (Time.zone.today + 180).iso8601,
                 "quantity" => quantity.to_s } ],
      by: pharmacy_admin!, catalog: { item.id => item }, supplies: true
    )
    raise ArgumentError, "supply_lot!: #{result.reason} #{result.details.inspect}" if result.failure?

    StockLot.find_by!(supply_catalog_item_id: item.id, lot_number: lot_number)
  end

  # Task 7: perfis padrão de cada programa (contrato §3).
  SUPPLY_PROFILES = {
    "diabetes" => { "insulin_type" => "nph", "applications_per_day" => 2, "measurements_per_day" => 3 },
    "ostomy" => { "stoma_type" => "colostomy" }
  }.freeze
  SUPPLY_CIDS = { "diabetes" => "E11", "ostomy" => "Z933" }.freeze

  # Conjunto ativo de regras de cota do programa, direto na linha (sem o
  # SaveRules da Task 8): marca as ativas como trocadas e grava `rules` (lista
  # de atributos: group, kind, quantity, factor_field, period_days, cap,
  # profile_match) na versão seguinte, na ordem dada.
  def quota_rules!(program:, rules:)
    by = pharmacy_admin!
    active = SupplyQuotaRule.where(program: program, replaced_at: nil)
    version = SupplyQuotaRuleSet.version_of(program) + 1
    SupplyQuotaRuleSet.upsert({ program: program, version: version, updated_by_user_id: by.id }, unique_by: :program)
    active.find_each { |rule| rule.update!(replaced_at: Time.current, replaced_by_user: by) }
    rules.each_with_index.map do |attrs, index|
      SupplyQuotaRule.create!({ program: program, position: index + 1, version: version, created_by_user: by, period_days: 30 }
                                .merge(attrs.transform_keys(&:to_sym)))
    end
  end

  # Inscrição crua (sem Materialize/RecordExternal): `origin: import` por
  # padrão, CID e perfil do programa, válida por 6 meses, ativa agora.
  def supply_enrollment!(patient:, program:, quotas:, **over)
    SupplyEnrollment.create!({ patient: patient, program: program, quotas: quotas, cid10: SUPPLY_CIDS.fetch(program),
                               profile: SUPPLY_PROFILES.fetch(program), valid_until: Time.zone.today >> 6, status: "active",
                               origin: "import", activated_at: Time.current, opened_by_user: pharmacy_admin! }.merge(over))
  end

  # Task 14: modelo de aparelho da cidade, direto na linha (sem o
  # DeviceModels::Save). Sem `name`, um único por chamada.
  def device_model!(name: "Glicosímetro #{SecureRandom.hex(3)}", kind: "glucometer", compatible: nil, active: true, supplier: "Fornecedor X")
    DeviceModel.create!(name: name, kind: kind, supplier: supplier, compatible_supply_catalog_item_id: compatible&.id, active: active)
  end

  # Task 14: empréstimo ativo cru (sem o DeviceLoans::Lend), na unidade dada.
  def device_loan!(patient:, health_unit:, model: device_model!, serial: "SN-#{SecureRandom.hex(4).upcase}", at: Time.current)
    DeviceLoan.create!(device_model: model, serial_number: serial, patient: patient, health_unit: health_unit, term_accepted_at: at,
                       loaned_at: at, created_by_user: pharmacy_admin!)
  end

  # Ponto de estomia (nunca UBS) com o profissional responsável (Professional,
  # ou o usuário com vínculo profissional).
  def ostomy_unit!(responsible:)
    professional = responsible.is_a?(User) ? responsible.professional : responsible
    HealthUnit.create!(name: "Ponto de Estomia #{SecureRandom.hex(2)}", kind: "other", ostomy_service: true,
                       ostomy_responsible_professional: professional)
  end
end

RSpec.configure { |c| c.include SuppliesHelpers }
