# Perda do aparelho (módulo 27; contrato §5): `lost`, com o boletim de
# ocorrência (`Supplies::Catalog::POLICE_REPORT`, cifrado), `returned_at` e a
# unidade do local do registro (Q27; DeviceLoans::Finish). O boletim nunca volta no Result, no evento nem no log.
module DeviceLoans
  module ReportLoss
    module_function

    # -> Result.ok(loan:) | fail(:invalid_police_report) | fail(:expected_version_required) | fail(:device_loan_changed)
    def call(loan:, location:, police_report_number:, expected_version:, by:, now:)
      unless police_report_number.is_a?(String) && police_report_number.match?(Supplies::Catalog::POLICE_REPORT)
        return Input.refuse([ Input.problem("police_report_number", :invalid_police_report) ])
      end
      return Input.expected_version_required unless expected_version.is_a?(Integer)

      DeviceLoan.transaction(requires_new: true) do
        locked = Finish.lock(loan, expected_version) or next Finish.changed

        Result.ok(loan: Finish.end!(locked, status: "lost", location: location, by: by, now: now, police_report_number: police_report_number))
      end
    end
  end
end
