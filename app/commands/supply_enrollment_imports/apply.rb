# Aplicação da importação conferida dos pacientes atuais dos programas
# (módulo 27; contrato §3; D14, Q12; rulings A17, N4 e Apply). Relê o arquivo
# e, por linha válida ainda não aplicada (na ordem da planilha), numa
# transação cada:
#   - trava a importação (FOR UPDATE, só id/situação/versão) e confere a
#     situação e o `expected_version` (duas aplicações ao mesmo tempo se
#     revezam linha a linha; a segunda termina em
#     `supply_enrollment_import_changed`);
#   - reconfere a linha (Validator.check, em dry_run, com o "hoje" de agora):
#     o que deixou de valer desde a conferência (o paciente ganhou o CNS de
#     outro, `identifier_conflict`; a unidade, o CID, a validade…) vira
#     `error` com o código e nada da linha é gravado;
#   - acha o paciente pelo LookupByIdentifier (agora sem dry_run: o par
#     validado vira paciente só aqui); trava o paciente e as inscrições dele
#     (a ordem do SupplyPrograms::Materialize); ativa do programa →
#     `enrollment_exists`; senão cria a inscrição `origin: import` (N4: a
#     inativa do programa fica como está) com a cota das regras de agora
#     (SupplyPrograms::Quota, as regras lidas uma vez no começo), num
#     savepoint: outra ativa no índice único parcial → `enrollment_exists`; o
#     evento `opened` em supply_enrollment_events e `supply_enrollment.opened`
#     (só ids); a linha vira `applied` com a inscrição.
# A aplicação interrompida no meio fica `validated` e retoma de onde parou.
# No fim, numa transação própria: `applied`, `file_data` NULL, `rows_valid` =
# as linhas aplicadas, o relatório refeito, version + 1 e o evento
# `supply_enrollment_import.applied` só com ids. Sem desfazer (Q12).
module SupplyEnrollmentImports
  module Apply
    ORIGIN = "import".freeze

    class Changed < StandardError; end

    module_function

    # -> Result.ok(import:) | fail(:expected_version_required | :supply_enrollment_import_changed)
    def call(import:, expected_version:, by:, now: Time.current)
      return Changes.version_required unless expected_version.is_a?(Integer)

      current = SupplyEnrollmentImport.find(import.id)
      return Changes.changed unless current.status == "validated" && current.version == expected_version

      rows = Reader.call(current.file_data).payload.fetch(:rows).index_by { |row| row[:line] }
      context = { by: by, now: now, today: now.in_time_zone.to_date, rules: SupplyPrograms::DraftInput.active_rules, facts: Validator::Facts.new }
      pending(current).order(:line).to_a.each { |row| apply_line(current, expected_version, row, rows.fetch(row.line), context) }
      finish(current, expected_version, by, now)
    rescue Changed
      Changes.changed
    end

    def pending(import) = SupplyEnrollmentImportRow.where(supply_enrollment_import_id: import.id, status: "valid")

    def apply_line(import, version, row, raw, context)
      SupplyEnrollmentImport.transaction do
        lock!(import, version, slim: true)
        next unless pending(import).exists?(id: row.id)

        line = Validator.check(raw, today: context[:today], facts: context[:facts])
        next refuse!(row, line.error_codes) unless line.valid?

        found = line.cpf ? Patients::LookupByIdentifier.call(cpf: line.cpf, cns: nil) : Patients::LookupByIdentifier.call(cpf: nil, cns: line.cns)
        next refuse!(row, [ found.reason.to_s ]) if found.failure?

        enrollment = open!(found.payload.fetch(:patient), line, context)
        next refuse!(row, [ "enrollment_exists" ]) unless enrollment

        SupplyEnrollmentImportRow.where(id: row.id).update_all(status: "applied", supply_enrollment_id: enrollment.id) # rubocop:disable Rails/SkipsModelValidations
      end
    end

    # A inscrição nova, ou nil quando o paciente já tem uma ativa do programa.
    def open!(patient, line, context)
      Patient.lock.find(patient.id)
      SupplyEnrollment.where(patient_id: patient.id).order(:id).lock.pluck(:id)
      return nil if SupplyEnrollment.exists?(patient_id: patient.id, program: line.program, status: "active")

      by = context[:by]
      now = context[:now]
      quotas = SupplyPrograms::Quota.compute(program: line.program, profile: line.profile, rules: context[:rules].fetch(line.program, []))
      enrollment = SupplyEnrollment.transaction(requires_new: true) do
        SupplyEnrollment.create!(patient: patient, program: line.program, status: "active", origin: ORIGIN, opened_by_user: by, activated_at: now,
                                 cid10: line.cid10, profile: line.profile, valid_until: line.valid_until, quotas: quotas,
                                 preferred_unit_id: line.health_unit_id)
      end
      SupplyEnrollmentEvent.create!(supply_enrollment: enrollment, kind: "opened", origin: ORIGIN, user: by, at: now)
      DomainEvents.publish("supply_enrollment.opened", supply_enrollment_id: enrollment.id, consultation_id: nil, user_id: by.id)
      enrollment
    rescue ActiveRecord::RecordNotUnique => e
      raise unless e.message.include?(SupplyPrograms::Materialize::UNIQUE_ACTIVE)

      nil
    end

    def refuse!(row, codes)
      SupplyEnrollmentImportRow.where(id: row.id).update_all(status: "error", error_codes: codes) # rubocop:disable Rails/SkipsModelValidations
    end

    # FOR UPDATE na importação; `slim` não lê o arquivo cifrado a cada linha.
    def lock!(import, version, slim: false)
      scope = slim ? SupplyEnrollmentImport.select(:id, :status, :version) : SupplyEnrollmentImport
      locked = scope.lock.find(import.id)
      raise Changed unless locked.status == "validated" && locked.version == version

      locked
    end

    def finish(import, version, by, now)
      SupplyEnrollmentImport.transaction do
        locked = lock!(import, version)
        applied = SupplyEnrollmentImportRow.where(supply_enrollment_import_id: locked.id, status: "applied").count
        locked.update!(status: "applied", file_data: nil, applied_at: now, applied_by_user: by, rows_valid: applied, report: locked.report_snapshot,
                       version: locked.version + 1)
        DomainEvents.publish("supply_enrollment_import.applied", supply_enrollment_import_id: locked.id, user_id: by.id)
        Result.ok(import: locked)
      end
    end

    private_class_method :pending, :apply_line, :open!, :refuse!, :lock!, :finish
  end
end
