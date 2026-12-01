# Consumidor de consultation.finalized e consultation.addendum_added (ADR 0032;
# spec §5). Rede de segurança: o pedido já nasce na finalização/no adendo
# (decisão do usuário 2026-10-09); aqui OpenRequest devolve :exists e nada se
# enfileira. Só abre quando a transação de origem não abriu (ex.: certificado
# ativado entre o commit e o consumo). Nada de HTTP aqui (ADR-0005). Nunca
# atribui Current.city (CityScopedJob).
#
# Módulo 26b (Task 15; Q56): também os laudos de regulação promovidos nessa
# finalização (ou nesse adendo), pela mesma regra da promoção
# (Regulation::LaudoSignature: paciente sem CPF → nada). Com laudo a abrir, o
# interruptor ilegível (cidade inalcançável) levanta GateUnreadable: a
# transação do consumidor desfaz tudo (inclusive o dedup) e o ActiveJob tenta
# de novo — o job nunca termina sem abrir o pedido do laudo por não ter lido o
# interruptor. Sem laudo, o 19b segue igual.
module Signatures
  class RequestJob < ApplicationJob
    include IdempotentConsumer

    class GateUnreadable < StandardError; end

    queue_as :default
    retry_on GateUnreadable, wait: 1.minute, attempts: 10

    def handle(consultation_id:, addendum_id: nil, **)
      document = addendum_id ? ConsultationAddendum.find_by(id: addendum_id) : Consultation.find_by(id: consultation_id)
      return if document.nil?
      return if document.is_a?(Consultation) && !document.finalized?

      OpenRequest.call(document)
      laudos = Regulation::LaudoSignature.promoted(consultation_id: consultation_id, addendum_id: addendum_id).to_a
      return if laudos.empty?

      usable = laudo_gate!
      laudos.each { |laudo| Regulation::LaudoSignature.open(laudo, usable: usable) }
    end

    private

    # Gate.usable?, mas a leitura que falha (city_unreachable) levanta em vez de virar "desligado".
    def laudo_gate!
      city = Current.city
      return false unless Platform::Features.enabled?(city, Gate::KEY)

      missing = Platform::Features.missing(city, Gate::KEY)
      raise GateUnreadable, "digital_signature ilegível na cidade #{city.slug}" if missing == Platform::Features::UNREACHABLE

      missing.empty?
    end
  end
end
