# Encerramento da OCI pela regulação (módulo 26b; Task 11; contrato §6; Q7,
# Q23, Q41, Q42): POST /regulation/requests/:id/oci_close.
#   - `outcome` em OCI_OUTCOMES e `exit_reason` de oci_exit_reasons.yml
#     (código pontuado, "1.1", gravado como veio; a conversão para as 2
#     posições do apa_motsaida é da remessa, Task 12) — obrigatório nos dois
#     (Q23);
#   - `concluded`: ao menos OCI_MIN_SECONDARIES secundários realizados
#     (oci_needs_two_secondaries) e um deles em oci_consultation_codes.yml
#     (oci_needs_consultation). Vai na remessa APAC da competência do
#     encerramento (Task 12); a reserva fica (o valor foi usado) e os
#     secundários seguem fora do BPA-I;
#   - `not_concluded`: devolve a reserva viva (Regulation::Reservations.release!);
#     o que foi feito segue em BPA-I (Portaria SAES 1.640/2024, art. 15; Q42:
#     os ligados a ela não ocupam vaga de outra OCI ativa).
#   Nos dois, Regulation::OciRecalculation (todo realizado do paciente com os
#   códigos dos secundários, em competência aberta: a simulação de vagas pode
#   mover vagas entre validades).
# Grava oci_outcome, oci_exit_reason e oci_closed_at; a situação do pedido não
# muda (nenhum andamento novo); sobe a versão e publica oci.closed
# (regulation_request_id, user_id). A OCI vencida também se encerra aqui (a
# validade não é conferida).
#
# Encerrável: OCI em andamento (PerformedLink.open_request?: authorized,
# scheduled ou completed, não encerrada), não regulada pelo estado, com
# autorização vigente viva (issued ou awaiting_review); senão
# invalid_transition. Trava o pedido (Decide::LOCK) antes de ler os
# realizados (quem marca — PerformedLink e MarkPerformed — trava o pedido
# antes). Nenhuma recusa depois de uma escrita (Q9).
module Regulation
  module CloseOci
    EXIT_REASONS_PATH = Rails.root.join("config/regulation/oci_exit_reasons.yml")

    module_function

    # -> Result.ok(request:) | fail(:invalid_request, details: { path: }) |
    # fail(:stale_version | :invalid_transition | :oci_needs_two_secondaries | :oci_needs_consultation)
    def call(request:, outcome:, exit_reason:, version:, by:, now: Time.current)
      return invalid("outcome") unless outcome.is_a?(String) && ApacCatalog::OCI_OUTCOMES.include?(outcome)
      return invalid("exit_reason") unless exit_reason.is_a?(String) && exit_reasons.include?(exit_reason)
      return invalid("version") unless version.is_a?(Integer)

      ApplicationRecord.transaction(requires_new: true) do
        request.lock!(CareRegulation::Decide::LOCK)
        request.authorizations.reload
        next Result.fail(:stale_version) if version != request.version
        next Result.fail(:invalid_transition) unless closable?(request)

        refusal = outcome == "concluded" ? conclusion_refusal(request) : nil
        next refusal if refusal

        request.update!(oci_outcome: outcome, oci_exit_reason: exit_reason, oci_closed_at: now, version: request.version + 1)
        Reservations.release!(request: request, now: now) if outcome == "not_concluded"
        OciRecalculation.call(request)
        DomainEvents.publish("oci.closed", regulation_request_id: request.id, user_id: by.id)
        Result.ok(request: request)
      end
    end

    def exit_reasons
      @exit_reasons ||= YAML.safe_load_file(EXIT_REASONS_PATH).fetch("reasons").map { |row| row.fetch("code") }.to_set.freeze
    end

    def closable?(request)
      request.authorization_kind == "oci" && !request.state_regulated && PerformedLink.open_request?(request) &&
        !PerformedLink.live_authorization(request).nil?
    end

    # Os secundários realizados (sob a trava do pedido) | nil quando bastam.
    def conclusion_refusal(request)
      done = RegulationRequestedProcedure.secondary.where(regulation_request_id: request.id).where.not(performed_at: nil).pluck(:sigtap_code)
      return Result.fail(:oci_needs_two_secondaries) if done.size < ApacCatalog::OCI_MIN_SECONDARIES
      return Result.fail(:oci_needs_consultation) unless done.any? { |code| consultations.include?(code) }

      nil
    end

    def consultations
      @consultations ||= YAML.safe_load_file(LaudoRules::OCI_CONSULTATIONS_PATH).fetch("codes").map { |row| row.fetch("code") }.to_set.freeze
    end

    def invalid(path) = Result.fail(:invalid_request, details: { path: path })
    private_class_method :closable?, :conclusion_refusal, :consultations, :invalid
  end
end
