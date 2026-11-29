require "rails_helper"
require "rake"

RSpec.describe "supplies:import_catmat rake task", type: :model do
  before(:all) { Rails.application.load_tasks unless Rake::Task.task_defined?("supplies:import_catmat") }
  before do
    Rake::Task["supplies:import_catmat"].reenable
    stub_supply_catmat!
    allow(Medications::Catmat::Client).to receive(:new).and_wrap_original { |m, **kw| m.call(**kw, sleeper: ->(_) {}) }
  end

  it "a rake importa e imprime as contagens" do
    out = StringIO.new
    original, $stdout = $stdout, out
    Rake::Task["supplies:import_catmat"].invoke
    $stdout = original
    expect(out.string).to include("+7 ~0 -0")
    expect(SupplyCatalogItem.count).to eq(7)
  ensure
    $stdout = original
  end

  it "fonte fora do ar: aborta com o motivo" do
    WebMock.reset!
    stub_catmat!(supply_catmat_rows(6515), class_code: 6515, pages: { 1 => { status: 503 } })
    stub_catmat!(supply_catmat_rows(6550), class_code: 6550)
    stub_catmat_units!
    expect { Rake::Task["supplies:import_catmat"].invoke }.to raise_error(SystemExit).and output(/source_unavailable/).to_stderr
  end
end
