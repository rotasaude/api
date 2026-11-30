require "rails_helper"

# Módulo 26a (ADR 0044; contrato §13 G3, G11, G12 #6): alvos reguláveis.
RSpec.describe CareRegulation::Targets do
  before { regulation_city! }

  def resolve(type, code, **over) = described_class.resolve(type: type, code: code, **over)

  describe ".resolve" do
    it "especialidade: a linha do YAML, com o label como nome (G12 #6)" do
      target = resolve("specialty", "225120").payload.fetch(:target)
      expect(target).to have_attributes(type: "specialty", code: "225120", name: "Cardiologia", label: "Cardiologia", group: "medical")
      expect(target.to_json_hash).to eq(code: "225120", name: "Cardiologia")
      expect(resolve("specialty", "223212").payload.fetch(:target)).to have_attributes(name: "Endodontia", group: "dental")
    end

    it "especialidade fora da lista (excluída), formato ruim ou tipo desconhecido → invalid_target" do
      %w[225125 223260 abc 22512 2251200].each do |code|
        result = resolve("specialty", code)
        expect([ result.failure?, result.reason, result.details ]).to eq([ true, :invalid_target, { path: "target_code" } ])
      end
      expect(resolve("specialty", nil).reason).to eq(:invalid_target)
      expect(resolve("exam", "225120").reason).to eq(:invalid_target)
      expect(resolve(nil, "225120").reason).to eq(:invalid_target)
    end

    it "procedimento regulável: o nome da SIGTAP da competência" do
      target = resolve("procedure", "0301010072").payload.fetch(:target)
      expect(target).to have_attributes(type: "procedure", code: "0301010072", name: "CONSULTA MEDICA EM ATENÇÃO ESPECIALIZADA", group: "procedure")
      expect(target.label).to eq(target.name)
      expect(resolve("procedure", "0401010074")).to be_ok
    end

    it "G11: grupo 02–04 com BPA entra, mesmo com APAC principal; só APAC, grupo 01 ou só AIH não entram" do
      expect(resolve("procedure", "0209010037")).to be_ok # 02 04 06 07: BPA + APAC principal
      %w[0305010107 0101010010 0407030026 0409050083].each do |code|
        result = resolve("procedure", code)
        expect([ result.failure?, result.reason, result.details ]).to eq([ true, :invalid_target, { path: "target_code" } ])
      end
    end

    it "código inexistente na release ou malformado → invalid_target" do
      %w[0301019999 030101007 03010100722 abcdefghij].each { |code| expect(resolve("procedure", code).reason).to eq(:invalid_target) }
    end

    it "sem release ativa na competência → invalid_target" do
      expect(resolve("procedure", "0301010072", on: Date.new(1999, 1, 1)).reason).to eq(:invalid_target)
    end

    it "usa a release da competência de `on` (a última ativa até ela)" do
      expect(resolve("procedure", "0301010072", on: Date.new(2000, 1, 15))).to be_ok
    end

    it "G3: exame ativo no catálogo do 21a → invalid_target com hint exam_order; inativo segue a regra" do
      exam_catalog_item!(sigtap_code: "0209010037")
      result = resolve("procedure", "0209010037")
      expect([ result.reason, result.details ]).to eq([ :invalid_target, { path: "target_code", hint: "exam_order" } ])

      ExamCatalogItem.find_by!(sigtap_code: "0209010037").update!(active: false)
      expect(resolve("procedure", "0209010037")).to be_ok
    end

    it "G3: exame ativo fora da regra (sem BPA na SIGTAP) também vai para o pedido de exame" do
      exam_catalog_item!(sigtap_code: "0202010503")
      expect(resolve("procedure", "0202010503").details).to eq(path: "target_code", hint: "exam_order")
      ExamCatalogItem.find_by!(sigtap_code: "0202010503").update!(active: false)
      expect(resolve("procedure", "0202010503").details).to eq(path: "target_code")
    end
  end

  describe ".search" do
    it "especialidade sem q: todas, por nome" do
      found = described_class.search(type: "specialty", query: nil, limit: 100)
      expect(found.size).to eq(YAML.safe_load_file(Rails.root.join("config/regulation/specialties.yml")).fetch("specialties").size)
      names = found.map(&:name)
      expect(names).to eq(names.sort_by { |name| I18n.transliterate(name).downcase })
      expect(names).to include("Cardiologia", "Endodontia")
    end

    it "especialidade com q: pelo nome dobrado (sem acento, minúsculo) ou prefixo do código" do
      expect(described_class.search(type: "specialty", query: "CARDIO").map(&:code)).to include("225120")
      expect(described_class.search(type: "specialty", query: "psiquiatría").map(&:code)).to eq(%w[225133])
      expect(described_class.search(type: "specialty", query: "psiquiatria").map(&:code)).to eq(%w[225133])
      expect(described_class.search(type: "specialty", query: "xyz")).to be_empty
      expect(described_class.search(type: "specialty", query: "2232").map(&:group).uniq).to eq(%w[dental])
    end

    it "limit corta a lista" do
      expect(described_class.search(type: "specialty", query: nil, limit: 5).size).to eq(5)
    end

    it "procedimento traz só reguláveis, por nome sem acento" do
      codes = described_class.search(type: "procedure", query: "esofago").map(&:code)
      expect(codes).to include("0209010037")
      expect(codes).not_to include("0305010107")
      expect(described_class.search(type: "procedure", query: "hemodialise")).to be_empty
      expect(described_class.search(type: "procedure", query: "ATENCAO especializada").map(&:code)).to eq(%w[0301010072])
    end

    it "procedimento por prefixo do código; fora do grupo 02–04 ou sem BPA não aparece" do
      expect(described_class.search(type: "procedure", query: "0301").map(&:code)).to eq(%w[0301010072])
      expect(described_class.search(type: "procedure", query: "0305")).to be_empty
      expect(described_class.search(type: "procedure", query: "0101")).to be_empty
    end

    it "procedimento exige q com 3+ caracteres (senão vazio) e respeita o limit" do
      expect(described_class.search(type: "procedure", query: "es")).to be_empty
      expect(described_class.search(type: "procedure", query: nil)).to be_empty
      expect(described_class.search(type: "procedure", query: "0", limit: 20)).to be_empty
    end

    it "o corte do limit (e o padrão de 20) vale com mais reguláveis do que o limite" do
      on = Date.new(2099, 1, 15)
      regulation_bulk_sigtap!("209901", count: 25)
      all = described_class.search(type: "procedure", query: "regulavel de teste", on: on, limit: 100)
      expect(all.size).to eq(25)
      expect(all.map(&:name)).to eq(all.map(&:name).sort)

      expect(described_class.search(type: "procedure", query: "regulavel de teste", on: on).size).to eq(20)
      expect(described_class.search(type: "procedure", query: "regulavel de teste", on: on, limit: 1).map(&:name)).to eq([ all.first.name ])
      expect(described_class.search(type: "procedure", query: "04019", on: on, limit: 7).size).to eq(7)
    end

    it "exame ativo no catálogo do 21a não aparece na busca (o resolve o recusaria); inativo volta" do
      expect(described_class.search(type: "procedure", query: "esofago").map(&:code)).to include("0209010037")
      expect(described_class.search(type: "procedure", query: "0209").map(&:code)).to include("0209010037")

      exam_catalog_item!(sigtap_code: "0209010037")
      expect(described_class.search(type: "procedure", query: "esofago").map(&:code)).not_to include("0209010037")
      expect(described_class.search(type: "procedure", query: "0209").map(&:code)).not_to include("0209010037")
      expect(resolve("procedure", "0209010037").details).to include(hint: "exam_order")

      ExamCatalogItem.find_by!(sigtap_code: "0209010037").update!(active: false)
      expect(described_class.search(type: "procedure", query: "esofago").map(&:code)).to include("0209010037")
    end

    it "tipo desconhecido → vazio" do
      expect(described_class.search(type: "exam", query: "cardio")).to eq([])
    end
  end

  describe ".name_for" do
    it "especialidade pelo label; procedimento pelo nome da SIGTAP, regulável ou não; ausente → nil" do
      expect(described_class.name_for(type: "specialty", code: "225120")).to eq("Cardiologia")
      expect(described_class.name_for(type: "procedure", code: "0305010107")).to eq("HEMODIÁLISE (MÁXIMO 3 SESSÕES POR SEMANA)")
      expect(described_class.name_for(type: "procedure", code: "0000000000")).to be_nil
      expect(described_class.name_for(type: "specialty", code: "225125")).to be_nil
      expect(described_class.name_for(type: "x", code: "1")).to be_nil
    end

    it "names_for resolve a release uma vez só para vários alvos" do
      expect(Terminology::Sigtap).to receive(:release_for).once.and_call_original
      names = described_class.names_for([ %w[procedure 0209010037], %w[procedure 0305010107], %w[specialty 225120], %w[procedure 0000000000] ])
      expect(names).to eq([ "procedure", "0209010037" ] => "ESOFAGOGASTRODUODENOSCOPIA",
                          [ "procedure", "0305010107" ] => "HEMODIÁLISE (MÁXIMO 3 SESSÕES POR SEMANA)",
                          [ "specialty", "225120" ] => "Cardiologia", [ "procedure", "0000000000" ] => nil)
    end
  end
end

# Módulo 26b, Task 4 (Valor 5; contrato Q6): o alvo por laudo (G11, segundo
# caminho). `kind` ausente = `bpa`: o 26a não muda.
RSpec.describe CareRegulation::Targets, "por laudo (26b)", type: :model do
  before { apac_city! }

  def resolve(code, kind = "bpa", type: "procedure") = described_class.resolve(type: type, code: code, kind: kind)
  def codes(query, kind, **over) = described_class.search(type: "procedure", query: query, kind: kind, **over).map(&:code)

  describe ".resolve(kind:)" do
    it "só APAC, só AIH, AIH + APAC e a OCI resolvem no kind do laudo, com o authorization_kind" do
      expect(resolve("0305010107", "apac").payload.fetch(:target))
        .to have_attributes(type: "procedure", code: "0305010107", name: "HEMODIALISE (MAXIMO 3 SESSOES POR SEMANA)",
                            group: "procedure", authorization_kind: "apac")
      expect(resolve("0407030026", "aih").payload.fetch(:target).authorization_kind).to eq("aih")
      expect(resolve("0409050083", "apac")).to be_ok
      expect(resolve("0409050083", "aih")).to be_ok
      expect(resolve("0901010014", "oci").payload.fetch(:target))
        .to have_attributes(name: "OCI AVALIACAO DIAGNOSTICA INICIAL DE CANCER DE MAMA", authorization_kind: "oci")
    end

    it "o caminho errado → invalid_target path target_code" do
      [ %w[0305010107 bpa], %w[0305010107 aih], %w[0407030026 apac], %w[0901010014 apac], %w[0901010014 bpa],
        %w[0209010037 apac], %w[0301010072 oci], %w[0409050083 oci] ].each do |code, kind|
        result = resolve(code, kind)
        expect([ result.failure?, result.reason, result.details ]).to eq([ true, :invalid_target, { path: "target_code" } ]), "#{code} #{kind}"
      end
    end

    it "kind fora de KINDS ou laudo com type specialty → invalid_target" do
      [ "xyz", nil, 1 ].each { |kind| expect(resolve("0305010107", kind).reason).to eq(:invalid_target) }
      expect(resolve("225120", "apac", type: "specialty").reason).to eq(:invalid_target)
      expect(resolve("225120", "bpa", type: "specialty")).to be_ok
    end

    it "sem kind é o 26a (bpa), com authorization_kind bpa" do
      target = described_class.resolve(type: "procedure", code: "0209010037").payload.fetch(:target)
      expect(target.authorization_kind).to eq("bpa")
      expect(described_class.resolve(type: "procedure", code: "0305010107").reason).to eq(:invalid_target)
    end
  end

  describe ".search(kind:)" do
    it "cada kind lista só os seus, com o authorization_kind pedido" do
      found = described_class.search(type: "procedure", query: "0901", kind: "oci")
      expect(found.map { |t| [ t.code, t.authorization_kind ] }).to eq([ %w[0901010014 oci] ])
      expect(codes("hemodialise", "apac")).to eq(%w[0305010107])
      expect(codes("hemodialise", "bpa")).to be_empty
      expect(codes("04", "aih")).to be_empty # q curta
      expect(codes("040", "aih")).to eq(%w[0407030026 0409050083])
      expect(codes("040", "apac")).to eq(%w[0409050083])
      expect(codes("mamografia", "apac")).to be_empty # secundário com BPA
      expect(codes("0901", "bpa")).to be_empty
    end

    it "sem kind é o 26a (bpa); kind desconhecido ou laudo na especialidade → vazio" do
      expect(described_class.search(type: "procedure", query: "esofago").map { |t| [ t.code, t.authorization_kind ] })
        .to eq([ %w[0209010037 bpa] ])
      expect(codes("hemodialise", "xyz")).to eq([])
      expect(described_class.search(type: "specialty", query: "cardio", kind: "apac")).to eq([])
      expect(described_class.search(type: "specialty", query: "cardio", kind: "bpa").map(&:code)).to include("225120")
    end
  end

  describe ".compatible (Q24, Q28)" do
    it "o principal da OCI: os secundários compatíveis da release, por nome" do
      result = described_class.compatible(principal: "0901010014")
      # CONSULTA…, MAMOGRAFIA, TELECONSULTA…, ULTRASSONOGRAFIA… (todos de tipo 1 no recorte da 202611).
      expect(result.payload.fetch(:targets).map(&:code)).to eq(%w[0301010072 0204030030 0301010307 0205020097])
      expect(result.payload.fetch(:targets).first).to have_attributes(type: "procedure", group: "procedure")
    end

    it "tipo 1 sempre; tipo 5 só com o principal do grupo 09; o resto fica de fora; limit corta" do
      on = Date.new(2098, 2, 15)
      apac_release!("209802", procedures: {
        "0901010014" => [ "OCI DE TESTE", %w[06] ], "0409050083" => [ "POSTECTOMIA", %w[03 06] ],
        "0204030030" => [ "A MAMOGRAFIA", %w[02 07] ], "0205020097" => [ "B ULTRASSONOGRAFIA", %w[02 07] ],
        "0301010072" => [ "C CONSULTA", %w[01 02 07] ]
      }, compatibilities: [
        %w[0901010014 06 0204030030 07 1], %w[0901010014 06 0205020097 07 5], %w[0901010014 06 0301010072 07 2],
        %w[0409050083 06 0204030030 07 1], %w[0409050083 06 0205020097 07 5], %w[0409050083 06 0301010072 07 3]
      ])
      expect(described_class.compatible(principal: "0901010014", on: on).payload.fetch(:targets).map(&:code)).to eq(%w[0204030030 0205020097])
      expect(described_class.compatible(principal: "0409050083", on: on).payload.fetch(:targets).map(&:code)).to eq(%w[0204030030])
      expect(described_class.compatible(principal: "0901010014", on: on, limit: 1).payload.fetch(:targets).map(&:code)).to eq(%w[0204030030])
    end

    it "query filtra por prefixo do código ou nome dobrado; em branco = todos (Q33)" do
      codes = ->(query) { described_class.compatible(principal: "0901010014", query: query).payload.fetch(:targets).map(&:code) }
      expect(codes.("0204")).to eq(%w[0204030030])
      expect(codes.("ultrassonografía")).to eq(%w[0205020097])
      expect(codes.("teleconsulta especializada")).to eq(%w[0301010307])
      expect(codes.("  ").size).to eq(4)
      expect(codes.("xyz")).to eq([])
    end

    it "principal fora da release, malformado ou sem release → invalid_request path principal" do
      [ "0301019999", "090101001", nil, 901_010_014 ].each do |code|
        result = described_class.compatible(principal: code)
        expect([ result.failure?, result.reason, result.details ]).to eq([ true, :invalid_request, { path: "principal" } ])
      end
      expect(described_class.compatible(principal: "0901010014", on: Date.new(1999, 1, 1)).details).to eq(path: "principal")
    end
  end
end
