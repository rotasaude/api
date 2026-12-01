# Complementar um pedido devolvido (ADR 0044; contrato §5, §13 G10, G12, G14;
# plano do api, Desvios 5 e 10): `returned` → `pending`, pela unidade que pediu.
#
# - quem: health_professional (senão missing_role) com vínculo ativo
#   (ProfessionalLink.active) na unidade solicitante — pedido de outra unidade
#   é registro de outro escopo por id: not_found (404); "o CBO do vínculo" é o do
#   primeiro vínculo ativo ali, por started_at, cujo CBO passa no
#   Requesters.check do alvo (nenhum passa → cbo_not_allowed);
# - corpo `{ justification, cid10?, ciap2?, suggested_color? }` (+ version):
#   chave ausente mantém o valor atual, chave com null limpa (G10). O par
#   resultante passa por Diagnosis.check com o mesmo CBO e kept_cid10 = o
#   CID-10 que já estava no pedido (G12: não é recusado para o enfermeiro);
# - a justificativa nova substitui a do pedido e vai no `reason` do evento
#   `pending` (o histórico); requested_at e a autoria não mudam;
# - due_on recalculado só se a cor efetiva (color ?? suggested_color, G14)
#   mudar, contando da data original do pedido (Desvio 5).
#
# Justificativa, diagnóstico e cor nunca em log, evento nem Result de recusa.
#
# Módulo 26b (Q6, Q13, Q34; pré-voo A-n11, A13): o pedido por laudo
# (authorization_kind apac, oci ou aih) aceita também `laudo` e `procedures`.
# - sem o interruptor care_regulation_apac (lido fora da transação, como o
#   dental_care) → invalid_target path authorization_kind; no BPA, `laudo` e
#   `procedures` com valor → invalid_request no path da chave;
# - o CBO do vínculo é o primeiro que registra CID-10 na consulta
#   (LaudoRequest, Q34; nenhum → cid10_not_allowed_for_cbo path laudo.cid10);
# - chave ausente mantém o guardado (A13); o resultado (enviado ou guardado,
#   com o cid10 resultante) passa pelo LaudoRules; com laudo, procedimentos ou
#   cid10 novos, o Regulation::SaveLaudo substitui os dois (laudo.version + 1);
# - Q35 (Task 15): laudo com a assinatura CONCLUÍDA (SignatureRequest `signed`
#   do RegulationLaudo) não muda — CID principal (cid10), CID secundário,
#   resumo, achados, caráter, clínica e procedimentos; só a justificativa do
#   26a (ciap2 e suggested_color seguem a regra do 26a, Q54: não estão no
#   canônico). Mudança → laudo_signed path laudo; igual (procedimentos em
#   qualquer ordem) passa sem revalidar no LaudoRules e sem subir a versão.
#   Pendente ou de volta ao papel: a regra da Task 5 (o pedido pendente assina
#   o laudo novo). Q57: o complemento de laudo não assinado é um ATO — o
#   LaudoRules roda na SIGTAP em vigor agora (código novo passa, código que
#   saiu é recusado) e o laudo é regravado (ou só tocado) com o instante do ato
#   (RegulationLaudo#act_at): o canônico passa à release e à competência dele. O
#   pedido de assinatura é travado (FOR UPDATE, lock_timeout curto como o
#   ReturnToPaper) antes da conferência: o laudo não muda entre o canônico
#   assinado e a gravação; assinatura em curso → stale_version (409).
# - Q67 (a): no pedido por laudo, só quem lê o laudo
#   (RegulationRequest#laudo_reader?: quem pediu OU o regulador) complementa,
#   e ainda passa na regra do 26a acima (vínculo na unidade, CBO); os outros
#   recebem not_found (404, o mesmo corpo do pedido que não existe, Q50), sem
#   nada conferido nem gravado. O BPA não muda;
# - onda final (item 1): os procedimentos são regravados pelo código
#   (Regulation::SaveLaudo) e o realizado mantém as marcas; tirar da lista o
#   solicitado já realizado, ou trocar o papel dele, → 422
#   procedure_already_performed (path procedures / procedures[i]), antes de
#   qualquer escrita (Q9).
module CareRegulation
  module Complement
    KEYS = %w[justification cid10 ciap2 suggested_color laudo procedures].freeze
    LAUDO_ONLY = %w[laudo procedures].freeze
    KEY_PATH_MAX = 64
    LOCK_TIMEOUT = Signatures::ReturnToPaper::LOCK_TIMEOUT

    module_function

    # -> Result.ok(request:) | fail(:invalid_request, details: { path: }) |
    # fail(:missing_role | :not_found | :cbo_not_allowed | :stale_version | :invalid_transition |
    # :invalid_cid10 | :invalid_ciap2 | :diagnosis_required | :cid10_not_allowed_for_cbo | :invalid_target |
    # :incompatible_secondary | :oci_principal_not_group_09 | :oci_needs_two_secondaries | :oci_needs_consultation |
    # :laudo_signed | :procedure_already_performed)
    # Trava do pedido de assinatura do laudo esgotada (assinatura em curso) → :stale_version.
    def call(request:, attrs:, version:, by:)
      # Q67 (a): o pedido por laudo só se complementa por quem lê o laudo; os
      # outros recebem o not_found do pedido que não existe (Q50), antes de
      # qualquer conferência do corpo.
      return Result.fail(:not_found) if LaudoRequest.laudo_kind?(request.authorization_kind) && !request.laudo_reader?(by)

      attrs = shape(attrs)
      return attrs if attrs.is_a?(Result)
      return invalid("version") unless version.is_a?(Integer)
      return invalid("justification") unless attrs["justification"].is_a?(String)
      return Result.fail(:missing_role) unless by&.has_role?("health_professional")

      laudo = LaudoRequest.laudo_kind?(request.authorization_kind)
      unless laudo
        extra = LAUDO_ONLY.find { |key| !attrs[key].nil? }
        return invalid(extra) if extra
      end
      # A-n11: o interruptor é lido fora da transação.
      return Result.fail(:invalid_target, details: { path: "authorization_kind" }) if laudo && !Regulation::ApacGate.usable?(Current.city)

      links = ProfessionalLink.active.joins(:professional)
                              .where(professionals: { user_id: by.id }, health_unit_id: request.requester_unit_id)
                              .order(:started_at, :id).to_a
      return Result.fail(:not_found) if links.empty?

      cbo = requester_cbo(request, links, laudo)
      return cbo if cbo.is_a?(Result)

      # O40: o interruptor é lido fora da transação.
      dental_care = DentalCare::Gate.usable?(Current.city)
      now = Time.current
      ApplicationRecord.transaction(requires_new: true) do
        request.lock!(Decide::LOCK)
        next Result.fail(:stale_version) if version != request.version
        next Result.fail(:invalid_transition) unless request.status == "returned"

        changes = values(request, attrs, cbo, dental_care)
        next changes if changes.is_a?(Result)

        laudo_change = laudo ? laudo_values(request, attrs, changes.fetch(:cid10), now) : nil
        next laudo_change if laudo_change.is_a?(Result)

        resulting = request.color || changes.fetch(:suggested_color)
        if resulting != request.effective_color
          changes[:due_on] = Deadlines.due_on(requested_at: request.requested_at, color: resulting)
        end

        transitioned = Transition.call(request: request, to: "pending", by: by, reason: changes.fetch(:justification),
                                       version: version, changes: changes, event: "complemented")
        # A versão já foi conferida sob a trava: só falha por erro de programação.
        raise ArgumentError, "complemento recusado: #{transitioned.reason}" unless transitioned.ok?

        # Q57: o ato do laudo não assinado (regravado, ou só tocado sem mudança) fixa a release do canônico.
        case laudo_change
        when Hash then Regulation::SaveLaudo.call(request: request, values: laudo_change, now: now)
        when :touch then request.laudo.touch(time: now)
        end
        Result.ok(request: request)
      end
    rescue ActiveRecord::LockWaitTimeout
      # A assinatura do laudo está em curso (o lote segura o pedido durante o
      # PSC): o savepoint desfaz tudo (nada foi gravado antes, Q9) → reler e tentar de novo.
      Result.fail(:stale_version)
    end

    # Só um Hash de chaves conhecidas.
    def shape(attrs)
      return invalid("body") unless attrs.respond_to?(:to_h) && !attrs.is_a?(Array)

      hash = attrs.to_h.stringify_keys
      unknown = (hash.keys - KEYS).first
      unknown ? invalid(unknown.to_s[0, KEY_PATH_MAX]) : hash
    end

    # -> Hash a gravar | Result (recusa). Ausente mantém; null limpa. Quando o
    # cid10 vem ausente, o atual entra como kept (nem revalidado nem recusado);
    # com null não há o que manter.
    def values(request, attrs, cbo, dental_care)
      cid10 = attrs.fetch("cid10", nil)
      kept = attrs.key?("cid10") && attrs["cid10"].nil? ? nil : request.cid10
      ciap2 = attrs.key?("ciap2") ? attrs["ciap2"] : request.ciap2
      diagnosis = Diagnosis.check(cbo: cbo, cid10: cid10, ciap2: ciap2, kept_cid10: kept, dental_care: dental_care)
      return diagnosis if diagnosis.failure?

      text = attrs.fetch("justification").strip
      return invalid("justification") unless Catalog::JUSTIFICATION.cover?(text.length)

      color = attrs.key?("suggested_color") ? attrs["suggested_color"] : request.suggested_color
      return invalid("suggested_color") unless Catalog::COLORS.include?(color)

      { justification: text, cid10: diagnosis.payload[:cid10], ciap2: diagnosis.payload[:ciap2], suggested_color: color }
    end

    # O CBO do vínculo: o primeiro que passa no Requesters.check do alvo; no
    # pedido por laudo, o primeiro que registra CID-10 na consulta (Q34).
    def requester_cbo(request, links, laudo)
      codes = links.map(&:cbo_code)
      if laudo
        kind = Consultation.where(id: request.consultation_id).pick(:kind)
        cbo = codes.find { |code| LaudoRequest.requester_refusal(cbo: code, consultation_kind: kind).nil? }
        return cbo || Result.fail(:cid10_not_allowed_for_cbo, details: { path: "laudo.cid10" })
      end

      target = target_of(request)
      codes.find { |code| Requesters.check(cbo: code, target: target) == :ok } || Result.fail(:cbo_not_allowed)
    end

    # -> nil (assinado e igual: nada muda) | :touch (não assinado e nada enviado
    # que mude: A13, só o instante do ato) | payload do LaudoRules a gravar | Result (recusa).
    # Q57: não assinado, o LaudoRules na SIGTAP em vigor no ato (agora), a
    # mesma que o canônico vai ler pelo act_at do laudo.
    # Q35: assinado, compara antes — igual, nada a revalidar (uma SIGTAP nova
    # não prende o complemento); diferente, laudo_signed.
    def laudo_values(request, attrs, cid10, now)
      sent = LAUDO_ONLY.any? { |key| attrs.key?(key) }
      changed_cid = cid10 != request.cid10
      if signed_laudo?(request)
        return laudo_signed if changed_cid
        return nil unless sent

        same = same_laudo?(request, attrs)
        return same if same.is_a?(Result)

        return same ? nil : laudo_signed
      end

      rules = LaudoRequest.check(kind: request.authorization_kind, target_code: request.target_code, cid10: cid10,
                                 laudo: attrs.fetch("laudo") { LaudoRequest.stored_laudo(request) },
                                 procedures: attrs.fetch("procedures") { LaudoRequest.stored_procedures(request) },
                                 release: Terminology::Sigtap.release_in_force(now))
      return rules if rules.failure?
      return :touch unless sent || changed_cid

      performed = performed_refusal(request, rules.payload.fetch(:procedures))
      performed || rules.payload
    end

    # Onda final (item 1): o solicitado já realizado (performed_at) fica na
    # lista e no mesmo papel — as marcas são do realizado ligado ou da marca à
    # mão da regulação. Tirar → path procedures; trocar o papel → path
    # procedures[i]. Lido sob a trava do pedido (quem marca trava o pedido antes).
    def performed_refusal(request, procedures)
      performed = RegulationRequestedProcedure.where(regulation_request_id: request.id).where.not(performed_at: nil)
                                              .pluck(:sigtap_code, :role).to_h
      return nil if performed.empty?

      sent = procedures.map { |item| item[:sigtap_code] }
      return Result.fail(:procedure_already_performed, details: { path: "procedures" }) unless (performed.keys - sent).empty?

      index = procedures.index { |item| performed.key?(item[:sigtap_code]) && performed[item[:sigtap_code]] != item[:role] }
      index && Result.fail(:procedure_already_performed, details: { path: "procedures[#{index}]" })
    end

    # Q35: trava o pedido de assinatura do laudo e diz se está concluída. Espera
    # curta, como o ReturnToPaper (decisão do item 3): a assinatura em curso
    # vira LockWaitTimeout → stale_version (409, reler e tentar de novo).
    def signed_laudo?(request)
      laudo = request.laudo
      return false unless laudo

      ApplicationRecord.connection.execute("SET LOCAL lock_timeout = '#{LOCK_TIMEOUT}'")
      SignatureRequest.lock.find_by(document_type: "RegulationLaudo", document_id: laudo.id)&.status == "signed"
    end

    # O enviado é o guardado? -> true | false | Result (recusa do LaudoRules).
    # Texto sem os espaços das pontas (vazio = null), CID sem ponto e em
    # maiúscula; procedimentos normalizados como no LaudoRules (mesmas recusas,
    # ex.: quantidade que não é inteiro) e comparados como conjunto (código,
    # papel e quantidade), sem ordem. Chave ausente = o guardado. Laudo que não é objeto = diferente.
    def same_laudo?(request, attrs)
      laudo = request.laudo
      if attrs.key?("laudo")
        sent = attrs["laudo"]
        return false unless sent.is_a?(Hash)

        sent = sent.to_h.stringify_keys
        stored = [ laudo.clinical_summary, laudo.cid_secondary, laudo.findings, laudo.character, laudo.clinic ]
        given = [ comparable(sent["clinical_summary"]), comparable(sent["cid_secondary"])&.delete(".")&.upcase,
                  comparable(sent["findings"]), comparable(sent["character"]), comparable(sent["clinic"]) ]
        return false unless given == stored.map { |value| comparable(value) }
      end
      return true unless attrs.key?("procedures")

      list = Regulation::LaudoRules.procedure_values(attrs["procedures"], request.target_code)
      return list if list.is_a?(Result)

      given = list.map { |item| item.values_at(:sigtap_code, :role, :quantity) }
      given.sort_by(&:to_s) == request.requested_procedures.map { |row| [ row.sigtap_code, row.role, row.quantity ] }.sort_by(&:to_s)
    end

    def comparable(value) = value.is_a?(String) ? value.strip.presence : value

    def laudo_signed = Result.fail(:laudo_signed, details: { path: "laudo" })

    # O alvo do pedido para o Requesters.check (tipo, código e grupo), sem
    # revalidar a regulabilidade: o pedido já foi aceito e o alvo nunca muda.
    def target_of(request)
      group = if request.target_type == "procedure" then "procedure"
              elsif request.target_code.start_with?(Catalog::DENTIST_PREFIX) then "dental"
              else "medical"
              end
      Target.new(type: request.target_type, code: request.target_code, name: request.target_name, group: group,
                 label: request.target_name)
    end

    def invalid(path) = Result.fail(:invalid_request, details: { path: path })
    private_class_method :shape, :values, :requester_cbo, :laudo_values, :performed_refusal, :signed_laudo?, :same_laudo?,
                         :comparable, :laudo_signed, :target_of, :invalid
  end
end
