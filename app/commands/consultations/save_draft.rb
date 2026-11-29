# Autosave do rascunho (ADR 0031; spec §4; contratos §4): só o autor, só
# draft. Valida tudo antes de gravar qualquer coisa (Consultations::ItemsInput);
# itens do corpo substituem a mesma chave de draft_items.
# Módulo 28 (ADR 0046; contrato §16 O25): o bloco `dental` só na consulta
# odontológica (DentalCare::DraftInput: colunas da FAO e draft_items["dental"],
# chave a chave); nela o `care_type` do topo é ignorado (vale dental.care_type).
# Módulo 32a: na consulta `urgency`, `care_type` → invalid_request `care_type`.
# Módulo 27 (Valor 5, D4; Q7): o bloco `supply_programs` (SupplyPrograms::DraftInput)
# com o interruptor e as regras de cota lidos fora da transação; a lista
# substitui draft_items["supply_programs"], cada linha com a cota calculada.
# Q22: com o interruptor desligado, `[]` limpa o bloco; uma linha → 403.
module Consultations
  class SaveDraft
    def self.call(consultation:, params:, by:)
      params = normalize(params)
      # O37: lido fora da transação (nenhuma leitura de interruptor no savepoint).
      return Result.fail(:feature_disabled, details: { feature: DentalCare::Gate::KEY }) if consultation.dental? && !DentalCare::Gate.usable?(Current.city)

      # Q22: desligado, só `[]` passa (limpa o bloco, para o rascunho não ficar preso); qualquer linha → 403.
      if params.key?("supply_programs")
        if SupplyPrograms::Gate.usable?(Current.city)
          supply_rules = SupplyPrograms::DraftInput.active_rules
        elsif params["supply_programs"] != []
          return Result.fail(:feature_disabled, details: { feature: SupplyPrograms::Gate::KEY })
        end
      end

      ApplicationRecord.transaction do
        consultation.lock!
        next Result.fail(:not_author) unless consultation.author_user_id == by.id
        next Result.fail(:not_draft) unless consultation.draft?
        next Result.fail(:invalid_request, details: { path: "dental" }) if params.key?("dental") && !consultation.dental?
        # Módulo 32a (Desvio 14): a urgência nunca grava tipo de atendimento.
        next Result.fail(:invalid_request, details: { path: "care_type" }) if params.key?("care_type") && consultation.urgency?

        general = (consultation.dental? ? params.except("care_type", "dental") : params).except("supply_programs")
        input = ItemsInput.call(general, patient: consultation.patient, cbo: consultation.cbo_code, kind: consultation.kind)
        next input if input.failure?

        attrs = input.payload[:attrs]
        items = consultation.draft_items.merge(input.payload[:draft_items])
        if params.key?("dental")
          dental = DentalCare::DraftInput.call(params["dental"], consultation: consultation)
          next dental if dental.failure?

          attrs = attrs.merge(dental.payload[:attrs])
          items["dental"] = (items["dental"] || {}).merge(dental.payload[:items])
        end
        if params.key?("supply_programs")
          programs = SupplyPrograms::DraftInput.call(params["supply_programs"], consultation: consultation,
                                                     rules: supply_rules, on: Time.zone.today)
          next programs if programs.failure?

          items["supply_programs"] = programs.payload[:items]
        end
        consultation.update!(attrs.merge("draft_items" => items))
        Result.ok(consultation: consultation)
      end
    end

    def self.normalize(params)
      params = params.to_unsafe_h if params.respond_to?(:to_unsafe_h)
      params.is_a?(Hash) ? params.deep_stringify_keys : {}
    end
    private_class_method :normalize
  end
end
