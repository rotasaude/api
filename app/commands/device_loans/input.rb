# A entrada comum do empréstimo e da troca de aparelho (módulo 27; contrato
# §5): o modelo (existente e ATIVO), o número de série (`Supplies::Catalog::
# SERIAL`) e o termo de comodato aceito (`true`, nada mais). Todas as recusas
# voltam de uma vez: `error`/`path` da primeira e `problems: [{ path, error }]`.
module DeviceLoans
  module Input
    UUID = /\A\h{8}-\h{4}-\h{4}-\h{4}-\h{12}\z/

    module_function

    # -> [{ model:, serial: }, problems]
    def call(attrs)
      attrs = attrs.is_a?(Hash) ? attrs.to_h.transform_keys(&:to_s) : {}
      problems = []
      raw = attrs["device_model_id"]
      model = raw.is_a?(String) && raw.match?(UUID) ? DeviceModel.find_by(id: raw) : nil
      if model.nil? then problems << problem("device_model_id", :invalid_request)
      elsif !model.active then problems << problem("device_model_id", :device_model_inactive)
      end
      serial = attrs["serial_number"]
      problems << problem("serial_number", :invalid_serial) unless serial.is_a?(String) && serial.match?(Supplies::Catalog::SERIAL)
      problems << problem("term_accepted", :term_required) unless attrs["term_accepted"] == true
      [ { model: model, serial: serial }, problems ]
    end

    def problem(path, error) = { path: path, error: error.to_s }

    def refuse(problems)
      first = problems.first
      Result.fail(first[:error].to_sym, details: { path: first[:path], problems: problems })
    end

    def expected_version_required = refuse([ problem("expected_version", :expected_version_required) ])
  end
end
