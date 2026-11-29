# O fim do empréstimo (devolução, troca e perda; módulo 27; rulings N11): o
# empréstimo travado (FOR UPDATE), só o ATIVO e só na versão que o cliente viu
# (senão 409 `device_loan_changed`, inclusive o já encerrado). O fim grava a
# situação, `returned_at` (o fim do empréstimo, nos três), a unidade do local
# do ato (`closed_health_unit_id`, Q27: pode ser outra que não a de origem) e
# a versão seguinte,
# e publica `device_loan.changed` só com ids e a situação. Quem chama abre a
# transação.
module DeviceLoans
  module Finish
    module_function

    # -> DeviceLoan travado | nil
    def lock(loan, expected_version)
      locked = DeviceLoan.lock.find(loan.id)
      locked if locked.active? && locked.version == expected_version
    end

    def end!(loan, status:, location:, by:, now:, **changes)
      loan.update!(status: status, returned_at: now, closed_health_unit_id: location.health_unit_id, version: loan.version + 1, **changes)
      DomainEvents.publish("device_loan.changed", device_loan_id: loan.id, status: status, user_id: by.id)
      loan
    end

    def changed = Result.fail(:device_loan_changed)
  end
end
