# Alvos reguláveis do módulo 26a (ADR 0044; contrato §13 G3, G11, G12 #6).
#
# - Especialidade: linha de config/regulation/specialties.yml (nome = `label`).
# - Procedimento: da release SIGTAP ativa da competência, regulável quando o
#   grupo está em procedures.yml `groups` (02–04) E algum instrumento está em
#   `bpa_instruments` (01/02). A APAC principal não exclui (G11).
# - Exame ativo no catálogo do 21a (grupo 02) segue pelo pedido de exame: 422
#   invalid_target com hint "exam_order" (G3).
# - Módulo 26b (Valor 5, Q6): `kind` (padrão "bpa", o 26a) escolhe o caminho do
#   G11 — bpa, ou o segundo caminho por laudo (apac, oci, aih), pela regra de
#   Regulation::LaudoTargets. O laudo só vale para procedimento. O interruptor
#   care_regulation_apac é de quem chama (controller, comandos).
module CareRegulation
  module Targets
    SPECIALTIES_PATH = Rails.root.join("config/regulation/specialties.yml")
    PROCEDURES_PATH = Rails.root.join("config/regulation/procedures.yml")
    MIN_QUERY = 3
    EXAM_GROUP = "02".freeze

    module_function

    # -> Result.ok(target:) | fail(:invalid_target, details: { path: "target_code"[, hint: "exam_order"] })
    # `kind` fora de KINDS, ou laudo com type specialty → invalid_target.
    def resolve(type:, code:, on: Time.zone.today, kind: "bpa")
      return invalid unless code.is_a?(String) && Regulation::ApacCatalog::KINDS.include?(kind)

      case type
      when "specialty" then (kind == "bpa" && (target = specialty(code))) ? Result.ok(target: target.with(authorization_kind: kind)) : invalid
      when "procedure" then resolve_procedure(code, on, kind)
      else invalid
      end
    end

    # Especialidade sem `query` = todas, por nome. Procedimento exige `query`
    # com 3+ caracteres (senão []): código por prefixo ou nome dobrado
    # (ClinicalTerms.fold), só reguláveis. Cada item traz o `kind` pedido em
    # `authorization_kind`; `kind` desconhecido ou laudo na especialidade → [].
    def search(type:, query:, on: Time.zone.today, limit: 20, kind: "bpa")
      return [] unless Regulation::ApacCatalog::KINDS.include?(kind)

      text = query.is_a?(String) ? query.strip : ""
      found = case type
              when "specialty" then kind == "bpa" ? search_specialties(text, limit) : []
              when "procedure" then search_procedures(text, on, limit, kind)
              else []
              end
      found.map { |target| target.with(authorization_kind: kind) }
    end

    # Q28/Q24: os secundários compatíveis com o principal na release da
    # competência (tipo 1; e o 5 quando o principal é do grupo 09), por nome.
    # Q33: `query` filtra como a busca (código por prefixo ou nome dobrado);
    # em branco = todos. Vale para qualquer principal (Q32: secundário em todo laudo).
    # -> Result.ok(targets:) | fail(:invalid_request, details: { path: "principal" })
    # (principal malformado, fora da release ou sem release).
    def compatible(principal:, on: Time.zone.today, limit: 20, query: nil)
      refused = Result.fail(:invalid_request, details: { path: "principal" })
      return refused unless principal.is_a?(String) && principal.match?(Catalog::PROCEDURE_CODE)

      release = Terminology::Sigtap.release_for(on.strftime("%Y%m"))
      return refused unless release && SigtapProcedure.exists?(release_id: release.id, code: principal)

      secondaries = SigtapProcedureCompatibility.where(release_id: release.id, principal_code: principal,
                                                       compatibility_type: Regulation::LaudoTargets.compatible_types(principal))
                                                .select(:secondary_code)
      rows = SigtapProcedure.where(release_id: release.id, code: secondaries).pluck(:code, :name)
                            .map { |code, name| [ code, name, ClinicalTerms.fold(name) ] }
                            .sort_by { |code, _name, folded| [ folded, code ] }
      text = query.is_a?(String) ? query.strip : ""
      rows = matching(rows, text) unless text.empty?
      Result.ok(targets: rows.first(limit).map do |code, name, _folded|
        Target.new(type: "procedure", code: code, name: name, group: "procedure", label: name)
      end)
    end

    # Nome do alvo para listar a configuração (lista do enfermeiro), mesmo
    # que ele não seja mais regulável; nil quando não existe.
    def name_for(type:, code:, on: Time.zone.today)
      names_for([ [ type, code ] ], on: on).fetch([ type, code ])
    end

    # { [type, code] => nome | nil } para vários alvos, com a release SIGTAP
    # resolvida uma vez e os nomes dos procedimentos numa consulta só.
    def names_for(pairs, on: Time.zone.today)
      procedure_codes = pairs.select { |type, _| type == "procedure" }.map(&:last)
      release = procedure_codes.any? ? Terminology::Sigtap.release_for(on.strftime("%Y%m")) : nil
      procedures = release ? SigtapProcedure.where(release_id: release.id, code: procedure_codes).pluck(:code, :name).to_h : {}
      pairs.to_h do |type, code|
        name = type == "specialty" ? specialty(code)&.name : (type == "procedure" ? procedures[code] : nil)
        [ [ type, code ], name ]
      end
    end

    def specialties
      @specialties ||= YAML.safe_load_file(SPECIALTIES_PATH).fetch("specialties").map do |row|
        Target.new(type: "specialty", code: row.fetch("code"), name: row.fetch("label"), group: row.fetch("group"),
                   label: row.fetch("label"))
      end.freeze
    end

    def specialty(code) = specialties.find { |target| target.code == code }

    def resolve_procedure(code, on, kind)
      return invalid unless code.match?(Catalog::PROCEDURE_CODE)
      return invalid(hint: "exam_order") if exam_catalog?(code)

      release = Terminology::Sigtap.release_for(on.strftime("%Y%m"))
      return invalid unless Regulation::LaudoTargets.accepts?(kind: kind, code: code, release: release)

      procedure = SigtapProcedure.find_by(release_id: release.id, code: code)
      return invalid unless procedure

      Result.ok(target: Target.new(type: "procedure", code: code, name: procedure.name, group: "procedure", label: procedure.name,
                                   authorization_kind: kind))
    end

    def exam_catalog?(code) = code[0, 2] == EXAM_GROUP && ExamCatalogItem.exists?(sigtap_code: code, active: true)

    def search_specialties(text, limit)
      terms = ClinicalTerms.fold(text).split
      found = specialties.select do |target|
        folded = ClinicalTerms.fold(target.name)
        terms.all? { |term| folded.include?(term) } || (text.match?(/\A\d+\z/) && target.code.start_with?(text))
      end
      found.sort_by { |target| ClinicalTerms.fold(target.name) }.first(limit)
    end

    def search_procedures(text, on, limit, kind)
      return [] if text.length < MIN_QUERY

      release = Terminology::Sigtap.release_for(on.strftime("%Y%m"))
      return [] unless release

      matched = without_exam_catalog(matching(procedure_index(release, kind), text))
      matched.first(limit).map do |code, name, _folded|
        Target.new(type: "procedure", code: code, name: name, group: "procedure", label: name)
      end
    end

    # [código, nome, nome dobrado] que casam com o texto: só dígitos = prefixo
    # do código; senão todos os termos no nome dobrado.
    def matching(rows, text)
      return rows.select { |code, _name, _folded| code.start_with?(text) } if text.match?(/\A\d+\z/)

      terms = ClinicalTerms.fold(text).split
      rows.select { |_code, _name, folded| terms.all? { |term| folded.include?(term) } }
    end

    # Exame ativo no catálogo do 21a (grupo 02) o `resolve` recusa com
    # hint "exam_order": a busca não o oferece. Lido a cada busca (o catálogo
    # muda; o índice abaixo é imutável).
    def without_exam_catalog(rows)
      exam_codes = ExamCatalogItem.where(active: true).pluck(:sigtap_code).to_set
      rows.reject { |code, _name, _folded| code[0, 2] == EXAM_GROUP && exam_codes.include?(code) }
    end

    # [código, nome, nome dobrado] dos procedimentos que o `kind` aceita na
    # release (imutável depois de ativa), por nome; em memória como o
    # ClinicalTerms, por [release.id, kind].
    def procedure_index(release, kind)
      @procedure_index ||= {}
      @procedure_index[[ release.id, kind ]] ||= begin
        accepted = Regulation::LaudoTargets.codes(kind: kind, release: release).to_set
        SigtapProcedure.where(release_id: release.id).pluck(:code, :name)
                       .select { |code, _name| accepted.include?(code) }
                       .map { |code, name| [ code, name, ClinicalTerms.fold(name) ] }
                       .sort_by { |code, _name, folded| [ folded, code ] }.freeze
      end
    end

    def invalid(hint: nil)
      Result.fail(:invalid_target, details: { path: "target_code", hint: hint }.compact)
    end
    private_class_method :specialty, :resolve_procedure, :exam_catalog?, :search_specialties, :search_procedures,
                         :procedure_index, :without_exam_catalog, :matching, :invalid
  end
end
