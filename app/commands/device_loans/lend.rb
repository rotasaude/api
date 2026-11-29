# Empresta um aparelho ao paciente (módulo 27; contrato §5): o modelo ativo, o
# serial e o termo aceito (DeviceLoans::Input), na unidade do local de quem
# entrega. O INSERT vai num savepoint: o serial de um empréstimo ativo
# (idx_device_loans_active_serial, inclusive o que entra ao mesmo tempo) vira
# 409 `serial_in_use`. Publica `device_loan.changed` (`active`), só com ids.
module DeviceLoans
  module Lend
    module_function

    # -> Result.ok(loan:) | fail(<Input>) | fail(:serial_in_use, details: { path: "serial_number" })
    def call(location:, patient:, attrs:, by:, now:)
      values, problems = Input.call(attrs)
      return Input.refuse(problems) if problems.any?

      DeviceLoan.transaction(requires_new: true) do
        Result.ok(loan: open!(model: values[:model], serial: values[:serial], patient_id: patient.id, health_unit_id: location.health_unit_id,
                              by: by, now: now))
      end
    rescue ActiveRecord::RecordNotUnique => e
      serial_in_use(e)
    end

    # O empréstimo ativo novo (também o da troca) e o evento; dentro da transação de quem chama.
    def open!(model:, serial:, patient_id:, health_unit_id:, by:, now:)
      loan = DeviceLoan.create!(device_model: model, serial_number: serial, patient_id: patient_id, health_unit_id: health_unit_id,
                                term_accepted_at: now, loaned_at: now, created_by_user: by)
      DomainEvents.publish("device_loan.changed", device_loan_id: loan.id, status: loan.status, user_id: by.id)
      loan
    end

    def serial_in_use(error)
      raise error unless error.message.include?(DeviceLoan::ACTIVE_SERIAL_INDEX)

      Result.fail(:serial_in_use, details: { path: "serial_number" })
    end
  end
end
