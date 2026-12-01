# Marca à mão do procedimento solicitado realizado (módulo 26b; Task 11;
# contrato §6; Q9, Q10, Q40): POST /regulation/requests/:id/procedures/:pid/performed
# { performed_at, version } — o andamento da OCI (e da APAC/AIH de prestador
# externo) que não passa pelo prontuário da rede própria.
#   - Só pedido em andamento (PerformedLink.open_request?), não regulado pelo
#     estado, com autorização vigente viva (issued ou awaiting_review): `oci`
#     de qualquer prestador; `apac`/`aih` só de prestador não `own` (na rede
#     própria o prontuário liga, Billing::Record). Na OCI, só secundário (o
#     principal 09 é o pacote). Já realizado — à mão ou ligado pelo
#     prontuário — → invalid_transition.
#   - `performed_at` (AAAA-MM-DD): até hoje (fuso da cidade) e na validade da
#     autorização (competência de valid_from até valid_until; nulo = aberta,
#     AIH) → senão invalid_request path performed_at.
#   - Grava performed_at, performed_source `manual` e performed_by_user_id; e
#     PerformedLink.performed! — a reserva viva migra para a competência do
#     realizado (Reservations.move!, Q9/Q40) e o principal da AIH fecha a
#     validade. Sobe a versão do pedido; sem evento de domínio.
# Travas: pedido (Decide::LOCK) → solicitado → reserva → linha (a ordem do
# PerformedLink). Nenhuma recusa depois de uma escrita (Q9).
module Regulation
  module MarkPerformed
    DATE = /\A\d{4}-\d{2}-\d{2}\z/

    module_function

    # -> Result.ok(request:) | fail(:invalid_request, details: { path: }) | fail(:stale_version | :invalid_transition)
    def call(request:, procedure:, performed_at:, version:, by:, today: Time.zone.today)
      on = date(performed_at)
      return invalid("performed_at") unless on && on <= today
      return invalid("version") unless version.is_a?(Integer)

      ApplicationRecord.transaction(requires_new: true) do
        request.lock!(CareRegulation::Decide::LOCK)
        request.authorizations.reload
        procedure.lock!
        next Result.fail(:stale_version) if version != request.version

        authorization = markable(request, procedure)
        next Result.fail(:invalid_transition) unless authorization
        next invalid("performed_at") unless within?(authorization, on)

        procedure.update!(performed_at: on, performed_source: "manual", performed_by_user_id: by.id)
        PerformedLink.performed!(procedure, authorization: authorization)
        request.update!(version: request.version + 1)
        Result.ok(request: request)
      end
    end

    # A autorização viva quando o solicitado pode ser marcado à mão | nil.
    def markable(request, procedure)
      return nil unless procedure.regulation_request_id == request.id && procedure.performed_at.nil?
      return nil if request.state_regulated || !PerformedLink.open_request?(request)
      return nil if request.authorization_kind == "oci" && procedure.role != "secondary"

      authorization = PerformedLink.live_authorization(request)
      return nil unless authorization
      return nil if request.authorization_kind != "oci" && authorization.care_offer.care_provider.kind == "own"

      authorization
    end

    def within?(authorization, on)
      competence = on.strftime("%Y%m")
      competence >= authorization.valid_from_competence &&
        (authorization.valid_until_competence.nil? || competence <= authorization.valid_until_competence)
    end

    def date(value)
      return nil unless value.is_a?(String) && value.match?(DATE)

      Date.iso8601(value)
    rescue Date::Error
      nil
    end

    def invalid(path) = Result.fail(:invalid_request, details: { path: path })
    private_class_method :markable, :within?, :date, :invalid
  end
end
