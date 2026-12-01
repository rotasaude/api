# Crítica recalculada com o cadastro do momento (plano do módulo 22, Desvio
# 7): CBO vazio é procurado de novo no vínculo; CNS, sexo, nascimento, nome e
# CNES relidos. `call` grava (fechamento); `outcome` só lê (pendências).
# `cache`: um Billing::SigtapCache por chamada de fechamento/recálculo (I2).
# Módulo 26b (Task 10; pré-voo A-n6): oci_secondary_active pela ligação
# gravada (Regulation::OciBlock.active?). Onda final (item 4): quem recalcula
# em lote (Pending, Close) passa `oci_candidates` (Regulation::OciBlock.candidates,
# uma consulta pelos pacientes da competência); o par [paciente, código] fora
# dele não é bloqueado sem consulta. nil = confere um a um.
module Billing
  module Recalculate
    module_function

    # closing: false fora do fechamento (a negativa da revisão do 26b): sem os
    # motivos só do fechamento (raça/cor e endereço, D-U1).
    def call(procedure, establishment:, cache: SigtapCache.new, closing: true, oci_candidates: nil)
      cbo = procedure.cbo_code || Staff.cbo_for(procedure.professional_user, establishment)
      result = outcome(procedure, establishment: establishment, cbo: cbo, cache: cache, closing: closing, oci_candidates: oci_candidates)
      changes = { instrument: result.instrument, billable: result.billable, blocking_reasons: result.reasons,
                  sigtap_competence: result.sigtap_competence, sigtap_fallback: result.fallback }
      changes[:cbo_code] = cbo if procedure.cbo_code.nil? && cbo
      procedure.update!(changes) if changes.any? { |key, value| procedure.public_send(key) != value }
      result
    end

    def outcome(procedure, establishment:, cbo: procedure.cbo_code || Staff.cbo_for(procedure.professional_user, establishment),
                cache: SigtapCache.new, closing: true, oci_candidates: nil)
      Critic.call(Critic::Facts.new(establishment: establishment, sigtap_code: procedure.sigtap_code, performed_on: procedure.performed_on,
                                    cbo_code: cbo, professional_cns: Staff.cns(procedure.professional_user), cid10: procedure.cid10,
                                    patient: procedure.patient, oci_secondary_active: oci_secondary_active?(procedure, oci_candidates)),
                  closing: closing, cache: cache)
    end

    def oci_secondary_active?(procedure, candidates)
      return false if candidates && !candidates.include?([ procedure.patient_id, procedure.sigtap_code ])

      Regulation::OciBlock.active?(procedure)
    end
  end
end
