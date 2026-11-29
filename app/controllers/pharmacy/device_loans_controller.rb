# Comodato de glicosímetro e leitor (módulo 27; contrato §5; plano do api,
# Task 14; rulings A13, A19, N11). Exige `pharmacy_supplies` utilizável (403
# feature_disabled com a chave), além do `pharmacy`. Corpo só JSON (chave na
# query → 422). As escritas são de quem dispensa (`pharmacist` ou
# `pharmacy_assistant`) no local `unit` ativo do corpo; senão 403
# missing_role. O local do ato pode ser de outra unidade que não a do
# empréstimo (Q27): o empréstimo guarda a de origem (`health_unit`) e o fim a
# do ato (`closed_health_unit`). Empréstimo inexistente → 404.
#
# POST /pharmacy/device_loans — `{ location_id, patient_id, device_model_id,
# serial_number, term_accepted }`: o empréstimo na unidade do local
# (DeviceLoans::Lend). 201 com o <device_loan>.
# POST /pharmacy/device_loans/:id/return — `{ location_id, expected_version }`:
# a devolução (DeviceLoans::GiveBack). 200 com o <device_loan>.
# POST /pharmacy/device_loans/:id/replace — `{ location_id, expected_version,
# device_model_id, serial_number, term_accepted }`: a troca, com o novo na
# unidade do local (DeviceLoans::Replace). 201 com o <device_loan> NOVO.
# POST /pharmacy/device_loans/:id/loss — `{ location_id, expected_version,
# police_report_number }`: a perda (DeviceLoans::ReportLoss). 200 com o
# <device_loan>, sem o boletim.
#
# GET /pharmacy/device_loans?health_unit_id=&status=&before=&limit= — os
# empréstimos da unidade por (loaned_at DESC, id DESC), `{ items, next_before
# }`; só `patient_id` e o aparelho, nunca o nome do paciente nem o boletim;
# sem trilha. Quem dispensa num local `unit` ativo da unidade; senão 403.
# GET /pharmacy/device_loans?patient_id= — os empréstimos do paciente, `{
# items, next_before: null }`. Leitura NOMINAL: trilha clinical_record.viewed
# (access "pharmacy") quando lista algum; só `patient_id` na query; 30 por
# minuto. Quem dispensa em algum local `unit` ativo; senão 403.
module Pharmacy
  class DeviceLoansController < BaseController
    UNIT_QUERY = %i[health_unit_id status before limit].freeze

    rate_limit to: 30, within: 1.minute, only: :index, if: :nominal?, name: "pharmacy_device_loans", store: RateLimitStore,
               by: -> { Current.user&.id || request.remote_ip },
               with: -> { render json: { error: "too_many_requests" }, status: :too_many_requests }

    before_action :require_supplies!

    def index
      return forbid unless dispenser_anywhere?

      nominal? ? patient_index : unit_index
    end

    def create
      location = body_location_or_refuse
      return unless location
      return forbid unless dispenser_at?(location)
      return unless query_only!

      raw = body_param("patient_id")
      patient = uuid?(raw) ? Patient.find_by(id: raw) : nil
      return render_refusal("patient_id") unless patient

      result = DeviceLoans::Lend.call(location: location, patient: patient, attrs: body.except("location_id", "patient_id"), by: Current.user,
                                      now: Time.current)
      respond(result, :created)
    end

    def give_back
      finish(:ok) do |loan, location|
        DeviceLoans::GiveBack.call(loan: loan, location: location, expected_version: body_param("expected_version"), by: Current.user,
                                   now: Time.current)
      end
    end

    def replace
      finish(:created) do |loan, location|
        DeviceLoans::Replace.call(loan: loan, location: location, attrs: body.except("location_id", "expected_version"),
                                  expected_version: body_param("expected_version"), by: Current.user, now: Time.current)
      end
    end

    def loss
      finish(:ok) do |loan, location|
        DeviceLoans::ReportLoss.call(loan: loan, location: location, police_report_number: body_param("police_report_number"),
                                     expected_version: body_param("expected_version"), by: Current.user, now: Time.current)
      end
    end

    private

    def nominal? = request.query_parameters.key?("patient_id")

    # O fim do empréstimo: o local de quem atende e o empréstimo do caminho.
    def finish(status)
      location = body_location_or_refuse
      return unless location
      return forbid unless dispenser_at?(location)
      return unless query_only!

      loan = uuid?(params[:id]) ? DeviceLoan.find_by(id: params[:id]) : nil
      return not_found unless loan

      respond(yield(loan, location), status)
    end

    def respond(result, status)
      return render_failure(result) if result.failure?

      render json: DeviceLoans::Json.loan(result.payload.fetch(:loan)), status: status
    end

    def patient_index
      return unless query_only!(:patient_id)

      raw = params[:patient_id]
      patient = uuid?(raw) ? Patient.find_by(id: raw) : nil
      return render_refusal("patient_id") unless patient

      loans = DeviceLoan.where(patient_id: patient.id).includes(*DeviceLoans::Json::PRELOAD).order(loaned_at: :desc, id: :desc).to_a
      Trail.person_viewed!(user: Current.user, patient_id: patient.id) if loans.any?
      render json: { items: loans.map { |loan| DeviceLoans::Json.loan(loan) }, next_before: nil }
    end

    def unit_index
      return unless query_only!(*UNIT_QUERY)

      raw = params[:health_unit_id]
      unit = uuid?(raw) ? HealthUnit.find_by(id: raw) : nil
      return render_refusal("health_unit_id") unless unit
      return forbid unless dispenser_at_unit?(unit)

      situation = params[:status]
      return render_refusal("status") unless situation.nil? || DeviceLoan::STATUSES.include?(situation)

      limit = page_limit or return
      cursor = params.key?(:before) ? Cursor.decode(params[:before]) : nil
      return render_refusal("before", "invalid_cursor") if params.key?(:before) && !valid_cursor?(cursor)

      scope = DeviceLoan.where(health_unit_id: unit.id)
      scope = scope.where(status: situation) if situation
      scope = scope.where("(device_loans.loaned_at, device_loans.id) < (?, ?)", Time.iso8601(cursor.first), cursor.last) if cursor
      rows = scope.includes(*DeviceLoans::Json::PRELOAD).order(loaned_at: :desc, id: :desc).limit(limit + 1).to_a
      page = rows.first(limit)
      render json: { items: page.map { |loan| DeviceLoans::Json.loan(loan) },
                     next_before: rows.size > limit ? Cursor.encode([ page.last.loaned_at.utc.iso8601(6), page.last.id ]) : nil }
    end

    # Quem dispensa num local `unit` ativo da unidade.
    def dispenser_at_unit?(unit)
      StockLocation.active_locations.where(kind: "unit", health_unit_id: unit.id).any? { |location| dispenser_at?(location) }
    end
  end
end
