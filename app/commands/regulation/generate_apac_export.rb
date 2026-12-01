# Gera a remessa APAC de uma unidade própria numa competência (módulo 26b;
# Task 12; contrato §7; Q10, Q23, Q36, Q41, Q43): POST /regulation/apac_exports.
# Quem chama confere o papel (municipal_admin ou billing_clerk) e o step-up.
#
# Recusas, nesta ordem, nada gravado (Q9):
#   - `competence` AAAAMM → invalid_request path competence;
#   - unidade sem prestador `own` → not_own_provider (path health_unit_id);
#   - sem BillingSetting (o cabeçalho), sem IBGE no CityProfile (UF, município
#     e apa_codemis) ou unidade sem CNES → settings_missing (Q36: nunca 500);
#   - nenhuma APAC (Regulation::ApacRemittance) → nothing_to_export, com as
#     deixadas de fora em `skipped` ([{ authorization_id, reason }], Q46).
# A APAC que não pode ser escrita nunca derruba a remessa (nunca 500): sai do
# arquivo e vai a `skipped`.
# Numa transação, com a unidade travada (FOR NO KEY UPDATE: serializa duas
# gerações da mesma unidade), versão = última da (unidade, competência) + 1; o
# arquivo (Regulation::ApacFile) cifrado com a chave da cidade, o SHA-256 dos
# bytes e o LAYOUT_VERSION; na mesma transação, as ligações do que cada APAC
# contou (ApacExportLink, Q52: só INSERT, ids e unidades). Só acréscimo
# (trigger). Publica
# apac_export.generated (apac_export_id, user_id). O conteúdo nunca em log,
# evento nem Result.
module Regulation
  module GenerateApacExport
    COMPETENCE = /\A\d{4}(0[1-9]|1[0-2])\z/
    LOCK = "FOR NO KEY UPDATE".freeze

    module_function

    # -> Result.ok(export:, amount_cents:, skipped:) | fail(:invalid_request, details: { path: }) |
    # fail(:not_own_provider, details: { path: "health_unit_id" }) | fail(:settings_missing) |
    # fail(:nothing_to_export, details: { skipped: })
    def call(health_unit:, competence:, by:, now: Time.current)
      return Result.fail(:invalid_request, details: { path: "competence" }) unless competence.is_a?(String) && competence.match?(COMPETENCE)

      provider = CareProvider.find_by(health_unit_id: health_unit.id, kind: "own")
      return Result.fail(:not_own_provider, details: { path: "health_unit_id" }) unless provider

      settings = BillingSetting.current
      ibge = CityProfile.current&.ibge_code
      return Result.fail(:settings_missing) if settings.nil? || ibge.blank? || health_unit.cnes.blank?

      today = now.in_time_zone.to_date
      ApplicationRecord.transaction(requires_new: true) do
        unit = HealthUnit.lock(LOCK).find(health_unit.id)
        selection = ApacRemittance.build(unit: unit, provider: provider, competence: competence, ibge: ibge, today: today)
        skipped = selection.skipped
        next Result.fail(:nothing_to_export, details: { skipped: skipped }) if selection.apacs.empty?

        header = ApacFile::Header.new(competence: competence, origin_name: settings.origin_name, origin_acronym: settings.origin_acronym,
                                      origin_cnpj: settings.origin_cnpj, destination_body: settings.destination_body,
                                      management: settings.management, generated_on: today)
        built = ApacFile.build(header: header, apacs: selection.apacs)
        version = ApacExport.where(health_unit_id: unit.id, competence: competence).maximum(:version).to_i + 1
        export = ApacExport.create!(health_unit: unit, competence: competence, file: built.bytes.dup.force_encoding(Encoding::UTF_8),
                                    sha256: Digest::SHA256.hexdigest(built.bytes), layout_version: ApacFile::LAYOUT_VERSION,
                                    apacs: built.apacs, version: version, generated_by_user: by, generated_at: now)
        ApacExportLink.insert_all!(selection.links.map { |link| link.merge(apac_export_id: export.id) }) if selection.links.any?
        DomainEvents.publish("apac_export.generated", apac_export_id: export.id, user_id: by.id)
        Result.ok(export: export, amount_cents: built.amount_cents, skipped: skipped)
      end
    end
  end
end
