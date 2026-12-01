# Pedido de regulação (ADR 0044): o estado atual, com `version` otimista; o
# rascunho na consulta é a linha em `draft` (só vale na finalização ou no
# adendo). O andamento fica em regulation_request_events (só acréscimo; `missed`
# só ali, nunca como situação atual) e cada autorização numa linha de
# regulation_authorizations. Diagnóstico, justificativa, motivo da cor e
# observação do agendamento são cifrados com a chave da cidade; dado pessoal
# (nem o alvo) nunca sai em inspect, to_s, pretty_print nem as_json — só id,
# situação e versão.
class RegulationRequest < ApplicationRecord
  encrypts :cid10, :ciap2, :justification, :color_reason, :schedule_notes

  belongs_to :patient
  belongs_to :consultation
  belongs_to :requester_user, class_name: "User"
  belongs_to :requester_unit, class_name: "HealthUnit"
  belongs_to :addendum, class_name: "ConsultationAddendum", optional: true
  belongs_to :appointment_request, optional: true
  # ADR 0048: o prestador do agendamento externo (só o NOME vai ao transporte).
  belongs_to :care_provider, optional: true
  has_many :events, -> { order(:created_at, :id) }, class_name: "RegulationRequestEvent", inverse_of: :regulation_request,
                                                    dependent: :restrict_with_error
  has_many :authorizations, -> { order(:created_at, :id) }, class_name: "RegulationAuthorization", inverse_of: :regulation_request,
                                                            dependent: :restrict_with_error
  # Módulo 26b: o laudo e os procedimentos do pedido por laudo
  # (`authorization_kind` apac, oci ou aih). Sem cascade no banco (Q16): o
  # descarte do rascunho os apaga explicitamente antes do pedido.
  has_one :laudo, class_name: "RegulationLaudo", inverse_of: :regulation_request, dependent: :restrict_with_error
  has_many :requested_procedures, -> { order(:created_at, :id) }, class_name: "RegulationRequestedProcedure",
                                                                  inverse_of: :regulation_request, dependent: :restrict_with_error

  # Vencido: prazo passado e ainda esperando (Desvio 5). A ÚNICA definição em
  # SQL: a fila (CareRegulation::Queue: ordem, filtro e contadores) usa este
  # fragmento; #overdue? é o espelho em Ruby.
  def self.overdue_sql(today)
    sanitize_sql_array([ "(regulation_requests.due_on < ? AND regulation_requests.status IN (?))",
                         today, CareRegulation::Catalog::WAITING_STATUSES ])
  end
  scope :overdue_at, ->(today) { where(overdue_sql(today)) }

  # Q50/Q25 (26b): quem lê o laudo — o regulador (care_regulator) e quem pediu.
  # Única regra: a rota laudo.pdf e as rotas da assinatura gravada do laudo.
  # `regulator:` (listas, onda final item 5): o papel já lido uma vez pela página; nil → lê aqui.
  def laudo_reader?(user, regulator: nil)
    user.present? && (requester_user_id == user.id || (regulator.nil? ? user.has_role?("care_regulator") : regulator))
  end

  def effective_color = color || suggested_color

  # A autorização vigente: a última ainda não liberada (lê o que já estiver
  # carregado, para servir à lista com preload).
  def current_authorization = authorizations.reject(&:released_at).last

  def overdue?(today = Time.zone.today)
    CareRegulation::Catalog::WAITING_STATUSES.include?(status) && due_on.present? && due_on < today
  end

  def inspect = "#<RegulationRequest id=#{id} status=#{status} version=#{version}>"
  def to_s = inspect
  def pretty_print(pp) = pp.text(inspect)
  def as_json(*) = { "id" => id, "status" => status, "version" => version }
end
