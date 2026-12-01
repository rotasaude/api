# Laudo do pedido por laudo (APAC, OCI e AIH; módulo 26b, contrato §3) em PDF,
# gerado na hora e nunca gravado. A folha e o rodapé são os de
# Consultations::Print.document; todo texto passa por Print.safe. Blocos:
# estabelecimento solicitante, paciente (CPF, ou CNS na falta dele), procedimentos,
# CID, justificativa, achados, caráter e clínica (AIH), solicitante (nome, CBO,
# conselho), autorizador (número, validade e executante quando emitida; vazio
# antes disso e sempre no PDF com rodapé, Q53) e as linhas de assinatura quando
# não há rodapé (com rodapé, o PDF vai à assinatura digital, Task 15). O conteúdo do laudo sai só nos bytes:
# nunca em log, exceção nem inspect.
#
# Q51 (Task 15): o nome e a competência de cada procedimento saem do canônico
# (Signatures::Canonical.laudo_procedures: a SIGTAP vigente no ato do pedido),
# nunca da release ativa mais nova. O laudo já assinado não passa por aqui: a
# rota devolve os bytes PAdES gravados.
require "prawn"

module Regulation
  module LaudoPdf
    TITLES = { "apac" => "Laudo para solicitação de APAC", "oci" => "Laudo para solicitação de OCI",
               "aih" => "Laudo para solicitação de AIH" }.freeze
    CHARACTERS = { "elective" => "Eletivo", "urgent" => "Urgência" }.freeze
    ROLES = { "principal" => "Principal", "secondary" => "Secundário" }.freeze
    NONE = "—".freeze
    SIH_CLINICS = YAML.safe_load_file(Rails.root.join("config/regulation/sih_clinics.yml")).fetch("clinics")
                      .to_h { |row| [ row.fetch("code"), row.fetch("name") ] }.freeze

    module_function

    # laudo: RegulationLaudo; footer: o rodapé da assinatura (responde a `text`)
    # ou nil (impresso com linhas de assinatura à mão) -> String (bytes).
    def call(laudo, footer: nil)
      request = laudo.regulation_request
      kind = request.authorization_kind
      pdf = Consultations::Print.document(footer, title: TITLES.fetch(kind))
      pdf.text s(TITLES.fetch(kind)), style: :bold, size: 14
      establishment(pdf, request.requester_unit)
      patient(pdf, request.patient)
      procedures(pdf, request)
      diagnosis(pdf, laudo)
      aih(pdf, laudo) if kind == "aih"
      requester(pdf, request)
      # Q53 (onda final, item 8): o PDF que vai à assinatura (com rodapé) sai
      # com o autorizador em branco, emitida ou não — o número chega ao
      # executante pela guia e pela tela.
      authorizer(pdf, footer ? nil : request.current_authorization)
      signatures(pdf) unless footer
      pdf.render
    end

    def s(text) = Consultations::Print.safe(text.to_s)

    def section(pdf, text)
      pdf.move_down 8
      pdf.text s(text), style: :bold, size: 11
      pdf.move_down 2
    end

    def field(pdf, label, value)
      pdf.formatted_text [ { text: s("#{label}: "), styles: [ :bold ] }, { text: s(value.presence || NONE) } ]
    end

    def establishment(pdf, unit)
      section(pdf, "Estabelecimento solicitante")
      field(pdf, "Nome", unit.name)
      field(pdf, "CNES", unit.cnes)
    end

    def patient(pdf, patient)
      section(pdf, "Paciente")
      field(pdf, "Nome", patient.display_name)
      patient.cpf.present? ? field(pdf, "CPF", patient.cpf) : field(pdf, "CNS", patient.cns)
      field(pdf, "Nascimento", birth(patient.birth_date) || "não informado")
    end

    def procedures(pdf, request)
      section(pdf, "Procedimentos")
      Signatures::Canonical.laudo_procedures(request).each do |item|
        pdf.text s("#{item['sigtap_code']} — #{item['label'] || NONE} (competência #{competence(item['competence'])}; " \
                   "quantidade #{item['quantity']}; #{ROLES.fetch(item['role'])})")
      end
    end

    # Data malformada não levanta (a mensagem do Date poderia carregar o valor): fica "não informado".
    def birth(value)
      value.present? ? Date.iso8601(value.to_s).strftime("%d/%m/%Y") : nil
    rescue ArgumentError, TypeError
      nil
    end

    def diagnosis(pdf, laudo)
      section(pdf, "Diagnóstico e justificativa")
      field(pdf, "CID principal", laudo.cid_principal)
      field(pdf, "CID secundário", laudo.cid_secondary)
      field(pdf, "Justificativa clínica", laudo.clinical_summary)
      field(pdf, "Achados", laudo.findings)
    end

    def aih(pdf, laudo)
      section(pdf, "Internação")
      field(pdf, "Caráter", CHARACTERS.fetch(laudo.character.to_s, laudo.character))
      field(pdf, "Clínica", [ laudo.clinic, SIH_CLINICS[laudo.clinic.to_s] ].compact_blank.join(" — "))
    end

    def requester(pdf, request)
      section(pdf, "Solicitante")
      professional = request.requester_user.professional
      field(pdf, "Nome", Screenings::Json.staff_name(request.requester_user))
      field(pdf, "CBO", "#{request.requester_cbo} #{Professionals::Cbo.find(request.requester_cbo)&.title}".strip)
      council = [ professional&.council, professional&.council_state, professional&.registration_number ].compact.join(" ")
      field(pdf, "Conselho", council)
    end

    # Emitida = tem número. Sem número (OCI em revisão, sem autorização): o bloco fica vazio.
    def authorizer(pdf, authorization)
      section(pdf, "Autorizador")
      if authorization&.number.present?
        field(pdf, "Número da autorização", authorization.number)
        field(pdf, "Validade", [ competence(authorization.valid_from_competence), competence(authorization.valid_until_competence) ].join(" a "))
        provider = authorization.care_offer.care_provider
        field(pdf, "Executante", [ provider.name, (provider.cnes ? "CNES #{provider.cnes}" : nil) ].compact.join(" — "))
      else
        field(pdf, "Número da autorização", nil)
        field(pdf, "Validade", nil)
        field(pdf, "Executante", nil)
      end
    end

    def competence(value) = value.present? ? "#{value[4, 2]}/#{value[0, 4]}" : NONE

    def signatures(pdf)
      pdf.move_down 30
      [ "Assinatura e carimbo do solicitante", "Assinatura e carimbo do autorizador" ].each do |label|
        pdf.stroke_horizontal_line 0, 250
        pdf.move_down 4
        pdf.text s(label)
        pdf.move_down 30
      end
    end
    private_class_method :section, :field, :establishment, :patient, :procedures, :birth, :diagnosis, :aih,
                         :requester, :authorizer, :competence, :signatures
  end
end
