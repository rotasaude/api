# Inscrições nos programas de insumos na farmácia (módulo 27; contrato §3–§4;
# Task 10). Exigem `supply_programs` utilizável (403 feature_disabled com a
# chave), além do `pharmacy`.
#
# POST /pharmacy/supply_enrollments — `{ location_id, patient_id, program,
# cid10, profile, preferred_unit_id, valid_until, external_report }`, só no
# corpo JSON (chave na query → 422). Farmacêutico do local `unit` ativo; senão
# 403 missing_role. A inscrição com o laudo externo, ou a reativação da
# `inactive` do programa (SupplyPrograms::RecordExternal). 201 com o
# SupplyPrograms::Json.summary; ativa do programa → 409 enrollment_exists. As
# regras de cota são lidas AQUI, fora da transação.
#
# GET /pharmacy/supply_enrollments?patient_id= — as inscrições `active` e
# `inactive` do paciente com o saldo do ciclo de cada cota
# (SupplyPrograms::Json.pharmacy: sem CID, perfil nem laudo), `{ items,
# next_before: null }`; a de diabetes com os aparelhos em comodato ativos do
# paciente (`devices`, Task 14), cada um com a tira compatível. Leitura
# NOMINAL: trilha clinical_record.viewed (access "pharmacy") quando lista
# alguma. Quem dispensa em algum local `unit` ativo;
# senão 403. Só `patient_id` na query (outra chave → 422). 30 por minuto.
module Pharmacy
  class SupplyEnrollmentsController < BaseController
    LISTED = %w[active inactive].freeze
    # Glicosímetro e leitor (Task 14) são do programa de diabetes.
    DEVICE_PROGRAMS = %w[diabetes].freeze

    rate_limit to: 30, within: 1.minute, only: :index, name: "pharmacy_supply_enrollments", store: RateLimitStore,
               by: -> { Current.user&.id || request.remote_ip },
               with: -> { render json: { error: "too_many_requests" }, status: :too_many_requests }

    before_action :require_supply_programs!

    def create
      location = body_location_or_refuse
      return unless location
      return forbid unless pharmacist_at?(location)
      return unless query_only!

      raw = body_param("patient_id")
      patient = uuid?(raw) ? Patient.find_by(id: raw) : nil
      return render_refusal("patient_id") unless patient

      rules = SupplyPrograms::DraftInput.active_rules
      result = SupplyPrograms::RecordExternal.call(patient: patient, attrs: body.except("location_id", "patient_id"), by: Current.user, rules: rules,
                                                   now: Time.current)
      return render_failure(result) if result.failure?

      render json: SupplyPrograms::Json.summary(result.payload.fetch(:enrollment)), status: :created
    end

    def index
      return forbid unless dispenser_anywhere?
      return unless query_only!(:patient_id)

      raw = params[:patient_id]
      patient = uuid?(raw) ? Patient.find_by(id: raw) : nil
      return render_refusal("patient_id") unless patient

      enrollments = SupplyEnrollment.where(patient_id: patient.id, status: LISTED).includes(:preferred_unit)
                                    .order(:status, :program, activated_at: :desc, id: :desc).to_a
      Trail.person_viewed!(user: Current.user, patient_id: patient.id) if enrollments.any?

      now = Time.current
      today = Time.zone.today
      devices = enrollments.any? ? active_devices(patient) : []
      items = enrollments.map do |enrollment|
        SupplyPrograms::Json.pharmacy(enrollment, balances: SupplyPrograms::Balance.all(enrollment, now: now), today: today,
                                                  devices: DEVICE_PROGRAMS.include?(enrollment.program) ? devices : [])
      end
      render json: { items: items, next_before: nil }
    end

    private

    # Os aparelhos em comodato ATIVOS do paciente, com a tira compatível (Task
    # 14): os modelos de uma vez e os materiais numa consulta à plataforma.
    def active_devices(patient)
      loans = DeviceLoan.active.where(patient_id: patient.id).includes(:device_model).order(:loaned_at, :id).to_a
      catalog = DeviceLoans::Json.catalog_for(loans.map(&:device_model))
      loans.map { |loan| DeviceLoans::Json.device(loan, catalog: catalog) }
    end

    def pharmacist_at?(location)
      location.kind == "unit" && location.active && Access.allowed?(user: Current.user, location: location, roles: %w[pharmacist])
    end

    def require_supply_programs!
      return if performed? || SupplyPrograms::Gate.usable?(Current.city)

      render json: { error: "feature_disabled", feature: SupplyPrograms::Gate::KEY }, status: :forbidden
    end
  end
end
