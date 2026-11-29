require "rails_helper"

# Módulo 27 insumos (Task 14; rulings "Concorrência"): dois empréstimos do
# mesmo serial ao mesmo tempo. O segundo INSERT espera o primeiro no índice
# único parcial (idx_device_loans_active_serial) e, depois do commit, recebe o
# RecordNotUnique no savepoint, que vira `serial_in_use`. Threads reais contra
# TEST_CITY_A (sem fixture transacional), no molde de dispense_supplies_spec.rb:
# a espera vem de pg_stat_activity, nunca de sleep; o que a cidade gravou
# (inclusive os eventos) sai no `after`.
RSpec.describe DeviceLoans::Lend, type: :model do
  self.use_transactional_tests = false

  let(:release) { Queue.new }
  let(:threads) { [] }

  def in_city(&) = CityConnection.with(TEST_CITY_A) { Current.set(city: TEST_CITY_A, &) }

  def empty_tables
    connection = ApplicationRecord.connection
    connection.tables.reject { |table| %w[schema_migrations ar_internal_metadata].include?(table) }
              .select { |table| connection.select_value("SELECT NOT EXISTS (SELECT 1 FROM #{connection.quote_table_name(table)})") }
  end

  before do
    @rows = in_city do
      @empty = empty_tables
      clerk = staff_with("auxiliar-comodato-#{SecureRandom.hex(3)}@cidade.gov.br")
      unit = create_unit("UBS Comodato Concorrente")
      farmacia = StockLocation.create!(kind: "unit", name: "Farmácia da UBS Comodato", health_unit: unit, updated_by_user: clerk)
      model = DeviceModel.create!(name: "Glicosímetro Concorrente", kind: "glucometer", active: true)
      { clerk: clerk.id, farmacia: farmacia.id, model: model.id, patients: [ registry_patient!.id, registry_patient!.id ] }
    end
  end

  after do
    3.times { release << true }
    threads.each do |thread|
      thread.join(5) || thread.kill
    rescue StandardError, ScriptError
      nil
    end
    in_city do
      ApplicationRecord.transaction do
        connection = ApplicationRecord.connection
        connection.execute("SET LOCAL session_replication_role = replica")
        @empty.to_a.each { |table| connection.execute("DELETE FROM #{connection.quote_table_name(table)}") }
      end
    end
  end

  # Sem in_city: quem chama já está no seu.
  def lend!(patient_id)
    described_class.call(location: StockLocation.find(@rows[:farmacia]), patient: Patient.find(patient_id),
                         attrs: { "device_model_id" => @rows[:model], "serial_number" => "GC-500", "term_accepted" => true },
                         by: User.find(@rows[:clerk]), now: Time.current)
  rescue StandardError => e
    e
  end

  it "dois empréstimos do mesmo serial: um passa, o outro `serial_in_use`" do
    holding = Queue.new
    first = Queue.new
    threads << Thread.new do
      Thread.current.report_on_exception = false
      first << in_city do
        ApplicationRecord.transaction do
          result = lend!(@rows[:patients].first)
          holding << true
          release.pop(timeout: 10) or raise "timeout esperando release"
          result
        end
      end
    end
    holding.pop(timeout: 5) or raise "o primeiro não gravou o empréstimo"

    second = Queue.new
    threads << other = Thread.new do
      Thread.current.report_on_exception = false
      second << in_city { lend!(@rows[:patients].last) }
    end
    expect(wait_for_lock_wait).to be(true)
    expect(other.join(0.3)).to be_nil

    release << true
    expect(threads.first.join(10)).to be(threads.first)
    expect(other.join(10)).to be(other)
    a = first.pop(timeout: 1)
    b = second.pop(timeout: 1)
    expect([ a, b ]).to all(be_a(Result))
    expect(a).to be_ok
    expect([ b.reason, b.details ]).to eq([ :serial_in_use, { path: "serial_number" } ])
    in_city do
      expect(DeviceLoan.pluck(:patient_id, :status)).to eq([ [ @rows[:patients].first, "active" ] ])
      expect(DomainEvent.where(name: "device_loan.changed").count).to eq(1)
    end
  end
end
