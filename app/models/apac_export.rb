# Remessa APAC de uma unidade própria numa competência (módulo 26b; contrato
# §7; Q10, Q23): o arquivo no layout do SIA, cifrado com a chave da cidade (tem
# nome, CPF, CNS e nascimento do paciente), uma versão por geração. Só
# acréscimo; o arquivo só é regravado pela re-cifra (trigger). Nunca no
# inspect nem em log.
class ApacExport < ApplicationRecord
  encrypts :file

  belongs_to :health_unit
  belongs_to :generated_by_user, class_name: "User"

  def bytes = file.to_s.b
  def inspect = "#<ApacExport id=#{id} competence=#{competence} version=#{version} sha256=#{sha256}>"
  def to_s = inspect
  def pretty_print(pp) = pp.text(inspect)
end
