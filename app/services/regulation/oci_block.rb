# O secundário de OCI ainda em andamento fica fora do BPA-I (módulo 26b; Task
# 10; contrato §6–§7; Q23, Q41; pré-voo A-n6, A-n7; Portaria SAES 1.640/2024,
# art. 12 — sem cobrança dupla): o realizado vai na APAC da OCI encerrada
# `concluded` (Task 12). A ligação é uma por solicitado (PerformedLink), mas o
# bloqueio cobre TODO realizado do paciente (ligado ou não) NA UNIDADE
# EXECUTANTE da OCI cujo código é de um secundário de OCI ativa, com a data na
# validade da autorização vigente, até a quantidade solicitada. Q45: só a
# unidade executante (a do prestador `own` da oferta da autorização vigente)
# ocupa vaga; o realizado em outra unidade vai ao BPA-I dela (faturável) e
# fica fora da APAC; OCI de prestador não `own` não tem vaga para realizado
# gravado (o externo é marcado à mão) — Q48 (1): pela Q45, não pelo valor
# zerado do secundário: o realizado fora da unidade executante vai ao BPA-I da
# unidade onde foi feito, e a APAC do prestador externo não entra na remessa
# da cidade (not_own_provider). Alocação
# simulada (fix round 3), em Ruby, por paciente e código:
#   - vagas: as unidades (quantity) de cada secundário de OCI ativa, na
#     validade da autorização vigente dele;
#   - os realizados `recorded` na união das validades, pela ordem de
#     realização (performed_on, created_at, id), tomam vagas livres de
#     secundários cuja validade cobre a data e cuja unidade executante é a do
#     realizado (Q45), preferindo a validade que termina antes;
#   - quantidade n ocupa até n unidades; bloqueado se ocupou ao menos uma
#     (ESCOLHA: parte que cabe já bloqueia o realizado inteiro — a APAC é única
#     e o excedente não pode ir ao BPA-I em dobro);
#   - Q42: o realizado LIGADO a um solicitado de OCI encerrada `not_concluded`
#     segue em BPA-I e não ocupa vaga de outra OCI ativa (fica fora da
#     simulação).
# OCI ativa:
#   - pedido `oci` não encerrado `not_concluded` (art. 15: o feito segue em
#     BPA-I); `concluded` mantém o bloqueio do que foi feito ATÉ o
#     encerramento (onda final, item 2: a vaga termina no dia do
#     oci_closed_at, no fuso da cidade; o realizado depois vai ao BPA-I, pois a
#     remessa só leva a OCI na competência do encerramento). O
#     Regulation::CloseOci recalcula os gravados (OciRecalculation);
#   - autorização vigente (RegulationRequest#current_authorization) existe e
#     não está `review_denied` (§5: "deny: os realizados viram BPA-I").
# `blocks_new?` (Billing::Record, antes do INSERT: o novo entra depois dos
# gravados até a mesma data) e `active?` (Billing::Recalculate, a ordem
# gravada) usam a mesma simulação. Só leitura, sem trava (o fechamento
# recalcula tudo).
# Custo na gravação: uma consulta indexada pelo paciente (sem OCI com o
# código, termina aí).
module Regulation
  module OciBlock
    module_function

    NEW = :new
    OPEN_END = Date.new(9999, 12, 31) # validade sem fim (não ocorre na OCI) ordena por último

    # procedure: PerformedProcedure gravado. -> Boolean
    def active?(procedure)
      return false unless procedure&.patient_id && procedure.id && procedure.status == "recorded"

      slots = slots(procedure.patient_id, procedure.sigtap_code)
      return false if slots.empty?

      allocate(slots, recorded(procedure.patient_id, procedure.sigtap_code, slots)).fetch(procedure.id, false)
    end

    # Onda final (item 4): o pré-filtro em lote de quem recalcula muitos
    # (Billing::Pending, Billing::Close) — os pares [paciente, código] com
    # secundário de OCI não encerrada `not_concluded`, numa consulta. Fora
    # dele, active? é false sem consulta (sem OCI, o custo é O(1)). -> Set
    def candidates(procedures)
      patient_ids = procedures.filter_map(&:patient_id).uniq
      return Set.new if patient_ids.empty?

      RegulationRequestedProcedure.secondary.joins(:regulation_request)
                                  .where(regulation_requests: { patient_id: patient_ids, authorization_kind: "oci" })
                                  .where("regulation_requests.oci_outcome IS DISTINCT FROM 'not_concluded'")
                                  .distinct.pluck("regulation_requests.patient_id", :sigtap_code).to_set
    end

    # O realizado ainda não gravado (depois dos gravados até a mesma data). -> Boolean
    # establishment: Billing::Establishment do realizado (Q45: só a unidade
    # executante ocupa vaga).
    def blocks_new?(patient:, sigtap_code:, performed_on:, establishment:, quantity: 1)
      return false unless patient&.id && sigtap_code.is_a?(String)

      unit_id = establishment&.type == "health_unit" ? establishment.id : nil
      slots = slots(patient.id, sigtap_code)
      return false if unit_id.nil? || slots.none? { |slot| slot[3] == unit_id }

      earlier = recorded(patient.id, sigtap_code, slots).take_while { |_, on, _, _| on <= performed_on }
      allocate(slots, earlier + [ [ NEW, performed_on, quantity, unit_id ] ]).fetch(NEW)
    end

    # Task 12 (Q41, ruling do controlador): quem ocupa cada vaga — a mesma
    # simulação do bloqueio, com o dono da vaga. -> { id do secundário
    # solicitado => [[id do realizado, unidades], ...] } (vazio sem OCI ativa
    # com o código). A remessa APAC conta por aqui, nunca pela ligação.
    def allocation(patient_id, code)
      slots = slots(patient_id, code)
      return {} if slots.empty?

      taken = Hash.new { |hash, key| hash[key] = [] }
      assign(slots, recorded(patient_id, code, slots)) { |row_id, key, units| taken[row_id] << [ key, units ] }
      taken.to_h
    end

    # As vagas: [unidades, validade, id do secundário, unidade executante] de
    # cada secundário de OCI ativa com o código, na ordem do pedido
    # (requested_at, id): o empate de validade vai à OCI pedida antes (como a
    # ligação, PerformedLink). Unidade executante: a do prestador `own` da
    # oferta da autorização vigente (nil fora da rede própria: nenhum realizado
    # gravado ocupa a vaga, Q45).
    def slots(patient_id, code)
      RegulationRequestedProcedure.secondary.joins(:regulation_request)
                                  .where(sigtap_code: code, regulation_requests: { patient_id: patient_id, authorization_kind: "oci" })
                                  .where("regulation_requests.oci_outcome IS DISTINCT FROM 'not_concluded'")
                                  .order("regulation_requests.requested_at", "regulation_requests.id", :id)
                                  .preload(regulation_request: { authorizations: { care_offer: :care_provider } })
                                  .to_a.filter_map do |row|
        current = row.regulation_request.current_authorization
        next unless current && current.stage != "review_denied"

        range = slot_window(row.regulation_request, current)
        provider = current.care_offer.care_provider
        range && [ row.quantity, range, row.id, provider.kind == "own" ? provider.health_unit_id : nil ]
      end
    end

    # [[id, performed_on, quantity, health_unit_id]] na união das validades,
    # nas unidades executantes, pela ordem de realização, sem os ligados a OCI
    # encerrada not_concluded (Q42).
    def recorded(patient_id, code, slots)
      units = slots.filter_map { |slot| slot[3] }.uniq
      return [] if units.empty?

      from = slots.map { |_, range, _, _| range.begin }.min
      ends = slots.map { |_, range, _, _| range.end }
      span = ends.include?(nil) ? (from..) : (from..ends.max)
      released = RegulationRequestedProcedure.joins(:regulation_request)
                                             .where(regulation_requests: { patient_id: patient_id, oci_outcome: "not_concluded" })
                                             .where.not(performed_procedure_id: nil).select(:performed_procedure_id)
      PerformedProcedure.recorded.where(patient_id: patient_id, sigtap_code: code, performed_on: span, health_unit_id: units)
                        .where.not(id: released)
                        .order(:performed_on, :created_at, :id).pluck(:id, :performed_on, :quantity, :health_unit_id)
    end

    # -> { chave => bloqueado? }
    def allocate(slots, items) = assign(slots, items)

    # A simulação: cada realizado, pela ordem, toma vagas livres das validades
    # que cobrem a data, na unidade executante dele (Q45), da que termina antes
    # (empate: a ordem das vagas, estável). Rende (id do secundário, chave,
    # unidades) a cada vaga tomada. -> { chave => bloqueado? }
    def assign(slots, items)
      free = slots.each_with_index.sort_by { |(_, range, _, _), index| [ range.end || OPEN_END, index ] }
                  .map { |(units, range, row_id, unit_id), _| [ range, units, row_id, unit_id ] }
      items.to_h do |key, on, quantity, unit_id|
        wanted = quantity
        free.each do |slot|
          break if wanted.zero?
          next unless slot[1].positive? && slot[0].cover?(on) && !unit_id.nil? && slot[3] == unit_id

          taken = [ slot[1], wanted ].min
          slot[1] -= taken
          wanted -= taken
          yield slot[2], key, taken if block_given?
        end
        [ key, wanted < quantity ]
      end
    end

    # A janela da vaga: a validade e, na OCI encerrada `concluded`, só até o
    # dia do encerramento (fuso da cidade; onda final, item 2) — o realizado
    # depois dele vai ao BPA-I. nil sem início ou com a janela vazia.
    def slot_window(request, authorization)
      range = window(authorization)
      return range unless range && request.oci_outcome == "concluded" && request.oci_closed_at

      closed_on = request.oci_closed_at.in_time_zone.to_date
      last = range.end ? [ range.end, closed_on ].min : closed_on
      last < range.begin ? nil : range.begin..last
    end

    # As datas da validade (competências AAAAMM) | nil sem início.
    def window(authorization)
      from = authorization.valid_from_competence
      return nil unless from

      first = Date.strptime(from, "%Y%m")
      until_competence = authorization.valid_until_competence
      until_competence ? first..Date.strptime(until_competence, "%Y%m").end_of_month : first..
    end

    private_class_method :slots, :slot_window, :recorded, :allocate, :assign
  end
end
