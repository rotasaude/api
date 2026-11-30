# Fila nominal da OCI de uma competência (módulo 26b; contrato §8): o CSV no
# layout do e-SUS Captação de Filas, cifrado com a chave da cidade (tem dado
# do paciente), uma versão por geração; `generated_by_user` nulo quando quem
# gera é o job do 1º dia útil. Só acréscimo; o arquivo só é regravado pela
# re-cifra (trigger). Nunca no inspect nem em log.
class OciQueueExport < ApplicationRecord
  encrypts :file

  belongs_to :generated_by_user, class_name: "User", optional: true

  def bytes = file.to_s.b
  def inspect = "#<OciQueueExport id=#{id} competence=#{competence} version=#{version} sha256=#{sha256}>"
  def to_s = inspect
  def pretty_print(pp) = pp.text(inspect)
end
