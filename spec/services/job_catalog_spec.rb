require "rails_helper"

# J9: leitor do config/job_catalog.yml e agenda do Solid Queue em português.
RSpec.describe JobCatalog do
  describe ".for_class" do
    it "returns the code, the human name and the group of a job class" do
      expect(described_class.for_class("CareLines::SuggestJob"))
        .to include(code: "LC-02", label: "Gerar as sugestões diárias das linhas de cuidado", group: "Linhas de cuidado")
    end

    it "returns nil for a class outside the catalog" do
      expect(described_class.for_class("ProbeJob")).to be_nil
      expect(described_class.for_class(nil)).to be_nil
    end

    it "is frozen" do
      expect(described_class.for_class("CareLines::SuggestJob")).to be_frozen
    end
  end

  describe ".for_task" do
    it "returns the entry of a command: task by its key" do
      expect(described_class.for_task("clear_solid_queue_finished")).to include(code: "RET-09", group: "Retenção e purga")
    end

    it "returns nil for a key outside the catalog" do
      expect(described_class.for_task("care_lines_suggest")).to be_nil
    end
  end

  describe ".schedule_label" do
    {
      "every minute" => "a cada 1 min",
      "every 5 minutes" => "a cada 5 min",
      "every hour" => "toda hora",
      "every hour at minute 7" => "toda hora, min 7",
      "every day at 6:45am America/Sao_Paulo" => "todo dia às 6h45",
      "every day at 3am America/Sao_Paulo" => "todo dia às 3h",
      "every day at 12am America/Sao_Paulo" => "todo dia às 0h",
      "every day at 1:30pm America/Sao_Paulo" => "todo dia às 13h30",
      "every day at 12pm" => "todo dia às 12h",
      "every monday at 7:30am America/Sao_Paulo" => "toda segunda às 7h30",
      "every day at 6am UTC" => "todo dia às 6h (UTC)"
    }.each do |raw, label|
      it "turns #{raw.inspect} into #{label.inspect}" do
        expect(described_class.schedule_label(raw)).to eq(label)
      end
    end

    it "keeps a schedule it does not recognize as is" do
      expect(described_class.schedule_label("*/5 * * * *")).to eq("*/5 * * * *")
      expect(described_class.schedule_label(nil)).to be_nil
    end
  end
end
