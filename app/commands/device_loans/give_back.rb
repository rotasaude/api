# O paciente devolve o aparelho (módulo 27; contrato §5): `returned`, com
# `returned_at` (DeviceLoans::Finish). Versão diferente ou empréstimo já
# encerrado → 409 `device_loan_changed`.
module DeviceLoans
  module GiveBack
    module_function

    # -> Result.ok(loan:) | fail(:expected_version_required) | fail(:device_loan_changed)
    def call(loan:, expected_version:, by:, now:)
      return Input.expected_version_required unless expected_version.is_a?(Integer)

      DeviceLoan.transaction(requires_new: true) do
        locked = Finish.lock(loan, expected_version) or next Finish.changed

        Result.ok(loan: Finish.end!(locked, status: "returned", by: by, now: now))
      end
    end
  end
end
