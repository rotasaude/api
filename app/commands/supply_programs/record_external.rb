# Inscrição pela farmácia com o laudo externo (módulo 27; contrato §3; Task 10;
# Review Focus 4). `attrs`: `program`, `cid10` (da release ativa e do
# programa), `profile`, `preferred_unit_id` (unidade ativa), `valid_until`
# (`> hoje` e `<= hoje >> EXTERNAL_MAX_MONTHS`, senão `invalid_validity`) e
# `external_report` (ExternalReport). A cota sai das `rules` (Quota.compute,
# sem exceção: a exceção é da consulta). As recusas de validação voltam todas
# de uma vez (`error`/`path` da primeira e `problems`), só com o path.
#
# Trava o paciente e, depois, as inscrições dele por id (a ordem do
# SupplyPrograms::Materialize; a Task 11 segue a mesma). Sob a trava: ativa do
# programa → `enrollment_exists` (409); `inactive` do programa → reativa (CID,
# perfil, cota, validade, unidade e laudo novos, `activated_at` agora, `version`
# + 1, A16; a `origin` fica; `renewed_in_consultation_id` volta a nulo, porque
# a renovação agora é do laudo; evento `renewed`); senão cria `origin:
# external_report` (evento `opened`). A gravação roda num savepoint: outra ativa
# no índice único parcial (a consulta, por exemplo) → `enrollment_exists`, e
# nada fica gravado. Um supply_enrollment_events, um evento de domínio (só ids)
# e a trilha nominal da farmácia (Pharmacy::Trail), só no sucesso.
module SupplyPrograms
  module RecordExternal
    KEYS = %w[program cid10 profile preferred_unit_id valid_until external_report].freeze
    UUID = DraftInput::UUID
    DATE = DraftInput::DATE
    ORIGIN = "external_report".freeze

    class Refused < StandardError
      attr_reader :result

      def initialize(result)
        @result = result
        super("external enrollment refused")
      end
    end

    module_function

    # -> Result.ok(enrollment:) | fail(<primeiro erro>, details: { path:, problems: }) | fail(:enrollment_exists, details: { path: })
    def call(patient:, attrs:, by:, rules:, now: Time.current)
      today = now.in_time_zone.to_date
      values, problems = parse(attrs, today)
      return failure(problems) if problems.any?

      quotas = Quota.compute(program: values[:program], profile: values[:profile], rules: (rules || {}).fetch(values[:program], []))
      ApplicationRecord.transaction(requires_new: true) { write(patient, values.merge(quotas: quotas), by, now) }
    rescue Refused => e
      e.result
    end

    def parse(attrs, today)
      return [ {}, [ problem("program", :invalid_request) ] ] unless attrs.is_a?(Hash)

      attrs = attrs.to_h.transform_keys(&:to_s)
      problems = (attrs.keys - KEYS).map { |key| problem(key.to_s[0, 64], :invalid_request) }
      program = attrs["program"]
      problems << problem("program", :invalid_request) unless Supplies::Catalog::PROGRAMS.include?(program)

      cid10 = ClinicalTerms.cid10_code(attrs["cid10"])
      if cid10.nil? || cid10 == :invalid
        problems << problem("cid10", :invalid_cid10)
      elsif Supplies::Catalog::PROGRAMS.include?(program) && !Programs.cid_allowed?(program, cid10)
        problems << problem("cid10", :cid_not_in_program)
      end

      profile = {}
      if Supplies::Catalog::PROGRAMS.include?(program)
        profile, found = Profile.parse(program, attrs["profile"], prefix: "profile")
        problems.concat(found)
      end

      unit_id = attrs["preferred_unit_id"]
      unit = unit_id.is_a?(String) && unit_id.match?(UUID) ? HealthUnit.find_by(id: unit_id, active: true) : nil
      problems << problem("preferred_unit_id", :invalid_request) unless unit

      valid_until = date(attrs["valid_until"])
      problems << problem("valid_until", :invalid_validity) unless valid_until && valid_until > today && valid_until <= today >> Supplies::Catalog::EXTERNAL_MAX_MONTHS

      report, found = ExternalReport.parse(attrs["external_report"], today: today)
      problems.concat(found)

      [ { program: program, cid10: cid10, profile: profile, preferred_unit_id: unit&.id, valid_until: valid_until, external_report: report }, problems ]
    end

    def write(patient, values, by, now)
      Patient.lock.find(patient.id)
      SupplyEnrollment.where(patient_id: patient.id).order(:id).lock.pluck(:id)
      same = SupplyEnrollment.where(patient_id: patient.id, program: values[:program])
      raise Refused, exists if same.where(status: "active").exists?

      inactive = same.where(status: "inactive").order(activated_at: :desc, id: :desc).first
      enrollment, kind = SupplyEnrollment.transaction(requires_new: true) do
        inactive ? [ reactivate!(inactive, values, now), "renewed" ] : [ open!(patient, values, by, now), "opened" ]
      end
      SupplyEnrollmentEvent.create!(supply_enrollment: enrollment, kind: kind, origin: ORIGIN, user: by, at: now)
      DomainEvents.publish("supply_enrollment.#{kind}", supply_enrollment_id: enrollment.id, consultation_id: nil, user_id: by.id)
      Pharmacy::Trail.person_viewed!(user: by, patient_id: patient.id)
      Result.ok(enrollment: enrollment)
    rescue ActiveRecord::RecordNotUnique => e
      raise unless e.message.include?(Materialize::UNIQUE_ACTIVE)

      raise Refused, exists
    end

    def open!(patient, values, by, now)
      SupplyEnrollment.create!(patient: patient, program: values[:program], status: "active", origin: ORIGIN, opened_by_user: by, activated_at: now,
                               **clinical(values))
    end

    def reactivate!(enrollment, values, now)
      enrollment.update!(status: "active", activated_at: now, version: enrollment.version + 1, override_reason: nil, renewed_in_consultation_id: nil,
                         **clinical(values))
      enrollment
    end

    def clinical(values) = values.slice(:cid10, :profile, :valid_until, :quotas, :preferred_unit_id, :external_report)

    def date(value)
      value.is_a?(String) && value.match?(DATE) ? Date.iso8601(value) : nil
    rescue Date::Error
      nil
    end

    def exists = Result.fail(:enrollment_exists, details: { path: "program" })
    def problem(path, error) = { path: path, error: error.to_s }

    def failure(problems)
      first = problems.first
      Result.fail(first[:error].to_sym, details: { path: first[:path], problems: problems })
    end

    private_class_method :parse, :write, :open!, :reactivate!, :clinical, :date, :exists, :problem, :failure
  end
end
