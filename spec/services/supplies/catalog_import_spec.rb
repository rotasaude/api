require "rails_helper"

# Módulo 27 (insumos), Task 2: carga CATMAT 6515 e 6550 no catálogo de materiais
# da plataforma (supply_catalog_*, D1), separado do de medicamentos.
RSpec.describe Supplies::CatalogImport, type: :model do
  def import!(**opts)
    stub_supply_catmat!
    described_class.call(by: "rspec", client_for: ->(code) { Medications::Catmat::Client.new(class_code: code, sleeper: ->(_) {}) }, **opts)
  end

  it "as duas classes do fixture criam os itens com class_code, supply_unit e grupo" do
    result = import!
    expect(result.payload.slice(:added, :changed, :removed)).to eq(added: 7, changed: 0, removed: 0)
    expect(result.payload[:release]).to have_attributes(status: "active", source: "catmat_6515_6550", items_count: 7)
    expect(supply_item(460_001)).to have_attributes(class_code: 6550, group: "glucose_strip", pdm_code: 402, status: "active", hidden: false,
                                                    supply_unit: "unidade", unit_review: false)
    expect(supply_item(450_004)).to have_attributes(class_code: 6515, group: "insulin_syringe")
    expect(supply_item(450_005).group).to eq("pen_needle")
    expect(supply_item(460_002).group).to eq("lancet")
    expect(supply_item(450_001).group).to eq("other")
    expect(supply_item(460_001).search_text).to include("TIRA REAGENTE").and include("GLICEMIA CAPILAR")
  end

  it "tira de PDM 402 com UN, RO e EMB: unidade, sem unit_review" do
    import!
    expect(supply_item(460_001)).to have_attributes(supply_unit: "unidade", unit_review: false)
  end

  it "PDM só com CX e FR: a de menor sequência e unit_review true" do
    import!
    expect(supply_item(450_001)).to have_attributes(supply_unit: "caixa", unit_review: true)
  end

  it "bolsa de estomia recebe o sigtap_code do YAML; tira fica sem" do
    import!
    expect(supply_item(450_002)).to have_attributes(group: "ostomy_bag", sigtap_code: "0701050047")
    expect(supply_item(450_003)).to have_attributes(group: "other", sigtap_code: nil)
    expect(supply_item(460_001).sigtap_code).to be_nil
  end

  it "reimportar sem um item: removed, nunca apagado; o id e o first_release_id não mudam" do
    first = import!.payload[:release]
    id = supply_item(450_001).id
    WebMock.reset!
    stub_catmat!(supply_catmat_rows(6515).reject { |row| row["codigoItem"] == 450_001 }, class_code: 6515, per_page: 4)
    stub_catmat!(supply_catmat_rows(6550), class_code: 6550, per_page: 4)
    stub_catmat_units!
    result = described_class.call(by: "rspec", client_for: ->(code) { Medications::Catmat::Client.new(class_code: code, sleeper: ->(_) {}) })
    expect(result.payload.slice(:added, :changed, :removed)).to eq(added: 0, changed: 0, removed: 1)
    expect(supply_item(450_001)).to have_attributes(id: id, status: "removed", first_release_id: first.id)
    expect(first.reload.status).to eq("superseded")
    expect(SupplyCatalogRelease.current).to eq(result.payload[:release])
  end

  it "a carga de insumos não toca medication_catalog_releases" do
    import_test_catalog!
    active = MedicationCatalogRelease.current
    import!
    expect(MedicationCatalogRelease.current).to eq(active)
    expect(MedicationCatalogRelease.where(status: "superseded")).to be_empty
    expect(MedicationCatalogItem.where(status: "removed")).to be_empty
  end

  it "metade some: suspicious_drop, nada muda" do
    active = import!.payload[:release]
    WebMock.reset!
    stub_catmat!(supply_catmat_rows(6515).first(1), class_code: 6515, per_page: 4)
    stub_catmat!([], class_code: 6550, per_page: 4)
    stub_catmat_units!
    result = described_class.call(by: "rspec", client_for: ->(code) { Medications::Catmat::Client.new(class_code: code, sleeper: ->(_) {}) })
    expect(result.reason).to eq(:suspicious_drop)
    expect(SupplyCatalogRelease.current).to eq(active)
    expect(SupplyCatalogItem.where(status: "removed")).to be_empty
    expect(SupplyCatalogRelease.where(status: "importing")).to be_empty
  end

  # Task 2 m1: a guarda é por classe. Uma classe que volta vazia da fonte não
  # tira do catálogo todos os itens dela, mesmo com a outra mantendo o total
  # acima da metade (5 de 7).
  it "uma classe some inteira (a outra segura o total): suspicious_drop, nada muda" do
    active = import!.payload[:release]
    WebMock.reset!
    stub_catmat!(supply_catmat_rows(6515), class_code: 6515, per_page: 4)
    stub_catmat!([], class_code: 6550, per_page: 4)
    stub_catmat_units!
    result = described_class.call(by: "rspec", client_for: ->(code) { Medications::Catmat::Client.new(class_code: code, sleeper: ->(_) {}) })
    expect(result.reason).to eq(:suspicious_drop)
    expect(SupplyCatalogRelease.current).to eq(active)
    expect(SupplyCatalogItem.where(status: "removed")).to be_empty
  end

  # Task 2 m2: supply_unit (e o dispensing_unit do lote) tem 20 caracteres; a
  # unidade mais longa vira "unidade" com revisão, sem derrubar a carga.
  it "unidade de fornecimento com mais de 20 caracteres: unidade com unit_review, a carga segue" do
    stub_catmat!(supply_catmat_rows(6515), class_code: 6515, per_page: 4)
    stub_catmat!(supply_catmat_rows(6550), class_code: 6550, per_page: 4)
    long = supply_catmat_units.reject { |row| row["codigoPdm"] == 7002 } +
           [ { "codigoPdm" => 7002, "siglaUnidadeFornecimento" => "PCT", "nomeUnidadeFornecimento" => "PACOTE COM CEM UNIDADES ESTEREIS",
               "capacidadeUnidadeFornecimento" => 100, "numeroSequencialUnidadeFornecimento" => 1, "statusUnidadeFornecimentoPdm" => true } ]
    stub_catmat_units!(long)
    result = described_class.call(by: "rspec", client_for: ->(code) { Medications::Catmat::Client.new(class_code: code, sleeper: ->(_) {}) })
    expect(result).to be_ok
    expect(supply_item(450_001)).to have_attributes(supply_unit: "unidade", unit_review: true)
  end

  it "fonte fora do ar: source_unavailable, release failed" do
    stub_catmat!(supply_catmat_rows(6515), class_code: 6515, pages: { 1 => { status: 503 } })
    stub_catmat!(supply_catmat_rows(6550), class_code: 6550)
    stub_catmat_units!
    result = described_class.call(by: "rspec", client_for: ->(code) { Medications::Catmat::Client.new(class_code: code, sleeper: ->(_) {}) })
    expect(result.reason).to eq(:source_unavailable)
    expect(SupplyCatalogRelease.order(:created_at).last.status).to eq("failed")
    expect(SupplyCatalogItem.count).to eq(0)
  end

  it "importação em curso: import_in_progress" do
    SupplyCatalogRelease.create!(imported_by: "a", imported_at: Time.current, status: "importing")
    expect(import!.reason).to eq(:import_in_progress)
  end

  it "audita só contagens" do
    result = import!
    expect(PlatformEvent.where(name: "supply_catalog.imported").last.payload)
      .to eq("release_id" => result.payload[:release].id, "added" => 7, "changed" => 0, "removed" => 0)
  end

  it "o banco recusa apagar item e release; release ativa não volta a importing" do
    release = import!.payload[:release]
    attempt = ->(&block) { PlatformRecord.transaction(requires_new: true, &block) }
    expect { attempt.call { SupplyCatalogItem.where(catmat_code: 460_001).delete_all } }.to raise_error(ActiveRecord::StatementInvalid, /never deleted/)
    expect { attempt.call { SupplyCatalogRelease.where(id: release.id).delete_all } }.to raise_error(ActiveRecord::StatementInvalid, /never deleted/)
    expect { attempt.call { release.update_columns(status: "importing") } }.to raise_error(ActiveRecord::StatementInvalid, /refused/)
  end

  it "o banco recusa duas releases importing e classe fora de 6515/6550" do
    import_release = SupplyCatalogRelease.create!(imported_by: "a", imported_at: Time.current, status: "importing")
    expect { PlatformRecord.transaction(requires_new: true) { SupplyCatalogRelease.create!(imported_by: "b", imported_at: Time.current, status: "importing") } }
      .to raise_error(ActiveRecord::RecordNotUnique)
    expect do
      PlatformRecord.transaction(requires_new: true) do
        SupplyCatalogItem.create!(catmat_code: 1, class_code: 6505, pdm_name: "X", description: "X", supply_unit: "unidade", group: "other",
                                search_text: "X", first_release_id: import_release.id, last_release_id: import_release.id)
      end
    end.to raise_error(ActiveRecord::StatementInvalid)
  end
end
