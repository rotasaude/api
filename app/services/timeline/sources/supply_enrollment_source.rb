# Inscrição em programa de insumos na linha do tempo (módulo 27, D18): uma
# entrada por andamento clínico da inscrição (`supply_enrollment_events` aberta,
# renovada ou encerrada; source_id = o evento), pela `at`, SÓ para o
# profissional (Query::PROFESSIONAL_ONLY_KINDS; a visão do cidadão é nula,
# fail-closed; fora da página do PEC externo). A inativação automática não é
# ato clínico e não entra.
#
# Título pelo andamento (Labels::SUPPLY_ENROLLMENT_TITLES); resumo = o rótulo do
# programa. Nunca CID, perfil, laudo nem motivo de exceção: nada disso é lido.
# Unidade = a preferida da inscrição, quando houver; profissional = quem
# registrou o andamento (sem CBO); sem detail_ref. NÃO consulta o interruptor
# (registro retido). A trilha é do controlador.
module Timeline
  module Sources
    module SupplyEnrollmentSource
      KIND = "supply_enrollment".freeze
      EVENT_KINDS = Labels::SUPPLY_ENROLLMENT_TITLES.keys.freeze
      STATUS = "recorded".freeze

      module_function

      def entries(person:, before:, limit:, from:, to:)
        return [] unless person.patient_id

        scope = ::SupplyEnrollmentEvent.joins(:supply_enrollment).where(supply_enrollments: { patient_id: person.patient_id })
                                       .where(kind: EVENT_KINDS)
                                       .preload(supply_enrollment: :preferred_unit, user: :professional)
        Window.apply(scope, kind: KIND, column: "supply_enrollment_events.at", id_column: "supply_enrollment_events.id",
                            before: before, from: from, to: to).limit(limit).map { |event| entry(event) }
      end

      def entry(event)
        enrollment = event.supply_enrollment
        unit = enrollment.preferred_unit
        Entry.new(kind: KIND, source_id: event.id, occurred_at: event.at, unit: unit && Labels.unit(unit),
                  professional: { name: Labels.professional_name(event.user), cbo_code: nil },
                  title: Labels::SUPPLY_ENROLLMENT_TITLES.fetch(event.kind), summary: Labels::SUPPLY_PROGRAMS.fetch(enrollment.program, enrollment.program),
                  status: STATUS, detail_ref: nil, citizen: nil, document: nil)
      end
      private_class_method :entry
    end
  end
end
