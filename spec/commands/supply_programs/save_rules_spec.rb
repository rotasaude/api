require "rails_helper"

# Módulo 27 insumos, Task 8 (Q21): duas trocas com o mesmo `expected_version`
# em threads reais (conexões separadas, sem fixture transacional) — só uma vale.
RSpec.describe SupplyPrograms::SaveRules, "concorrência" do
  self.use_transactional_tests = false

  let(:rules) { [ { "group" => "glucose_strip", "kind" => "fixed", "quantity" => 50 } ] }
  let!(:user_id) { CityConnection.with(TEST_CITY_A) { User.create!(email_address: "regras-#{SecureRandom.hex(4)}@cidade.gov.br", password: "senha-segura-123").id } }

  # As regras e a linha da versão nunca somem (trigger): a limpeza desliga os guardas.
  after do
    CityConnection.with(TEST_CITY_A) do
      ApplicationRecord.transaction do
        ApplicationRecord.connection.execute("SET LOCAL session_replication_role = replica")
        DomainEvent.where(name: "pharmacy.settings_changed").where("payload->>'user_id' = ?", user_id).delete_all
        SupplyQuotaRule.where(created_by_user_id: user_id).delete_all
        SupplyQuotaRuleSet.where(updated_by_user_id: user_id).delete_all
        User.where(id: user_id).delete_all
      end
    end
  end

  def save(expected, rules)
    CityConnection.with(TEST_CITY_A) do
      described_class.call(program: "diabetes", rules: rules, expected_version: expected, by: User.find(user_id))
    end
  end

  it "duas trocas com o mesmo expected_version: só uma vale; a outra → supply_quota_rules_changed" do
    base = CityConnection.with(TEST_CITY_A) { SupplyQuotaRuleSet.version_of("diabetes") }
    start = Queue.new
    done = Queue.new
    threads = 2.times.map do |n|
      Thread.new do
        start.pop(timeout: 5) or raise "sem largada"
        done << save(base, rules.map { |r| r.merge("quantity" => 10 + n) })
      end
    end
    2.times { start << true }
    results = Array.new(2) { done.pop(timeout: 10) or raise "thread não terminou" }
    threads.each { |t| t.join(5) }

    expect(results.count { |r| !r.failure? }).to eq(1)
    expect(results.find(&:failure?).reason).to eq(:supply_quota_rules_changed)
    expect(CityConnection.with(TEST_CITY_A) { [ SupplyQuotaRuleSet.version_of("diabetes"), SupplyQuotaRule.active.where(program: "diabetes").count ] }).to eq([ base + 1, 1 ])
  end
end
