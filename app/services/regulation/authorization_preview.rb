# Prévia da autorização (módulo 26b; contrato §4; Q13; Valor 11): o corpo de
# GET /regulation/requests/:id/authorization_preview, pelas mesmas regras do
# CareRegulation::Authorize (Regulation::AuthorizationTerms), sem trava e sem
# gravar. Na reautorização depois da 1ª falta, a reserva viva do pedido na
# mesma linha passa à autorização nova (transfer!): a prévia mostra o valor
# dela e o teto como atendido (N-n6).
#
#   { financing, financing_default, faec_program,
#     fpo_line: { id, level, code, amount_cents, complement_cents_per_unit } | null,
#     balance_cents, reserved_cents, ceiling_applies, ceiling_ok, numbered, fifth_digit }
#
# Nada do laudo, do CID nem do paciente.
module Regulation
  module AuthorizationPreview
    module_function

    # -> Result.ok(preview: Hash) | fail(:invalid_transition | :invalid_offer) |
    # fail(:invalid_request, details: { path: })
    def call(request:, offer:, financing:, faec_program:, today:)
      return Result.fail(:invalid_transition) unless request.status == "pending" && !request.state_regulated
      return Result.fail(:invalid_offer) unless CareRegulation::Authorize.offer_open?(offer, request, today)

      terms = AuthorizationTerms.call(request: request, offer: offer, moment: RegulationApacSetting.current.authorization_moment,
                                      financing: financing, faec_program: faec_program, require_budget_source: false)
      return terms if terms.is_a?(Result)

      line = AuthorizationTerms.line(terms, offer.care_provider)
      live = Reservations.live_for(request).first
      transfer = line && live&.fpo_line_id == line.id
      cents = if transfer then live.cents
              elsif line then AuthorizationTerms.cents(terms, line)
              end
      balance = line && Reservations.balance(line)
      ok = !terms.ceiling_applies || (line.present? && (transfer || balance >= cents))

      Result.ok(preview: { financing: terms.financing, financing_default: terms.financing_default,
                           faec_program: terms.faec_program, fpo_line: line && line_json(line), balance_cents: balance,
                           reserved_cents: cents, ceiling_applies: terms.ceiling_applies, ceiling_ok: ok,
                           numbered: terms.numbered?, fifth_digit: terms.fifth_digit })
    end

    def line_json(line)
      { id: line.id, level: line.level, code: line.code, amount_cents: line.amount_cents,
        complement_cents_per_unit: line.complement_cents_per_unit }
    end

    private_class_method :line_json
  end
end
