require "digest"

# Conferência da planilha dos pacientes atuais dos programas de insumos, linha
# a linha (módulo 27; contrato §3; D14, Q12; rulings A17). Lê o banco, nunca
# grava: a pessoa é buscada pelo Patients::LookupByIdentifier em `dry_run`, e
# o par validado sem paciente é válido (o paciente só nasce no Apply).
#
# Por linha, os códigos na ordem das colunas (CODES):
#   - os valores da planilha são em português, sem acento, como o
#     `tipo_produto` do 27b (Q29), e viram os enums internos (sem caixa):
#     `programa` diabetes | estomia (senão `invalid_program`);
#     `tipo_insulina` nph | regular | analogica | nenhuma e `tipo_estoma`
#     colostomia | ileostomia | urostomia | outro (senão `invalid_profile`);
#   - a pessoa (A17): com o CPF preenchido, vale o CPF e o CNS é ignorado
#     (malformado também), salvo o CNS de OUTRO paciente da cidade, que dá
#     `identifier_conflict` (também quando o CPF ainda não tem paciente); sem
#     CPF, o CNS só acha paciente. Sem CPF nem CNS → `invalid_cpf`. As recusas
#     do lookup viram o código (`invalid_cpf`, `invalid_cns`,
#     `person_not_found`, `citizen_not_verified`);
#   - `cid10` da release ativa (`invalid_cid10`) e do programa
#     (`cid_not_in_program`; a estomia aceita qualquer CID-10 válido);
#   - o perfil (SupplyPrograms::Profile): diabetes com `tipo_insulina`,
#     `aplicacoes_dia` e `medicoes_dia` (0 a 10); estomia com `tipo_estoma`;
#     coluna do outro programa preenchida, faltando ou fora da lista →
#     `invalid_profile`;
#   - `validade` ISO (AAAA-MM-DD), `> hoje` e `<= hoje >> 12` (no fuso da
#     cidade, quem chama passa o `today`); senão `invalid_validity`;
#   - `cnes_unidade`: a unidade ATIVA da cidade com esse CNES; senão
#     `unit_unknown`;
#   - `enrollment_exists`: o paciente já tem inscrição ATIVA do programa (a
#     inativa não conta: o Apply abre uma nova, N4);
#   - `duplicate_line`: o mesmo paciente (ou o mesmo par criável) e programa
#     numa linha anterior.
#
# Sigilo: a Line guarda em memória o que o Apply precisa (o CPF e o CNS lidos,
# o CID, o perfil) e nunca os mostra em inspect, to_s nem pretty_print; a
# importação grava só a situação e os códigos.
module SupplyEnrollmentImports
  module Validator
    CODES = %w[invalid_program invalid_cpf invalid_cns person_not_found citizen_not_verified identifier_conflict invalid_cid10
               cid_not_in_program invalid_profile invalid_validity unit_unknown enrollment_exists duplicate_line].freeze
    # Q29: valor da planilha → enum interno.
    PROGRAMS = { "diabetes" => "diabetes", "estomia" => "ostomy" }.freeze
    LISTED = {
      "insulin_type" => { "nph" => "nph", "regular" => "regular", "analogica" => "analog", "nenhuma" => "none" }.freeze,
      "stoma_type" => { "colostomia" => "colostomy", "ileostomia" => "ileostomy", "urostomia" => "urostomy", "outro" => "other" }.freeze
    }.freeze
    PROFILE_COLUMNS = { "insulin_type" => :tipo_insulina, "applications_per_day" => :aplicacoes_dia, "measurements_per_day" => :medicoes_dia,
                        "stoma_type" => :tipo_estoma }.freeze
    # Valor fora da lista: nunca casa com o catálogo (o Profile recusa).
    UNLISTED = :unlisted
    PER_DAY = /\A\d{1,2}\z/
    DATE = SupplyPrograms::DraftInput::DATE
    MAX_VALIDITY_MONTHS = Supplies::Catalog::VALIDITY_MONTHS.max

    Line = Data.define(:line, :error_codes, :program, :cpf, :cns, :patient_id, :creatable, :person_key, :cid10, :profile, :valid_until,
                       :health_unit_id) do
      def status = error_codes.empty? ? "valid" : "error"
      def valid? = error_codes.empty?
      def inspect = "#<SupplyEnrollmentImports::Validator::Line line=#{line} status=#{status} error_codes=#{error_codes.inspect}>"
      def to_s = inspect
      def pretty_print(pp) = pp.text(inspect)
      # O Data#as_json do ActiveSupport seria o to_h, com CPF, CNS, CID e perfil.
      def as_json(*) = { "line" => line, "error_codes" => error_codes }
    end

    # Fatos lidos de uma vez: as unidades ativas por CNES e as inscrições ativas.
    class Facts
      def initialize
        @units = HealthUnit.where(active: true).where.not(cnes: nil).pluck(:cnes, :id).to_h
        @active = SupplyEnrollment.where(status: "active").pluck(:patient_id, :program).to_set
      end

      def unit_id(cnes) = cnes.is_a?(String) ? @units[cnes] : nil
      def active?(patient_id, program) = @active.include?([ patient_id, program ])
    end

    module_function

    # -> [ Line ] na ordem das linhas (`rows` do Reader).
    def call(rows:, today:)
      facts = Facts.new
      flag_duplicates(rows.map { |row| check(row, today: today, facts: facts) })
    end

    # Uma linha, sem o `duplicate_line` (a conferência e a releitura do Apply).
    def check(row, today:, facts: Facts.new)
      codes = []
      program = PROGRAMS[row[:programa].to_s.downcase]
      codes << "invalid_program" unless program
      patient_id, creatable, person_key, person_codes = person(row)
      codes.concat(person_codes)
      cid10, cid_codes = cid(row[:cid10], program)
      codes.concat(cid_codes)
      profile = nil
      if program
        profile, problems = SupplyPrograms::Profile.parse(program, profile_raw(row))
        codes << "invalid_profile" if problems.any?
      end
      valid_until = date(row[:validade])
      codes << "invalid_validity" unless valid_until && valid_until > today && valid_until <= today >> MAX_VALIDITY_MONTHS
      unit_id = facts.unit_id(row[:cnes_unidade])
      codes << "unit_unknown" unless unit_id
      codes << "enrollment_exists" if patient_id && program && facts.active?(patient_id, program)

      Line.new(line: row[:line], error_codes: codes, program: program, cpf: row[:cpf], cns: row[:cns], patient_id: patient_id, creatable: creatable,
               person_key: person_key, cid10: cid10, profile: profile, valid_until: valid_until, health_unit_id: unit_id)
    end

    # -> [ patient_id, creatable, chave da pessoa, [ código ] ]
    def person(row)
      cpf = row[:cpf]
      cns = row[:cns]
      return [ nil, false, nil, [ "invalid_cpf" ] ] if cpf.nil? && cns.nil?

      found = cpf ? Patients::LookupByIdentifier.call(cpf: cpf, cns: nil, dry_run: true) : Patients::LookupByIdentifier.call(cpf: nil, cns: cns, dry_run: true)
      return [ nil, false, nil, [ lookup_code(found) ] ] if found.failure?

      patient = found.payload[:patient]
      return [ nil, false, nil, [ "identifier_conflict" ] ] if cpf && conflict?(cns, patient)

      key = patient ? patient.id : "cpf:#{Digest::SHA256.hexdigest(CitizenIdentity::Cpf.normalize(cpf))}"
      [ patient&.id, found.payload[:creatable] == true, key, [] ]
    end

    # A recusa do lookup → o código da linha (sem CPF nem CNS é `invalid_cpf`).
    def lookup_code(result) = result.reason == :invalid_request ? "invalid_cpf" : result.reason.to_s

    # A17: o CNS bem formado de OUTRO paciente da cidade ao lado do CPF.
    def conflict?(raw, patient)
      cns = raw&.delete(" ")
      return false unless cns && Professionals::Cns.valid?(cns)

      owner = Patient.where(cns: cns).pick(:id)
      owner.present? && owner != patient&.id
    end

    def cid(raw, program)
      code = ClinicalTerms.cid10_code(raw)
      return [ nil, [ "invalid_cid10" ] ] if code.nil? || code == :invalid
      return [ code, [ "cid_not_in_program" ] ] if program && !SupplyPrograms::Programs.cid_allowed?(program, code)

      [ code, [] ]
    end

    # As colunas preenchidas do perfil: os valores da lista já no enum interno
    # (Q29) e as contagens por dia como inteiro.
    def profile_raw(row)
      PROFILE_COLUMNS.each_with_object({}) do |(key, column), raw|
        text = row[column]
        next if text.nil?

        raw[key] = if LISTED.key?(key) then LISTED.fetch(key).fetch(text.downcase, UNLISTED)
                   elsif text.match?(PER_DAY) then text.to_i
                   else text
                   end
      end
    end

    def date(text)
      text.is_a?(String) && text.match?(DATE) ? Date.iso8601(text) : nil
    rescue Date::Error
      nil
    end

    def flag_duplicates(lines)
      seen = Set.new
      lines.map do |line|
        next line unless line.person_key && line.program
        next line if seen.add?([ line.person_key, line.program ])

        line.with(error_codes: line.error_codes + [ "duplicate_line" ])
      end
    end

    private_class_method :person, :lookup_code, :conflict?, :cid, :profile_raw, :date, :flag_duplicates
  end
end
