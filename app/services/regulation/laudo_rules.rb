# Regras do laudo e dos procedimentos do pedido por laudo (módulo 26b; contrato
# §3; Q6, Q7, Q12, Q20, Q24, Q26, Q32). Consumidas pelo rascunho (SaveDraft),
# pela promoção (Promote) e pelo complemento (Complement). Ordem das recusas:
#   1. `cid10` presente (o cid_principal é o cid10 do pedido, Q6) — path cid10;
#   2. `laudo` objeto só com LAUDO_KEYS — path laudo / laudo.<chave>;
#   3. `clinical_summary` em CLINICAL_SUMMARY depois do strip;
#   4. `cid_secondary` (opcional) na release CID-10 ativa — invalid_cid10;
#   5. `findings` (opcional) até FINDINGS_MAX;
#   6. AIH: `character` em CHARACTERS e `clinic` em config/regulation/sih_clinics.yml
#      (Q26); fora da AIH as duas chaves com valor são recusadas;
#   7. `procedures`: 1..MAX_PROCEDURES itens `{ sigtap_code, role, quantity }`
#      (path procedures[i]; quantidade em PROCEDURE_QUANTITY, path
#      procedures[i].quantity), códigos sem repetição, exatamente um principal
#      igual ao alvo (path procedures). Secundários em todo tipo (Q32);
#   8. OCI (Q7, path procedures): principal do grupo 09; ao menos
#      OCI_MIN_SECONDARIES secundários; ao menos um secundário em
#      oci_consultation_codes.yml que seja compatível com a OCI (Q20). Vem antes
#      do 9: a consulta que não é daquela OCI (a 0301010072 na OCI de saúde
#      bucal) é oci_needs_consultation, como pede a Q20;
#   9. cada secundário compatível com o principal na release
#      (sigtap_procedure_compatibilities, tipos de LaudoTargets.compatible_types,
#      Q24) — incompatible_secondary, path procedures[i].
# A recusa leva só o motivo e o path: nunca texto do laudo, CID nem código.
module Regulation
  module LaudoRules
    LAUDO_KEYS = %w[clinical_summary cid_secondary findings character clinic].freeze
    AIH_KEYS = %w[character clinic].freeze
    PROCEDURE_KEYS = %w[sigtap_code role quantity].freeze
    PROCEDURE_CODE = /\A\d{10}\z/
    SIH_CLINICS_PATH = Rails.root.join("config/regulation/sih_clinics.yml")
    OCI_CONSULTATIONS_PATH = Rails.root.join("config/regulation/oci_consultation_codes.yml")

    module_function

    # -> Result.ok(laudo: { clinical_summary:, cid_secondary:, findings:, character:, clinic: },
    #              procedures: [ { sigtap_code:, role:, quantity: } ])
    #  | fail(:invalid_request | :invalid_cid10 | :incompatible_secondary | :oci_principal_not_group_09 |
    #         :oci_needs_two_secondaries | :oci_needs_consultation, details: { path: })
    def check(kind:, target_code:, cid10:, laudo:, procedures:, release:)
      return refuse(:invalid_request, "cid10") unless cid10.is_a?(String) && cid10.present?

      checked_laudo = laudo_values(kind, laudo)
      return checked_laudo if checked_laudo.is_a?(Result)

      list = procedure_values(procedures, target_code)
      return list if list.is_a?(Result)

      principal = list.find { |item| item[:role] == "principal" }.fetch(:sigtap_code)
      compatible = compatible_codes(principal, release)
      if kind == "oci"
        oci = oci_refusal(principal, list, compatible)
        return oci if oci
      end

      list.each_with_index do |item, index|
        next if item[:role] == "principal" || compatible.include?(item[:sigtap_code])

        return refuse(:incompatible_secondary, "procedures[#{index}]")
      end
      Result.ok(laudo: checked_laudo, procedures: list)
    end

    def laudo_values(kind, laudo)
      return refuse(:invalid_request, "laudo") unless laudo.is_a?(Hash)

      hash = laudo.to_h.stringify_keys
      unknown = (hash.keys - LAUDO_KEYS).first
      return refuse(:invalid_request, "laudo.#{unknown.to_s[0, 64]}") if unknown

      summary = hash["clinical_summary"].is_a?(String) ? hash["clinical_summary"].strip : nil
      return refuse(:invalid_request, "laudo.clinical_summary") unless summary && ApacCatalog::CLINICAL_SUMMARY.cover?(summary.length)

      cid_secondary = optional_text(hash["cid_secondary"])
      return refuse(:invalid_request, "laudo.cid_secondary") if cid_secondary == :invalid
      if cid_secondary
        code = ClinicalTerms.find("cid10", cid_secondary)
        return refuse(:invalid_cid10, "laudo.cid_secondary") unless code

        cid_secondary = code.code
      end

      findings = optional_text(hash["findings"])
      return refuse(:invalid_request, "laudo.findings") if findings == :invalid || (findings && findings.length > ApacCatalog::FINDINGS_MAX)

      aih = aih_values(kind, hash)
      return aih if aih.is_a?(Result)

      { clinical_summary: summary, cid_secondary: cid_secondary, findings: findings }.merge(aih)
    end

    def aih_values(kind, hash)
      if kind != "aih"
        present = AIH_KEYS.find { |key| !hash[key].nil? }
        return present ? refuse(:invalid_request, "laudo.#{present}") : { character: nil, clinic: nil }
      end
      return refuse(:invalid_request, "laudo.character") unless ApacCatalog::CHARACTERS.include?(hash["character"])
      return refuse(:invalid_request, "laudo.clinic") unless hash["clinic"].is_a?(String) && sih_clinics.include?(hash["clinic"])

      { character: hash["character"], clinic: hash["clinic"] }
    end

    # nil/branco → nil; String → strip; outro tipo → :invalid.
    def optional_text(value)
      return nil if value.nil?
      return :invalid unless value.is_a?(String)

      value.strip.presence
    end

    # Também a forma do complemento de laudo assinado (Q35): a mesma
    # normalização e as mesmas recusas, sem a SIGTAP. -> [ { sigtap_code:, role:, quantity: } ] | Result
    def procedure_values(procedures, target_code)
      return refuse(:invalid_request, "procedures") unless procedures.is_a?(Array) &&
                                                          (1..ApacCatalog::MAX_PROCEDURES).cover?(procedures.size)

      seen = Set.new
      list = []
      procedures.each_with_index do |raw, index|
        item = procedure_item(raw, index)
        return item if item.is_a?(Result)
        return refuse(:invalid_request, "procedures[#{index}]") unless seen.add?(item[:sigtap_code])

        list << item
      end
      principals = list.select { |item| item[:role] == "principal" }
      return refuse(:invalid_request, "procedures") unless principals.size == 1 && principals.first[:sigtap_code] == target_code

      list
    end

    def procedure_item(raw, index)
      return refuse(:invalid_request, "procedures[#{index}]") unless raw.is_a?(Hash)

      hash = raw.to_h.stringify_keys
      code = hash["sigtap_code"]
      valid = (hash.keys - PROCEDURE_KEYS).empty? && code.is_a?(String) && code.match?(PROCEDURE_CODE) &&
              ApacCatalog::ROLES.include?(hash["role"])
      return refuse(:invalid_request, "procedures[#{index}]") unless valid

      quantity = hash["quantity"]
      unless quantity.is_a?(Integer) && ApacCatalog::PROCEDURE_QUANTITY.cover?(quantity)
        return refuse(:invalid_request, "procedures[#{index}].quantity")
      end

      { sigtap_code: code, role: hash["role"], quantity: quantity }
    end

    def oci_refusal(principal, list, compatible)
      return refuse(:oci_principal_not_group_09, "procedures") unless principal[0, 2] == LaudoTargets.oci_group
      secondaries = list.reject { |item| item[:role] == "principal" }.map { |item| item[:sigtap_code] }
      return refuse(:oci_needs_two_secondaries, "procedures") if secondaries.size < ApacCatalog::OCI_MIN_SECONDARIES
      return refuse(:oci_needs_consultation, "procedures") unless secondaries.any? { |code| oci_consultations.include?(code) && compatible.include?(code) }

      nil
    end

    # Os secundários compatíveis com o principal na release (Q24).
    def compatible_codes(principal, release)
      return Set.new unless release

      SigtapProcedureCompatibility.where(release_id: release.id, principal_code: principal,
                                         compatibility_type: LaudoTargets.compatible_types(principal))
                                  .pluck(:secondary_code).to_set
    end

    def sih_clinics = (@sih_clinics ||= YAML.safe_load_file(SIH_CLINICS_PATH).fetch("clinics").map { |row| row.fetch("code") }.to_set.freeze)
    def oci_consultations = (@oci_consultations ||= YAML.safe_load_file(OCI_CONSULTATIONS_PATH).fetch("codes").map { |row| row.fetch("code") }.to_set.freeze)

    def refuse(reason, path) = Result.fail(reason, details: { path: path })
    private_class_method :laudo_values, :aih_values, :optional_text, :procedure_item, :oci_refusal,
                         :compatible_codes, :sih_clinics, :oci_consultations, :refuse
  end
end
