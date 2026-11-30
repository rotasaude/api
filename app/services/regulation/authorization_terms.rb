# Os termos de uma autorização com o 26b ligado (módulo 26b; contrato §4; Q5,
# Q8, Q9, Q13; Valores 7–9; pré-voo A-c6, A-n3): as regras comuns ao
# CareRegulation::Authorize e à prévia (Regulation::AuthorizationPreview), sem
# trava e sem gravar.
#
#   - o procedimento: o principal do laudo (o alvo); no BPA, o alvo de
#     procedimento ou, por especialidade, o SIGTAP do mapeamento do 26c
#     (specialty_sigtap, senão RndsLimits::DEFAULT_SIGTAP; Q9); quantidade do
#     principal (BPA: 1);
#   - a SIGTAP da COMPETÊNCIA DA OFERTA (release_for, com fallback para a
#     anterior, A-c6): valor, financing_code, rubric_code e atributos;
#   - financiamento: o enviado (FINANCINGS) ou FINANCING_DEFAULT do
#     financing_code (outro → `other`, Q9); `faec` com o programa enviado ou a
#     rubrica do principal, no faec_programs.yml (path faec_program); `credits`
#     com budget_source (path budget_source). Programa e fonte fora do
#     financiamento que os pede são ignorados;
#   - teto: financiamento em CEILING_FINANCINGS e prestador em
#     CEILING_PROVIDER_KINDS com alguma linha da FPO na competência DO
#     FINANCIAMENTO ESCOLHIDO (Q37: MAC; FAEC do programa; créditos) — linha
#     de outro financiamento não põe o pedido sob o teto;
#   - número: tipo por laudo fora de `ppi`; momento `before` → `issued` (com o
#     5º dígito, Valor 7), `after` → `awaiting_review`; `ppi` e BPA sem estágio.
module Regulation
  module AuthorizationTerms
    Terms = Struct.new(:kind, :competence, :code, :quantity, :procedure, :attributes, :financing, :financing_default,
                       :faec_program, :budget_source, :ceiling_applies, :stage, :fifth_digit, keyword_init: true) do
      def numbered? = stage == "issued"
    end

    module_function

    # -> Terms | Result.fail(:invalid_request, details: { path: })
    # require_budget_source: false na prévia (a fonte só vem no POST).
    def call(request:, offer:, moment:, financing: nil, faec_program: nil, budget_source: nil, require_budget_source: true)
      return refuse("financing") unless financing.nil? || ApacCatalog::FINANCINGS.include?(financing)

      kind = request.authorization_kind
      competence = offer.month.strftime("%Y%m")
      code = sigtap_code(request)
      procedure, attributes = facts(code, competence)
      default = ApacCatalog::FINANCING_DEFAULT.fetch(procedure&.financing_code, "other")
      chosen = financing || default

      program = nil
      if chosen == "faec"
        program = faec_program || procedure&.rubric_code
        return refuse("faec_program") unless program && FpoRules.faec_programs.include?(program)
      end
      source = nil
      if chosen == "credits" && require_budget_source
        return refuse("budget_source") unless ApacCatalog::BUDGET_SOURCES.include?(budget_source)

        source = budget_source
      end

      provider = offer.care_provider
      ceiling = ApacCatalog::CEILING_FINANCINGS.include?(chosen) && ApacCatalog::CEILING_PROVIDER_KINDS.include?(provider.kind) &&
                programmed?(provider, competence, chosen, program)
      stage = stage_for(kind, provider, moment)
      digit = stage == "issued" ? FifthDigit.for(kind: kind, financing: chosen, attributes: attributes) : nil

      Terms.new(kind: kind, competence: competence, code: code, quantity: quantity(request), procedure: procedure,
                attributes: attributes, financing: chosen, financing_default: default, faec_program: program,
                budget_source: source, ceiling_applies: ceiling, stage: stage, fifth_digit: digit)
    end

    # Q37: o prestador tem programação na competência para o financiamento
    # ESCOLHIDO (MAC; FAEC do programa; créditos)? Só linhas desse
    # financiamento contam: o prestador só com FAEC deixa o MAC fora do teto,
    # como o prestador sem programação nenhuma.
    def programmed?(provider, competence, financing, faec_program)
      scope = FpoLine.where(care_provider_id: provider.id, competence: competence, financing: financing)
      scope = scope.where(faec_program: faec_program) if financing == "faec"
      scope.exists?
    end

    # A linha da FPO dos termos (nil sem teto ou sem linha). lock: true trava
    # FOR UPDATE (oferta → pedido → linha → faixa).
    def line(terms, provider, lock: false)
      return nil unless terms.ceiling_applies

      found = FpoPick.call(competence: terms.competence, provider: provider, code: terms.code, financing: terms.financing,
                           faec_program: terms.faec_program)
      found && lock ? FpoLine.lock.find(found.id) : found
    end

    # O valor da reserva na linha (Q9; A-n10).
    def cents(terms, line) = FpoPick.cents(line: line, procedure: terms.procedure, quantity: terms.quantity)

    # O procedimento SIGTAP e os códigos de atributo na release da competência
    # (a ativa da competência ou a última anterior). -> [SigtapProcedure | nil, [String]]
    def facts(code, competence)
      release = Terminology::Sigtap.release_for(competence)
      return [ nil, [] ] unless release && code

      [ SigtapProcedure.find_by(release_id: release.id, code: code),
        SigtapProcedureAttribute.where(release_id: release.id, procedure_code: code).pluck(:attribute_code) ]
    end

    def sigtap_code(request)
      return principal(request)&.sigtap_code || request.target_code if ApacCatalog::LAUDO_KINDS.include?(request.authorization_kind)
      return request.target_code if request.target_type == "procedure"

      RegulationRndsSetting.current.specialty_sigtap[request.target_code] || RndsLimits::DEFAULT_SIGTAP
    end

    def quantity(request)
      return 1 unless ApacCatalog::LAUDO_KINDS.include?(request.authorization_kind)

      principal(request)&.quantity || 1
    end

    def principal(request) = RegulationRequestedProcedure.principal.find_by(regulation_request_id: request.id)

    def stage_for(kind, provider, moment)
      return nil unless ApacCatalog::LAUDO_KINDS.include?(kind) && provider.kind != "ppi"

      moment == "before" ? "issued" : "awaiting_review"
    end

    def refuse(path) = Result.fail(:invalid_request, details: { path: path })

    private_class_method :sigtap_code, :quantity, :principal, :stage_for, :refuse, :programmed?
  end
end
