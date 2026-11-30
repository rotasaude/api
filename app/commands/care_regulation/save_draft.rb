# Pedido de regulação em rascunho na consulta (ADR 0044; contrato §3, §13 G4,
# G10, G12): cria (request: nil) ou substitui por inteiro (request: o rascunho).
# O rascunho é a linha `draft`; só vale na finalização ou no adendo (Promote,
# Task 5). Só a autora da consulta (rascunho ou finalizada; descartada é
# not_found). Ordem: forma → Targets.resolve → Requesters.check (CBO da
# consulta) → Diagnosis.check → texto e cor → limite de rascunhos (G4: o
# limite conta só os `draft`; promovidos não entram). Trava a consulta e depois
# o rascunho. Alvo, diagnóstico e justificativa nunca em log, evento nem Result.
# Módulo 26b (contrato §3; Q6, Q32, Q34): `authorization_kind` (ausente = bpa),
# `laudo` e `procedures`. Tipo por laudo exige `apac` (o interruptor
# care_regulation_apac, lido pelo controller fora da transação; sem ele →
# invalid_target path authorization_kind); o alvo resolve pelo `kind`; quem pede
# é o CBO que registra CID-10 (LaudoRequest, Q34, no lugar do Requesters.check);
# depois do diagnóstico e do texto, o LaudoRules; o laudo e os procedimentos
# são substituídos por inteiro (Regulation::SaveLaudo). No BPA, `laudo` e
# `procedures` com valor são recusados, e o rascunho que deixa de ser por laudo
# perde os dois.
module CareRegulation
  module SaveDraft
    KEYS = %w[type target_code cid10 ciap2 justification suggested_color state_regulated
              authorization_kind laudo procedures].freeze
    LAUDO_ONLY = %w[laudo procedures].freeze
    KEY_PATH_MAX = 64

    module_function

    # -> Result.ok(request:) | fail(:missing_role | :not_found | :not_author |
    # :invalid_transition | :invalid_request | :invalid_target | :cbo_not_allowed |
    # :baseline_only_findings | :invalid_cid10 | :invalid_ciap2 | :diagnosis_required | :cid10_not_allowed_for_cbo |
    # :incompatible_secondary | :oci_principal_not_group_09 | :oci_needs_two_secondaries | :oci_needs_consultation)
    def call(consultation:, attrs:, by:, request: nil, apac: false)
      return Result.fail(:missing_role) unless by&.has_role?("health_professional")

      # O40: o interruptor é lido fora da transação.
      dental_care = DentalCare::Gate.usable?(Current.city)
      ApplicationRecord.transaction do
        consultation.lock!
        next Result.fail(:not_found) if consultation.discarded?
        next Result.fail(:not_author) unless consultation.author_user_id == by.id
        # Módulo 28 (Desvio 2): o registro inicial não leva pedido de regulação.
        next Result.fail(:baseline_only_findings) if consultation.baseline

        draft = nil
        if request
          draft = RegulationRequest.lock.find_by(id: request.id, consultation_id: consultation.id)
          next Result.fail(:not_found) unless draft
          next Result.fail(:invalid_transition) unless draft.status == "draft"
        end

        checked = check(consultation, attrs, dental_care, apac)
        next checked if checked.is_a?(Result)

        if draft.nil? && draft_count(consultation) >= Catalog::MAX_PER_CONSULTATION
          next Result.fail(:invalid_request, details: { path: "consultation" })
        end

        Result.ok(request: persist(consultation, draft, checked, by))
      end
    end

    # -> Hash com os valores a gravar | Result (recusa).
    def check(consultation, attrs, dental_care, apac)
      shape = shape(attrs)
      return shape if shape.is_a?(Result)

      kind = shape["authorization_kind"]
      laudo = LaudoRequest.laudo_kind?(kind)
      return Result.fail(:invalid_target, details: { path: "authorization_kind" }) if laudo && !apac

      resolved = Targets.resolve(type: shape["type"], code: shape["target_code"], kind: kind)
      return resolved if resolved.failure?

      target = resolved.payload.fetch(:target)
      cbo = consultation.cbo_code
      if laudo
        refused = LaudoRequest.requester_refusal(cbo: cbo, consultation_kind: consultation.kind)
        return refused if refused
      else
        return Result.fail(:cbo_not_allowed) unless Requesters.check(cbo: cbo, target: target) == :ok
      end

      diagnosis = Diagnosis.check(cbo: cbo, cid10: shape["cid10"], ciap2: shape["ciap2"], dental_care: dental_care)
      return diagnosis if diagnosis.failure?

      justification = shape["justification"]
      text = justification.is_a?(String) ? justification.strip : nil
      return invalid("justification") unless text && Catalog::JUSTIFICATION.cover?(text.length)
      return invalid("suggested_color") unless Catalog::COLORS.include?(shape["suggested_color"])

      values = { target: target, kind: kind, cid10: diagnosis.payload[:cid10], ciap2: diagnosis.payload[:ciap2], justification: text,
                 suggested_color: shape["suggested_color"], state_regulated: shape["state_regulated"] }
      return values unless laudo

      rules = LaudoRequest.check(kind: kind, target_code: target.code, cid10: values[:cid10], laudo: shape["laudo"],
                                 procedures: shape["procedures"])
      rules.failure? ? rules : values.merge(laudo: rules.payload)
    end

    # Só um Hash de chaves conhecidas; state_regulated ausente = false;
    # authorization_kind ausente = bpa; laudo e procedures só no tipo por laudo.
    def shape(attrs)
      return invalid("body") unless attrs.respond_to?(:to_h) && !attrs.is_a?(Array)

      hash = attrs.to_h.stringify_keys
      unknown = (hash.keys - KEYS).first
      return invalid(unknown.to_s[0, KEY_PATH_MAX]) if unknown

      state = hash.fetch("state_regulated", false)
      return invalid("state_regulated") unless [ true, false ].include?(state)

      kind = hash.fetch("authorization_kind", nil) || "bpa"
      return invalid("authorization_kind") unless Regulation::ApacCatalog::KINDS.include?(kind)

      if kind == "bpa"
        extra = LAUDO_ONLY.find { |key| !hash[key].nil? }
        return invalid(extra) if extra
      end

      hash.merge("state_regulated" => state, "authorization_kind" => kind)
    end

    def persist(consultation, draft, values, by)
      target = values.fetch(:target)
      fields = { target_type: target.type, target_code: target.code, target_name: target.name,
                 cid10: values[:cid10], ciap2: values[:ciap2], justification: values.fetch(:justification),
                 suggested_color: values.fetch(:suggested_color), state_regulated: values.fetch(:state_regulated),
                 requester_user_id: by.id, requester_cbo: consultation.cbo_code,
                 requester_unit_id: consultation.attendance.health_unit_id, authorization_kind: values.fetch(:kind) }
      existing = draft.present?
      if draft
        draft.update!(fields.merge(version: draft.version + 1))
      else
        draft = RegulationRequest.create!(fields.merge(status: "draft", patient_id: consultation.patient_id,
                                                       consultation_id: consultation.id))
      end
      if values[:laudo]
        Regulation::SaveLaudo.call(request: draft, values: values[:laudo])
      elsif existing
        Regulation::SaveLaudo.clear!(draft.id)
      end
      draft
    end

    def draft_count(consultation) = RegulationRequest.where(consultation_id: consultation.id, status: "draft").count

    def invalid(path) = Result.fail(:invalid_request, details: { path: path })
    private_class_method :check, :shape, :persist, :draft_count, :invalid
  end
end
