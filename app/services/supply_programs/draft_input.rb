# O bloco `supply_programs` do rascunho da consulta (módulo 27; contrato §3;
# Valor 5, D4; Q7): até 4 linhas `open | renew | close`, só na consulta
# `general` e só de médico (225*) ou enfermeiro (2235*). `open`/`renew` levam
# CID-10 (da release ativa e do programa), perfil, validade (3 a 12 meses de
# `on`), unidade ativa e, opcional, `quota_overrides` com `override_reason`
# (10 a 500); `renew`/`close` levam a inscrição do paciente, não encerrada.
# Uma linha por programa; abrir (ou renovar) com OUTRA ativa do programa →
# `enrollment_exists`. Cada linha sai com a `quotas` calculada pelas `rules`
# (Quota.compute; a do cliente é ignorada). Também é a revalidação da
# finalização (Materialize), com as regras de agora. A recusa leva só o
# `path` (`supply_programs[i].<campo>`), nunca o valor (dado clínico).
module SupplyPrograms
  module DraftInput
    ROOT = "supply_programs".freeze
    MAX_LINES = 4
    UUID = /\A\h{8}-\h{4}-\h{4}-\h{4}-\h{12}\z/
    DATE = /\A\d{4}-\d{2}-\d{2}\z/
    REASON = (10..500)
    OPEN_KEYS = %w[action program cid10 profile valid_until preferred_unit_id quota_overrides override_reason quotas].freeze
    KEYS = { "open" => OPEN_KEYS, "renew" => OPEN_KEYS + %w[enrollment_id], "close" => %w[action program enrollment_id quotas] }.freeze

    class Refused < StandardError
      attr_reader :reason, :path

      def initialize(reason, path)
        @reason = reason
        @path = path
        super(reason.to_s)
      end
    end

    module_function

    # As regras ativas por programa, lidas FORA da transação de quem chama.
    def active_rules = SupplyQuotaRule.active.order(:program, :position, :id).to_a.group_by(&:program)

    # -> Result.ok(items: [linha]) | Result.fail(<erro>, details: { path: })
    def call(raw, consultation:, rules:, on:)
      refuse!(:invalid_request, ROOT) unless consultation.kind == "general"
      refuse!(:invalid_request, ROOT) unless raw.is_a?(Array) && raw.size <= MAX_LINES
      refuse!(:enroller_not_allowed, ROOT) if raw.any? && !enroller?(consultation.cbo_code)

      seen = []
      items = raw.each_with_index.map do |line, index|
        line(line, "#{ROOT}[#{index}]", seen, consultation: consultation, rules: rules || {}, on: on)
      end
      Result.ok(items: items)
    rescue Refused => e
      Result.fail(e.reason, details: { path: e.path })
    end

    def enroller?(cbo) = Supplies::Catalog::ENROLLER_CBO_PREFIXES.any? { |prefix| cbo.to_s.start_with?(prefix) }

    def line(line, prefix, seen, consultation:, rules:, on:)
      refuse!(:invalid_request, prefix) unless line.is_a?(Hash)

      line = line.deep_stringify_keys
      action = line["action"]
      refuse!(:invalid_request, "#{prefix}.action") unless KEYS.key?(action)
      (line.keys - KEYS[action]).each { |key| refuse!(:invalid_request, "#{prefix}.#{key.to_s[0, 64]}") }

      enrollment = action == "open" ? nil : enrollment!(line["enrollment_id"], consultation, prefix)
      program = program!(line, enrollment, prefix)
      refuse!(:invalid_request, "#{prefix}.program") if seen.include?(program)
      seen << program
      return { "action" => "close", "program" => program, "enrollment_id" => enrollment.id } if action == "close"

      others = SupplyEnrollment.where(patient_id: consultation.patient_id, program: program, status: "active")
      others = others.where.not(id: enrollment.id) if enrollment
      refuse!(:enrollment_exists, "#{prefix}.program") if others.exists?

      opening(line, action, program, enrollment, prefix, rules: rules, on: on)
    end

    def enrollment!(id, consultation, prefix)
      enrollment = id.is_a?(String) && id.match?(UUID) ? SupplyEnrollment.find_by(id: id, patient_id: consultation.patient_id) : nil
      refuse!(:not_found, "#{prefix}.enrollment_id") unless enrollment
      refuse!(:enrollment_not_active, "#{prefix}.enrollment_id") if enrollment.status == "closed"
      enrollment
    end

    # `open`: o do corpo; `renew`/`close`: o da inscrição (o do corpo, se vier, tem de bater).
    def program!(line, enrollment, prefix)
      program = enrollment ? enrollment.program : line["program"]
      valid = Supplies::Catalog::PROGRAMS.include?(program) && (!line.key?("program") || line["program"] == program)
      refuse!(:invalid_request, "#{prefix}.program") unless valid
      program
    end

    def opening(line, action, program, enrollment, prefix, rules:, on:)
      cid10 = ClinicalTerms.cid10_code(line["cid10"])
      refuse!(:invalid_cid10, "#{prefix}.cid10") if cid10.nil? || cid10 == :invalid
      refuse!(:cid_not_in_program, "#{prefix}.cid10") unless Programs.cid_allowed?(program, cid10)

      profile, problems = Profile.parse(program, line["profile"], prefix: "#{prefix}.profile")
      refuse!(:invalid_profile, problems.first[:path]) if problems.any?

      valid_until = valid_until!(line["valid_until"], on, prefix)
      unit_id = line["preferred_unit_id"]
      unit = unit_id.is_a?(String) && unit_id.match?(UUID) ? HealthUnit.find_by(id: unit_id, active: true) : nil
      refuse!(:invalid_request, "#{prefix}.preferred_unit_id") unless unit

      overrides = overrides!(line["quota_overrides"], program, prefix)
      reason = overrides.any? ? reason!(line["override_reason"], prefix) : nil
      quotas = Quota.compute(program: program, profile: profile, rules: rules.fetch(program, []), overrides: overrides)

      { "action" => action, "program" => program, "enrollment_id" => enrollment&.id, "cid10" => cid10, "profile" => profile,
        "valid_until" => valid_until.iso8601, "preferred_unit_id" => unit.id, "quota_overrides" => overrides.presence,
        "override_reason" => reason, "quotas" => quotas }.compact
    end

    def valid_until!(value, on, prefix)
      date = value.is_a?(String) && value.match?(DATE) ? Date.iso8601(value) : nil
      months = Supplies::Catalog::VALIDITY_MONTHS
      refuse!(:invalid_validity, "#{prefix}.valid_until") unless date&.between?(on >> months.min, on >> months.max)
      date
    rescue Date::Error
      refuse!(:invalid_validity, "#{prefix}.valid_until")
    end

    def overrides!(raw, program, prefix)
      return [] if raw.nil?

      groups = Programs.groups(program)
      refuse!(:invalid_request, "#{prefix}.quota_overrides") unless raw.is_a?(Array) && raw.size <= groups.size
      raw.each_with_index.each_with_object([]) do |(override, index), seen|
        path = "#{prefix}.quota_overrides[#{index}]"
        refuse!(:invalid_request, path) unless override.is_a?(Hash)

        override = override.deep_stringify_keys
        (override.keys - %w[group quantity]).each { |key| refuse!(:invalid_request, "#{path}.#{key.to_s[0, 64]}") }
        group = override["group"]
        refuse!(:invalid_request, "#{path}.group") unless groups.include?(group) && seen.none? { |o| o["group"] == group }
        quantity = override["quantity"]
        refuse!(:invalid_request, "#{path}.quantity") unless quantity.is_a?(Integer) && Supplies::Catalog::QUOTA_QUANTITY.cover?(quantity)
        seen << { "group" => group, "quantity" => quantity }
      end
    end

    def reason!(value, prefix)
      text = value.is_a?(String) ? value.strip : nil
      refuse!(:invalid_request, "#{prefix}.override_reason") unless text && REASON.cover?(text.length)
      text
    end

    def refuse!(reason, path) = raise(Refused.new(reason, path))

    private_class_method :enroller?, :line, :enrollment!, :program!, :opening, :valid_until!, :overrides!, :reason!, :refuse!
  end
end
