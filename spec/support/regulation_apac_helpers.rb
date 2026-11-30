require Rails.root.join("lib/sigtap_sample").to_s

# Módulo 26b (regulação por laudo: APAC, OCI e AIH): a cidade da regulação
# (RegulationHelpers#regulation_city!) com a SIGTAP de faturamento do recorte
# (SigtapSample, pelo caminho real: Terminology::Import) e o interruptor
# `care_regulation_apac`. Os códigos do 26b no recorte (SigtapSample::APAC_CODES,
# valores reais da 202611): só APAC `0305010107`, só AIH `0407030026`, AIH +
# APAC sem BPA `0409050083`, a OCI `0901010014` com os secundários compatíveis
# (`0204030030`, `0205020097`, a consulta `0301010072` e a teleconsulta
# `0301010307`). Tudo avaliado só na chamada.
module RegulationApacHelpers
  # Liga care_regulation_apac (enabled: false → desligado; o 26a segue ligado).
  def apac_city!(enabled: true)
    apac_sigtap!
    city = regulation_city!
    Platform::Features.set!(city: city, key: Regulation::ApacGate::KEY, enabled: enabled, maintainer: ledi_maintainer!)
    CityCatalog.reset_cache!
    city
  end

  # As releases SIGTAP da competência do dia e da antiga (ExamHelpers::OLD_SIGTAP_COMPETENCE,
  # para pedido datado no passado) com o recorte inteiro do SigtapSample, faturamento
  # incluído (financiamento, compatibilidades, habilitações). A SIGTAP ativa é
  # imutável: chame antes de regulation_city!/exam_city!/billing_city!.
  def apac_sigtap!(competences = [ Time.zone.today.strftime("%Y%m"), ExamHelpers::OLD_SIGTAP_COMPETENCE ])
    Array(competences).map do |competence|
      existing = TerminologyRelease.active.find_by(kind: "sigtap", version: competence)
      if existing
        raise "apac_sigtap! depois de regulation_city!/exam_city!/billing_city!: chame antes" unless
          SigtapProcedureCompatibility.exists?(release_id: existing.id, principal_code: "0901010014")

        next existing
      end
      result = Dir.mktmpdir do |dir|
        Terminology::Import.call(kind: "sigtap", version: competence, path: SigtapSample.write_to(dir, competence: competence),
                                 by: "rspec")
      end
      raise "SIGTAP do 26b recusada: #{result.reason}" if result.failure?

      result.payload[:release]
    end
  end

  # Release SIGTAP ativa de competência própria, montada à mão para os casos que
  # o recorte não tem (só AIH especial, grupo 05, compatibilidade de tipo 5),
  # com o financiamento MAC (a SIGTAP de faturamento do interruptor).
  # procedures: { código => [nome, instrumentos] }; compatibilities:
  # [[principal, registro, secundário, registro, tipo]]. Use `on:` na competência.
  def apac_release!(competence, procedures:, compatibilities: [])
    release = TerminologyRelease.create!(kind: "sigtap", version: competence, source_sha256: "b" * 64, imported_by: "rspec",
                                         imported_at: Time.current, status: "importing")
    procedures.each do |code, (name, instruments)|
      SigtapProcedure.create!(release: release, code: code, name: name)
      instruments.each do |reg|
        SigtapProcedureInstrument.create!(release: release, procedure_code: code, instrument_code: reg,
                                          instrument_name: SigtapSample::REGISTRIES.fetch(reg))
      end
    end
    # Com financiamento: a release conta como SIGTAP de faturamento (Terminology::SigtapBilling.loaded?).
    SigtapFinancing.create!(release: release, code: "06", name: SigtapSample::FINANCINGS.fetch("06"))
    compatibilities.each do |principal, principal_reg, secondary, secondary_reg, type|
      SigtapProcedureCompatibility.create!(release: release, principal_code: principal, principal_instrument_code: principal_reg,
                                           secondary_code: secondary, secondary_instrument_code: secondary_reg,
                                           compatibility_type: type, max_quantity: 1)
    end
    release.update!(status: "active", activated_at: Time.current)
    release
  end
end

RSpec.configure { |c| c.include RegulationApacHelpers }
