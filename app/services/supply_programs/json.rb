# Formas da inscrição num programa de insumos (módulo 27; D5; Q7; contrato §9).
# `summary` é a da lista (painel do paciente, farmácia): sem CID, perfil nem
# laudo. `detail` traz os três e a origem, só na leitura de uma inscrição,
# com trilha (quem chama grava). `pharmacy` é a da lista da farmácia (Task 10):
# a cota com o saldo do ciclo (SupplyPrograms::Balance) e `expired`, também sem
# CID, perfil nem laudo; `devices`, os aparelhos em comodato (Task 14).
module SupplyPrograms
  module Json
    module_function

    def summary(enrollment)
      unit = enrollment.preferred_unit
      { id: enrollment.id, program: enrollment.program, status: enrollment.status, valid_until: enrollment.valid_until.iso8601,
        preferred_unit: unit && { id: unit.id, name: unit.name }, quotas: enrollment.quotas,
        last_withdrawal_at: enrollment.last_withdrawal_at&.iso8601, version: enrollment.version }
    end

    # balances: { group => Balance::Cycle } (Balance.all); devices: os
    # aparelhos em comodato ativos (DeviceLoans::Json.device), que quem chama monta.
    def pharmacy(enrollment, balances:, today:, devices: [])
      unit = enrollment.preferred_unit
      quotas = Array(enrollment.quotas).map do |quota|
        cycle = balances.fetch(quota["group"])
        { group: quota["group"], quantity: quota["quantity"], period_days: quota["period_days"], available: number(cycle.available),
          period_start: cycle.period_start&.iso8601, period_end: cycle.period_end&.iso8601 }
      end
      { id: enrollment.id, program: enrollment.program, status: enrollment.status, valid_until: enrollment.valid_until.iso8601,
        expired: enrollment.valid_until < today, preferred_unit: unit && { id: unit.id, name: unit.name },
        last_withdrawal_at: enrollment.last_withdrawal_at&.iso8601, quotas: quotas, devices: devices }
    end

    # Unidades inteiras como inteiro; fração (rara) como número.
    def number(value) = value == value.to_i ? value.to_i : value.to_f

    def detail(enrollment)
      summary(enrollment).merge(cid10: enrollment.cid10, profile: enrollment.profile, origin: enrollment.origin,
                                external_report: enrollment.external_report)
    end

    private_class_method :number
  end
end
