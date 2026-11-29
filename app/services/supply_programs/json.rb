# Formas da inscrição num programa de insumos (módulo 27; D5; Q7; contrato §9).
# `summary` é a da lista (painel do paciente, farmácia): sem CID, perfil nem
# laudo. `detail` traz os três e a origem, só na leitura de uma inscrição,
# com trilha (quem chama grava).
module SupplyPrograms
  module Json
    module_function

    def summary(enrollment)
      unit = enrollment.preferred_unit
      { id: enrollment.id, program: enrollment.program, status: enrollment.status, valid_until: enrollment.valid_until.iso8601,
        preferred_unit: unit && { id: unit.id, name: unit.name }, quotas: enrollment.quotas,
        last_withdrawal_at: enrollment.last_withdrawal_at&.iso8601, version: enrollment.version }
    end

    def detail(enrollment)
      summary(enrollment).merge(cid10: enrollment.cid10, profile: enrollment.profile, origin: enrollment.origin,
                                external_report: enrollment.external_report)
    end
  end
end
