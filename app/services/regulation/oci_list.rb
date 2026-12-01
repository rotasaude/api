# A lista das OCIs em andamento da regulação (módulo 26b; Task 11; contrato
# §6; Q7, Q21): GET /regulation/oci. OCI aberta = pedido `oci` em andamento
# (PerformedLink.open_request?: authorized, scheduled ou completed, não
# encerrado), não regulado pelo estado, com autorização vigente viva (a
# última não liberada, issued ou awaiting_review, com início de validade) —
# o filtro todo em SQL, para a página sair certa. Ordem `requested_at ASC,
# id ASC`, cursor CareRegulation::Cursor.encode_page.
#
# Item: { id, request_ref, target_name, care_provider: { id, name },
#   authorization_number (nulo à espera da revisão), valid_until_competence,
#   secondaries: [{ id, sigtap_code, name (SIGTAP de hoje, release_for),
#   performed_at }], days_open, oncology_alert, expired, version } —
#   - days_open: dias corridos desde o 1º procedimento realizado (nulo sem
#     nenhum, Q7);
#   - oncology_alert: principal em oci_oncology.yml (Q21) e days_open >
#     ONCOLOGY_ALERT_DAYS (25) — o alarme acende no 26º dia;
#   - expired: hoje depois de valid_until_competence; a vencida entra no
#     alarme e a regulação a encerra (Regulation::CloseOci);
#   - version: a do pedido (a marca e o encerramento a pedem).
# Sem laudo, CID, justificativa nem paciente (contrato §11): sem trilha.
# O alarme é calculado na leitura: não há job.
module Regulation
  module OciList
    ONCOLOGY_PATH = Rails.root.join("config/regulation/oci_oncology.yml")

    module_function

    # -> { items:, next_before: } | levanta CareRegulation::Cursor::Invalid.
    def page(before:, limit:, today:)
      scope = open_scope
      if before
        requested_at, id = CareRegulation::Cursor.decode_page(before)
        scope = scope.where("(regulation_requests.requested_at, regulation_requests.id) > (?::timestamptz, ?::uuid)",
                            requested_at.utc.iso8601(6), id)
      end
      fetched = scope.order(:requested_at, :id).limit(limit + 1)
                     .preload(:requested_procedures, authorizations: { care_offer: :care_provider }).to_a
      rows = fetched.first(limit)
      next_before = CareRegulation::Cursor.encode_page(rows.last.requested_at, rows.last.id) if fetched.size > limit
      codes = rows.flat_map { |row| row.requested_procedures.map { |procedure| [ "procedure", procedure.sigtap_code ] } }.uniq
      names = codes.any? ? CareRegulation::Targets.names_for(codes, on: today) : {}
      { items: rows.map { |row| item(row, today, names) }, next_before: next_before }
    end

    def open_scope
      RegulationRequest.where(authorization_kind: "oci", oci_outcome: nil, status: PerformedLink::LINKABLE_STATUSES, state_regulated: false)
                       .where(<<~SQL.squish, PerformedLink::LINKABLE_STAGES)
                         EXISTS (SELECT 1 FROM regulation_authorizations live
                                 WHERE live.regulation_request_id = regulation_requests.id
                                   AND live.released_at IS NULL AND live.stage IN (?) AND live.valid_from_competence IS NOT NULL
                                   AND NOT EXISTS (SELECT 1 FROM regulation_authorizations newer
                                                   WHERE newer.regulation_request_id = live.regulation_request_id
                                                     AND newer.released_at IS NULL
                                                     AND (newer.created_at, newer.id) > (live.created_at, live.id)))
                       SQL
    end

    def item(request, today, names)
      authorization = PerformedLink.live_authorization(request)
      provider = authorization.care_offer.care_provider
      rows = request.requested_procedures.to_a
      principal = rows.find { |row| row.role == "principal" }&.sigtap_code || request.target_code
      first = rows.filter_map(&:performed_at).min
      days = first && (today - first).to_i
      until_competence = authorization.valid_until_competence
      { id: request.id, request_ref: RndsJson.request_ref(request.id), target_name: request.target_name,
        care_provider: { id: provider.id, name: provider.name }, authorization_number: authorization.number,
        valid_until_competence: until_competence,
        secondaries: rows.select { |row| row.role == "secondary" }.map do |row|
          { id: row.id, sigtap_code: row.sigtap_code, name: names[[ "procedure", row.sigtap_code ]], performed_at: row.performed_at&.iso8601 }
        end,
        days_open: days, oncology_alert: oncology.include?(principal) && !days.nil? && days > ApacCatalog::ONCOLOGY_ALERT_DAYS,
        expired: !until_competence.nil? && today.strftime("%Y%m") > until_competence, version: request.version }
    end

    def oncology
      @oncology ||= YAML.safe_load_file(ONCOLOGY_PATH).fetch("codes").map { |row| row.fetch("code") }.to_set.freeze
    end

    private_class_method :open_scope, :item, :oncology
  end
end
