# Laudo do pedido de regulação por laudo (módulo 26b; contrato §3): um por
# pedido (APAC, OCI e AIH). Resumo clínico, CIDs, achados e, na AIH, caráter e
# clínica, todos cifrados com a chave da cidade (CityEncryption); a `version`
# sobe a cada edição. Autor e consulta são os do pedido (assinatura, Task 15;
# rotasaude.regulation_laudo.v1, Signatures::Canonical.regulation_laudo).
# O texto nunca sai em inspect, to_s, pretty_print nem as_json (contrato §11):
# só id e versão.
class RegulationLaudo < ApplicationRecord
  encrypts :clinical_summary, :cid_principal, :cid_secondary, :findings, :character, :clinic

  belongs_to :regulation_request, inverse_of: :laudo

  def author_user_id = regulation_request.requester_user_id
  def consultation_id = regulation_request.consultation_id

  # Q56/Q57: o instante do ATO que gera o canônico — a promoção (requested_at)
  # ou o último complemento do laudo ainda não assinado (Complement regrava ou
  # toca o laudo nesse instante). A SIGTAP do canônico e a do LaudoRules do ato
  # são a release em vigor nele (Terminology::Sigtap.release_in_force). O
  # updated_at de antes da promoção (rascunho) nunca conta; a re-cifra
  # (update_columns) não o muda.
  def act_at = [ regulation_request.requested_at, updated_at ].compact.max

  # Task 15 (Q35, Q51): a assinatura concluída (pedido `signed`) do laudo, ou nil.
  def signed_signature = SignatureRequest.find_by(document_type: "RegulationLaudo", document_id: id, status: "signed")&.signature

  def inspect = "#<RegulationLaudo id=#{id} version=#{version}>"
  def to_s = inspect
  def pretty_print(pp) = pp.text(inspect)
  def as_json(*) = { "id" => id, "version" => version }
end
