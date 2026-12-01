require "rails_helper"

# Módulo 26b, Task 6 (Valores 6 e 7; Q8; Review Focus 2): o número da
# autorização sai da faixa da SES da cidade — UF (2 do IBGE) + ano (2) + 5º
# dígito + sequencial (7) + DV (Q19) — sob FOR UPDATE, e a faixa esgotada passa
# para a seguinte do mesmo tipo, dígito e ano.
RSpec.describe Regulation::AuthorizationNumber, type: :model do
  let(:admin) { staff_with("adm-faixa-#{SecureRandom.hex(3)}@cidade.gov.br", "municipal_admin") }
  let(:today) { Date.new(2026, 11, 30) }

  # O grupo "sob disputa" (race: true) monta a cidade fora da fixture transacional.
  before { |example| city_profile!.update!(ibge_code: "4106902") unless example.metadata[:race] }

  def range!(first, last, kind: "apac", fifth_digit: "7", year: 2026, active: true)
    AuthorizationNumberRange.create!(kind: kind, fifth_digit: fifth_digit, year: year, first_number: first, last_number: last,
                                     next_number: first, active: active, created_by_user: admin)
  end

  def next!(kind: "apac", fifth_digit: "7", on: today) = described_class.next!(kind: kind, fifth_digit: fifth_digit, today: on)

  it "cidade com IBGE 41…: a faixa APAC 7 de 2026 de 1 a 3 dá 412670000001 + DV, depois …002, …003 e então Exhausted" do
    range = range!(1, 3)
    expect([ next!, next!, next! ]).to eq(%w[4126700000016 4126700000027 4126700000038])
    expect(range.reload.next_number).to eq(4)
    expect { next! }.to raise_error(described_class::Exhausted)
  end

  it "o DV é o do Regulation::CheckDigit sobre os 12 primeiros" do
    range!(1_234_567, 1_234_567)
    number = next!
    expect([ number.length, number[0, 12] ]).to eq([ 13, "412671234567" ])
    expect(number[12]).to eq(Regulation::CheckDigit.for(number[0, 12]))
  end

  it "a faixa esgotada passa para a seguinte do mesmo tipo e dígito (a de menor first_number primeiro)" do
    later = range!(100, 101)
    first = range!(1, 1)
    range!(50, 60, fifth_digit: "2")
    range!(1, 9, kind: "aih", fifth_digit: "1")
    expect(next!).to eq("412670000001#{Regulation::CheckDigit.for('412670000001')}")
    expect(next!).to eq("412670000100#{Regulation::CheckDigit.for('412670000100')}")
    expect([ first.reload.next_number, later.reload.next_number ]).to eq([ 2, 101 ])
  end

  it "faixa inativa não é usada" do
    range!(1, 5, active: false)
    expect { next! }.to raise_error(described_class::Exhausted)
    range!(10, 12)
    expect(next!).to start_with("412670000010")
  end

  it "em 2027-01-01 usa a faixa de 2027 e o 27" do
    range!(1, 5, year: 2026)
    range!(1, 5, year: 2027)
    expect(next!(on: Date.new(2026, 12, 31))).to eq("4126700000016")
    expect(next!(on: Date.new(2027, 1, 1))).to eq("412770000001#{Regulation::CheckDigit.for('412770000001')}")
    expect(AuthorizationNumberRange.order(:year).pluck(:year, :next_number)).to eq([ [ 2026, 2 ], [ 2027, 2 ] ])
  end

  it "sem faixa do ano novo → Exhausted, mesmo com sobra na do ano anterior" do
    range!(1, 5, year: 2026)
    expect { next!(on: Date.new(2027, 1, 1)) }.to raise_error(described_class::Exhausted)
  end

  it "a OCI tira da faixa APAC (RANGE_KIND) e a AIH só da faixa AIH" do
    range!(1, 5)
    range!(1, 5, kind: "aih", fifth_digit: "1")
    expect(next!(kind: "oci")).to eq("4126700000016")
    expect(next!(kind: "aih", fifth_digit: "1")).to eq("412610000001#{Regulation::CheckDigit.for('412610000001')}")
    expect { next!(kind: "aih", fifth_digit: "7") }.to raise_error(described_class::Exhausted)
  end

  describe Regulation::FifthDigit do
    {
      [ "oci", "credits", %w[052] ] => "7",
      [ "oci", "mac", [] ] => "7",
      [ "apac", "credits", %w[052] ] => "9",
      [ "apac", "mac", %w[052] ] => "6",
      [ "apac", "faec", [] ] => "2",
      [ "apac", "other", %w[051] ] => "2",
      [ "aih", "credits", %w[051] ] => "8",
      [ "aih", "mac", %w[051] ] => "5",
      [ "aih", "faec", [] ] => "1",
      [ "aih", "other", %w[052] ] => "1"
    }.each do |(kind, financing, attributes), digit|
      it "#{kind} / #{financing} / atributos #{attributes.inspect} → #{digit}" do
        expect(described_class.for(kind: kind, financing: financing, attributes: attributes)).to eq(digit)
      end
    end

    it "tipo sem número (bpa) → ArgumentError" do
      expect { described_class.for(kind: "bpa", financing: "mac", attributes: []) }.to raise_error(ArgumentError)
    end
  end

  # Threads reais contra TEST_CITY_A (sem fixture transacional), o padrão de
  # spec/commands/care_regulation/authorize_concurrency_spec.rb: o que o exemplo
  # commitou na cidade sai no after (a faixa recusa DELETE: réplica).
  describe "sob disputa", race: true do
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
      in_city do
        @empty = empty_tables
        (CityProfile.current || CityProfile.create!(name: "Cidade de Teste")).update!(ibge_code: "4106902")
        @user_id = staff_with("adm-disputa-#{SecureRandom.hex(3)}@cidade.gov.br", "municipal_admin").id
      end
    end

    after do
      3.times { release << true }
      threads.each do |thread|
        thread.join(5) || thread.kill
      rescue StandardError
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

    def committed_range!(first, last)
      in_city do
        AuthorizationNumberRange.create!(kind: "apac", fifth_digit: "7", year: 2026, first_number: first, last_number: last,
                                         next_number: first, created_by_user_id: @user_id)
      end
    end

    # A primeira thread tira o número e segura a transação; a segunda espera a
    # trava e só depois decide.
    def race
      taken = Queue.new
      threads << holder = Thread.new do
        in_city do
          ApplicationRecord.transaction do
            taken << described_class.next!(kind: "apac", fifth_digit: "7", today: today)
            release.pop
          end
        end
      end
      first = taken.pop(timeout: 5) or raise "a primeira thread não tirou o número"

      outcome = Queue.new
      threads << waiter = Thread.new do
        outcome << in_city { ApplicationRecord.transaction { described_class.next!(kind: "apac", fifth_digit: "7", today: today) } }
      rescue described_class::Exhausted
        outcome << :exhausted
      end
      expect(waiter.join(0.5)).to be_nil # bloqueada pelo FOR UPDATE da primeira

      release << true
      holder.join(5)
      [ first, outcome.pop(timeout: 5) ]
    end

    it "duas threads na última posição → um número e um Exhausted" do
      range = committed_range!(3, 3)
      expect(race).to eq([ "412670000003#{Regulation::CheckDigit.for('412670000003')}", :exhausted ])
      expect(in_city { range.reload.next_number }).to eq(4)
    end

    it "duas threads na última posição com faixa seguinte → a segunda tira o primeiro da seguinte" do
      committed_range!(3, 3)
      committed_range!(10, 20)
      expect(race).to eq([ "412670000003#{Regulation::CheckDigit.for('412670000003')}",
                           "412670000010#{Regulation::CheckDigit.for('412670000010')}" ])
    end
  end
end
