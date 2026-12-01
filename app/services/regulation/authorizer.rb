# Quem pode autorizar um pedido por laudo (módulo 26b; contrato §4; Q1): um
# profissional com vínculo ativo de nível superior — CBO do grande grupo 2
# (profissionais das ciências e das artes) — e que não seja quem pediu. Vale
# só para os tipos por laudo (ApacCatalog::LAUDO_KINDS); o BPA fica como está
# (decisão 21). Só leitura; nada de dado do pedido sai daqui.
module Regulation
  module Authorizer
    HIGHER_EDUCATION_CBO = "2".freeze

    module_function

    # -> :ok | :authorizer_not_allowed
    def check(user:, request:)
      return :authorizer_not_allowed if user.nil? || user.id == request.requester_user_id

      professional = user.professional
      return :authorizer_not_allowed unless professional

      higher = ProfessionalLink.active.where(professional_id: professional.id)
                               .where("cbo_code LIKE ?", "#{HIGHER_EDUCATION_CBO}%").exists?
      higher ? :ok : :authorizer_not_allowed
    end
  end
end
