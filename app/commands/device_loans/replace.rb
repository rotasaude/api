# Troca do aparelho (módulo 27; contrato §5): um empréstimo novo, ativo, do
# mesmo paciente, na unidade do local da troca, com o modelo, o serial e o
# termo aceito de novo (DeviceLoans::Input); o antigo vira `replaced`, com
# `replaced_by_loan_id`, `returned_at` e a mesma unidade do local da troca
# (`closed_health_unit_id`, Q27). Uma transação só, com o antigo
# travado e a versão conferida (409 `device_loan_changed`). O serial de um
# ativo, inclusive o do antigo, → 409 `serial_in_use`, e nada muda.
module DeviceLoans
  module Replace
    module_function

    # -> Result.ok(loan: <o novo>) | fail(<Input>) | fail(:expected_version_required) | fail(:device_loan_changed) | fail(:serial_in_use)
    def call(loan:, location:, attrs:, expected_version:, by:, now:)
      values, problems = Input.call(attrs)
      return Input.refuse(problems) if problems.any?
      return Input.expected_version_required unless expected_version.is_a?(Integer)

      DeviceLoan.transaction(requires_new: true) do
        old = Finish.lock(loan, expected_version) or next Finish.changed

        # A ordem satisfaz o único parcial do serial, a FK e o CHECK
        # `(status = 'replaced') = (replaced_by_loan_id IS NOT NULL)`: o novo
        # entra primeiro, com o antigo ainda ativo (o serial do antigo esbarra
        # no único e vira serial_in_use); depois o antigo vira `replaced`,
        # apontando o novo, que já existe.
        fresh = Lend.open!(model: values[:model], serial: values[:serial], patient_id: old.patient_id, health_unit_id: location.health_unit_id,
                           by: by, now: now)
        Finish.end!(old, status: "replaced", location: location, by: by, now: now, replaced_by_loan: fresh)
        Result.ok(loan: fresh)
      end
    rescue ActiveRecord::RecordNotUnique => e
      Lend.serial_in_use(e)
    end
  end
end
