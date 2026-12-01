-- Triggers do banco de CIDADE. Fonte ÚNICA: executado pela migração que os
-- criou E por lib/tasks/city.rake (load_city_schema), depois de carregar
-- db/city_schema.rb — o dump em Ruby não representa trigger, e sem isto os
-- bancos carregados do dump (testes, dev) ficariam sem a proteção.
-- Idempotente: pode rodar quantas vezes for preciso.
--
-- O que isto defende: bug de aplicação, update_all/delete_all, TRUNCATE
-- acidental, um psql aberto com o papel de runtime da cidade — qualquer
-- caminho que fale SQL sem passar pelo modelo. O que isto NÃO defende: o
-- DONO das tabelas. O papel de runtime da cidade é o dono (owner) de
-- protocol_contributions/protocol_signatures/protocol_activations, e o dono
-- de uma tabela sempre pode DROP TRIGGER ou ALTER TABLE ... DISABLE TRIGGER
-- nela — nenhum trigger BEFORE impede isso. A garantia aqui é contra erro e
-- acidente, não contra um adversário com a credencial de dono.

CREATE OR REPLACE FUNCTION rota_append_only() RETURNS trigger AS $fn$
BEGIN
  RAISE EXCEPTION '% is append-only: % refused', TG_TABLE_NAME, TG_OP;
END;
$fn$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS protocol_contributions_append_only ON protocol_contributions;
CREATE TRIGGER protocol_contributions_append_only
  BEFORE UPDATE OR DELETE ON protocol_contributions
  FOR EACH ROW EXECUTE FUNCTION rota_append_only();

-- TRUNCATE não dispara trigger de linha (não há OLD/NEW por linha para uma
-- operação que esvazia a tabela inteira de uma vez) — só um trigger de
-- ESTATUTO (FOR EACH STATEMENT) o vê. rota_append_only não referencia
-- OLD/NEW, então a mesma função serve os dois níveis.
DROP TRIGGER IF EXISTS protocol_contributions_append_only_truncate ON protocol_contributions;
CREATE TRIGGER protocol_contributions_append_only_truncate
  BEFORE TRUNCATE ON protocol_contributions
  FOR EACH STATEMENT EXECUTE FUNCTION rota_append_only();

DROP TRIGGER IF EXISTS protocol_signatures_append_only ON protocol_signatures;
CREATE TRIGGER protocol_signatures_append_only
  BEFORE UPDATE OR DELETE ON protocol_signatures
  FOR EACH ROW EXECUTE FUNCTION rota_append_only();

DROP TRIGGER IF EXISTS protocol_signatures_append_only_truncate ON protocol_signatures;
CREATE TRIGGER protocol_signatures_append_only_truncate
  BEFORE TRUNCATE ON protocol_signatures
  FOR EACH STATEMENT EXECUTE FUNCTION rota_append_only();

DROP TRIGGER IF EXISTS protocol_activations_append_only ON protocol_activations;
CREATE TRIGGER protocol_activations_append_only
  BEFORE UPDATE OR DELETE ON protocol_activations
  FOR EACH ROW EXECUTE FUNCTION rota_append_only();

DROP TRIGGER IF EXISTS protocol_activations_append_only_truncate ON protocol_activations;
CREATE TRIGGER protocol_activations_append_only_truncate
  BEFORE TRUNCATE ON protocol_activations
  FOR EACH STATEMENT EXECUTE FUNCTION rota_append_only();

-- citizen_verifications (spec 2026-09-24-citizen-presencial-verification §3):
-- só acréscimo, exceto preencher a revogação UMA vez. Quem validou, quando e
-- para qual cidadão nunca mudam; uma linha nunca é apagada.
--
-- to_regclass guarda os dois DROP/CREATE TRIGGER: este arquivo único é
-- executado tanto pela migração que criou citizen_verifications (mais nova)
-- quanto pela migração mais antiga que criou protocol_signatures (achado ao
-- rodar a suíte: um replay do zero passa por ELA primeiro, antes da tabela
-- citizen_verifications existir — sem a guarda, "relation does not exist").
-- A própria função não referencia a tabela, então não precisa de guarda.
CREATE OR REPLACE FUNCTION rota_citizen_verification_guard() RETURNS trigger AS $fn$
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'citizen_verifications is append-only: DELETE refused';
  END IF;
  IF OLD.revoked_at IS NOT NULL THEN
    RAISE EXCEPTION 'citizen_verifications: already revoked';
  END IF;
  IF NEW.id IS DISTINCT FROM OLD.id
     OR NEW.citizen_id IS DISTINCT FROM OLD.citizen_id
     OR NEW.verified_by_user_id IS DISTINCT FROM OLD.verified_by_user_id
     OR NEW.verified_at IS DISTINCT FROM OLD.verified_at
     OR NEW.created_at IS DISTINCT FROM OLD.created_at THEN
    RAISE EXCEPTION 'citizen_verifications: only the revocation columns may change';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

DO $do$
BEGIN
  IF to_regclass('public.citizen_verifications') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS citizen_verifications_guard ON citizen_verifications';
    EXECUTE 'CREATE TRIGGER citizen_verifications_guard
      BEFORE UPDATE OR DELETE ON citizen_verifications
      FOR EACH ROW EXECUTE FUNCTION rota_citizen_verification_guard()';

    EXECUTE 'DROP TRIGGER IF EXISTS citizen_verifications_append_only_truncate ON citizen_verifications';
    EXECUTE 'CREATE TRIGGER citizen_verifications_append_only_truncate
      BEFORE TRUNCATE ON citizen_verifications
      FOR EACH STATEMENT EXECUTE FUNCTION rota_append_only()';
  END IF;
END
$do$;

-- Módulo 32a (ADR 0050, R4; plano, Desvio 6; contrato §14 Q5): a marca da
-- fusão do paciente provisório. Verdadeira só com rota.patient_merge = 'on'
-- (Urgency::Merge.with_marker: SET LOCAL num savepoint, como a
-- rota.draft_admin) e quando a linha muda SÓ patient_id (e updated_at), do
-- provisório para o merged_into_id gravado nele. Cada guarda que recusa
-- trocar o paciente a chama no topo, com to_jsonb(OLD) e to_jsonb(NEW): a
-- linha inteira, de qualquer tabela. PL/pgSQL, não SQL: o corpo em SQL é
-- conferido contra o catálogo na criação, e um replay do zero recria esta
-- função antes de patients (e das colunas da fusão) existir; aqui a consulta
-- só é planejada sob a marca. coalesce: numa sessão que nunca viu a marca,
-- current_setting(..., true) é NULL.
CREATE OR REPLACE FUNCTION rota_patient_merge_ok(old_row jsonb, new_row jsonb) RETURNS boolean AS $fn$
BEGIN
  IF coalesce(current_setting('rota.patient_merge', true), '') <> 'on'
     OR (old_row ->> 'patient_id') IS NULL OR (new_row ->> 'patient_id') IS NULL
     OR (new_row - ARRAY['patient_id', 'updated_at']) IS DISTINCT FROM (old_row - ARRAY['patient_id', 'updated_at']) THEN
    RETURN false;
  END IF;
  RETURN EXISTS (SELECT 1 FROM patients p
                 WHERE p.id = (old_row ->> 'patient_id')::uuid AND p.unidentified
                   AND p.merged_into_id = (new_row ->> 'patient_id')::uuid);
END;
$fn$ LANGUAGE plpgsql STABLE;

-- attendances (spec 2026-09-24-citizen-attendance-check-in §3; ADR 0018): só
-- acréscimo, exceto encerrar UMA vez. O check-in nunca muda. A chamada também
-- não, com UMA exceção (rascunho órfão, card api#51): sob a marca
-- rota.draft_admin (Consultation.with_draft_admin), o atendimento in_care que
-- continua in_care pode trocar quem chamou (para alguém), com o mesmo called_at.
-- coalesce na marca: sem ela, numa sessão que nunca viu a marca, o NULL de
-- current_setting(..., true) dentro do NOT (...) desligaria a recusa.
-- Módulo 32a (ADR 0050): a origem, o paciente do walk_in e a senha do dia
-- também são do check-in e nunca mudam.
CREATE OR REPLACE FUNCTION rota_attendance_guard() RETURNS trigger AS $fn$
BEGIN
  -- Módulo 32a (ADR 0050, R4): a fusão do provisório só troca `patient_id`, sob a marca.
  IF TG_OP = 'UPDATE' AND rota_patient_merge_ok(to_jsonb(OLD), to_jsonb(NEW)) THEN
    RETURN NEW;
  END IF;
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'attendances is append-only: DELETE refused';
  END IF;
  IF OLD.status = 'closed' THEN
    RAISE EXCEPTION 'attendances: already closed';
  END IF;
  IF NEW.id IS DISTINCT FROM OLD.id
     OR NEW.triage_id IS DISTINCT FROM OLD.triage_id
     OR NEW.appointment_id IS DISTINCT FROM OLD.appointment_id
     OR NEW.citizen_id IS DISTINCT FROM OLD.citizen_id
     OR NEW.health_unit_id IS DISTINCT FROM OLD.health_unit_id
     OR NEW.checked_in_by_user_id IS DISTINCT FROM OLD.checked_in_by_user_id
     OR NEW.checked_in_at IS DISTINCT FROM OLD.checked_in_at
     OR NEW.check_in_method IS DISTINCT FROM OLD.check_in_method
     OR NEW.exception_reason IS DISTINCT FROM OLD.exception_reason
     OR NEW.origin_kind IS DISTINCT FROM OLD.origin_kind
     OR NEW.patient_id IS DISTINCT FROM OLD.patient_id
     OR NEW.ticket IS DISTINCT FROM OLD.ticket
     OR NEW.ticket_on IS DISTINCT FROM OLD.ticket_on
     OR NEW.created_at IS DISTINCT FROM OLD.created_at THEN
    RAISE EXCEPTION 'attendances: the check-in columns never change';
  END IF;
  IF OLD.called_at IS NOT NULL
     AND (NEW.called_at IS DISTINCT FROM OLD.called_at OR NEW.called_by_user_id IS DISTINCT FROM OLD.called_by_user_id)
     AND NOT (coalesce(current_setting('rota.draft_admin', true), '') = 'on'
              AND OLD.status = 'in_care' AND NEW.status = 'in_care'
              AND NEW.called_at IS NOT DISTINCT FROM OLD.called_at
              AND NEW.called_by_user_id IS NOT NULL) THEN
    RAISE EXCEPTION 'attendances: the call never changes';
  END IF;
  IF NEW.status IS DISTINCT FROM OLD.status
     AND NOT ((OLD.status = 'waiting' AND NEW.status = 'in_care')
          OR (OLD.status = 'waiting' AND NEW.status = 'closed'
              AND NEW.outcome IN ('left', 'scheduled_from_screening', 'oriented', 'referred'))
          OR (OLD.status = 'in_care' AND NEW.status = 'closed'
              AND NEW.outcome NOT IN ('left', 'scheduled_from_screening', 'oriented'))
          -- Módulo 32a (Desvio 13; §14 Q10, Q25): quem já está com o médico
          -- sai como left só com o desfecho de evasão (ou registro por
          -- engano) do encontro, gravado antes na mesma transação.
          OR (OLD.status = 'in_care' AND NEW.status = 'closed' AND NEW.outcome = 'left'
              AND EXISTS (SELECT 1 FROM urgency_encounters e JOIN urgency_outcomes o ON o.urgency_encounter_id = e.id
                          WHERE e.attendance_id = NEW.id
                            AND o.kind IN ('left_without_care', 'left_against_advice', 'registered_in_error')))) THEN
    RAISE EXCEPTION 'attendances: invalid transition % -> %', OLD.status, NEW.status;
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

DO $do$
BEGIN
  IF to_regclass('public.attendances') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS attendances_guard ON attendances';
    EXECUTE 'CREATE TRIGGER attendances_guard
      BEFORE UPDATE OR DELETE ON attendances
      FOR EACH ROW EXECUTE FUNCTION rota_attendance_guard()';

    EXECUTE 'DROP TRIGGER IF EXISTS attendances_append_only_truncate ON attendances';
    EXECUTE 'CREATE TRIGGER attendances_append_only_truncate
      BEFORE TRUNCATE ON attendances
      FOR EACH STATEMENT EXECUTE FUNCTION rota_append_only()';
  END IF;
END
$do$;

-- attendances nasce waiting (critério de fechamento do módulo 13): sem chamada
-- nem desfecho no INSERT. O CHECK ck_attendances_closing sozinho aceitaria uma
-- linha in_care ou closed coerente; a chamada e o desfecho só chegam pelas
-- transições do rota_attendance_guard.
-- Módulo 32a (ADR 0050; plano, Desvio 2): a origem vazia é deduzida do par
-- (quem insere sem ela — linhas cruas do 13 — continua válido; sem par fica
-- nula e o ck_attendances_origin recusa), e o walk_in só nasce numa UPA.
CREATE OR REPLACE FUNCTION rota_attendance_insert_guard() RETURNS trigger AS $fn$
BEGIN
  IF NEW.origin_kind IS NULL THEN
    NEW.origin_kind := CASE WHEN NEW.triage_id IS NOT NULL THEN 'triage'
                            WHEN NEW.appointment_id IS NOT NULL THEN 'appointment' END;
  END IF;
  IF NEW.origin_kind = 'walk_in'
     AND NOT EXISTS (SELECT 1 FROM health_units u WHERE u.id = NEW.health_unit_id AND u.kind = 'upa') THEN
    RAISE EXCEPTION 'attendances: walk_in only at an upa';
  END IF;
  IF NEW.status IS DISTINCT FROM 'waiting'
     OR NEW.called_at IS NOT NULL OR NEW.called_by_user_id IS NOT NULL
     OR NEW.outcome IS NOT NULL OR NEW.closed_at IS NOT NULL OR NEW.closed_by_user_id IS NOT NULL
     OR NEW.referral_unit_id IS NOT NULL OR NEW.referral_note IS NOT NULL OR NEW.referral_regulated THEN
    RAISE EXCEPTION 'attendances: born waiting, without call or outcome';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

DO $do$
BEGIN
  IF to_regclass('public.attendances') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS attendances_born_waiting ON attendances';
    EXECUTE 'CREATE TRIGGER attendances_born_waiting
      BEFORE INSERT ON attendances
      FOR EACH ROW EXECUTE FUNCTION rota_attendance_insert_guard()';
  END IF;
END
$do$;

-- Pedido de agendamento (ADR 0019): só acréscimo; a origem nunca muda; encerrado não muda.
-- Mover para outra unidade (api#29) encerra este como `moved` e cria outro com
-- moved_from_request_id; a ligação também nunca muda.
-- Módulo 17 (ADR 0029): a unidade de destino nula (fila "sem unidade") recebe uma unidade UMA vez; depois nunca muda.
-- Módulo 23 (ADR 0040): a inscrição de origem do pedido da linha (kind care_line) também nunca muda.
-- Módulo 26a (ADR 0044): o pedido de regulação de origem (kind regulated) também nunca muda.
CREATE OR REPLACE FUNCTION rota_appointment_request_guard() RETURNS trigger AS $fn$
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'appointment_requests is append-only: DELETE refused';
  END IF;
  -- Exclusão LGPD (ADR 0026, ADR 0029): o texto livre do remarque sai também
  -- do pedido encerrado. Só a nota indo a NULL; qualquer outra coluna (até
  -- updated_at) mudando junto é recusada. A exceção não é só da exclusão:
  -- qualquer caminho pode apagar a nota de um encerrado (só remove o dado).
  IF OLD.status = 'closed'
     AND OLD.reschedule_note IS NOT NULL AND NEW.reschedule_note IS NULL
     AND (to_jsonb(NEW) - 'reschedule_note') = (to_jsonb(OLD) - 'reschedule_note') THEN
    RETURN NEW;
  END IF;
  IF OLD.status = 'closed' THEN
    RAISE EXCEPTION 'appointment_requests: already closed';
  END IF;
  IF NEW.id IS DISTINCT FROM OLD.id
     OR NEW.origin_attendance_id IS DISTINCT FROM OLD.origin_attendance_id
     OR NEW.citizen_id IS DISTINCT FROM OLD.citizen_id
     OR NEW.root_triage_id IS DISTINCT FROM OLD.root_triage_id
     OR NEW.origin_unit_id IS DISTINCT FROM OLD.origin_unit_id
     OR (OLD.target_unit_id IS NOT NULL AND NEW.target_unit_id IS DISTINCT FROM OLD.target_unit_id)
     OR NEW.origin_triage_id IS DISTINCT FROM OLD.origin_triage_id
     OR NEW.kind IS DISTINCT FROM OLD.kind
     OR NEW.note IS DISTINCT FROM OLD.note
     OR NEW.moved_from_request_id IS DISTINCT FROM OLD.moved_from_request_id
     OR NEW.origin_screening_id IS DISTINCT FROM OLD.origin_screening_id
     OR NEW.origin_care_line_enrollment_id IS DISTINCT FROM OLD.origin_care_line_enrollment_id
     OR NEW.origin_regulation_request_id IS DISTINCT FROM OLD.origin_regulation_request_id
     OR NEW.created_at IS DISTINCT FROM OLD.created_at THEN
    RAISE EXCEPTION 'appointment_requests: the origin columns never change';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

-- Módulo 23 (ADR 0040): a raiz da triagem só falta no pedido com origem num
-- atendimento quando a cadeia desse atendimento também não tem raiz (o do
-- horário de um pedido da linha de cuidado). Atendimento de triagem, ou de
-- horário de pedido com raiz, exige a raiz (ck_appointment_requests_care_line
-- cobre o resto). A cópia do Drain leva a raiz do pedido de origem.
CREATE OR REPLACE FUNCTION rota_appointment_request_root_guard() RETURNS trigger AS $fn$
BEGIN
  IF NEW.root_triage_id IS NULL AND NEW.origin_attendance_id IS NOT NULL THEN
    IF EXISTS (SELECT 1 FROM attendances a
                 LEFT JOIN appointments ap ON ap.id = a.appointment_id
                 LEFT JOIN appointment_requests r ON r.id = ap.request_id
                WHERE a.id = NEW.origin_attendance_id
                  AND (a.triage_id IS NOT NULL OR r.root_triage_id IS NOT NULL)) THEN
      RAISE EXCEPTION 'appointment_requests: the attendance chain has a root triage';
    END IF;
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

-- Horário (ADR 0019): só acréscimo e as transições previstas; o que foi marcado nunca muda.
-- `moved` (api#29): o horário foi para outra unidade, num horário novo ligado a este.
CREATE OR REPLACE FUNCTION rota_appointment_guard() RETURNS trigger AS $fn$
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'appointments is append-only: DELETE refused';
  END IF;
  IF OLD.status IN ('checked_in', 'cancelled_by_citizen', 'expired', 'no_show', 'moved') THEN
    RAISE EXCEPTION 'appointments: already ended';
  END IF;
  IF NEW.id IS DISTINCT FROM OLD.id
     OR NEW.request_id IS DISTINCT FROM OLD.request_id
     OR NEW.citizen_id IS DISTINCT FROM OLD.citizen_id
     OR NEW.health_unit_id IS DISTINCT FROM OLD.health_unit_id
     OR NEW.scheduled_at IS DISTINCT FROM OLD.scheduled_at
     OR NEW.scheduled_by_user_id IS DISTINCT FROM OLD.scheduled_by_user_id
     OR NEW.confirmation_deadline_at IS DISTINCT FROM OLD.confirmation_deadline_at
     OR NEW.moved_from_appointment_id IS DISTINCT FROM OLD.moved_from_appointment_id
     OR NEW.professional_id IS DISTINCT FROM OLD.professional_id
     OR NEW.appointment_type_key IS DISTINCT FROM OLD.appointment_type_key
     OR NEW.ends_at IS DISTINCT FROM OLD.ends_at
     OR NEW.shift_id IS DISTINCT FROM OLD.shift_id
     OR NEW.booking_kind IS DISTINCT FROM OLD.booking_kind
     OR NEW.fit_in_reason IS DISTINCT FROM OLD.fit_in_reason
     OR NEW.created_at IS DISTINCT FROM OLD.created_at THEN
    RAISE EXCEPTION 'appointments: the scheduled columns never change';
  END IF;
  IF NEW.status IS DISTINCT FROM OLD.status
     AND NOT ((OLD.status = 'scheduled' AND NEW.status IN ('confirmed', 'cancelled_by_citizen', 'expired', 'moved'))
          OR (OLD.status = 'confirmed' AND NEW.status IN ('checked_in', 'cancelled_by_citizen', 'no_show', 'moved'))) THEN
    RAISE EXCEPTION 'appointments: invalid transition % -> %', OLD.status, NEW.status;
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

DO $do$
BEGIN
  IF to_regclass('public.appointment_requests') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS appointment_requests_guard ON appointment_requests';
    EXECUTE 'CREATE TRIGGER appointment_requests_guard
      BEFORE UPDATE OR DELETE ON appointment_requests
      FOR EACH ROW EXECUTE FUNCTION rota_appointment_request_guard()';
    EXECUTE 'DROP TRIGGER IF EXISTS appointment_requests_append_only_truncate ON appointment_requests';
    EXECUTE 'CREATE TRIGGER appointment_requests_append_only_truncate
      BEFORE TRUNCATE ON appointment_requests
      FOR EACH STATEMENT EXECUTE FUNCTION rota_append_only()';
    EXECUTE 'DROP TRIGGER IF EXISTS appointment_requests_root_guard ON appointment_requests';
    EXECUTE 'CREATE TRIGGER appointment_requests_root_guard
      BEFORE INSERT ON appointment_requests
      FOR EACH ROW EXECUTE FUNCTION rota_appointment_request_root_guard()';
  END IF;
  IF to_regclass('public.appointments') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS appointments_guard ON appointments';
    EXECUTE 'CREATE TRIGGER appointments_guard
      BEFORE UPDATE OR DELETE ON appointments
      FOR EACH ROW EXECUTE FUNCTION rota_appointment_guard()';
    EXECUTE 'DROP TRIGGER IF EXISTS appointments_append_only_truncate ON appointments';
    EXECUTE 'CREATE TRIGGER appointments_append_only_truncate
      BEFORE TRUNCATE ON appointments
      FOR EACH STATEMENT EXECUTE FUNCTION rota_append_only()';
  END IF;
END
$do$;

-- report_snapshots (ADR 0010): o relatório é PROVA do que foi respondido, sob
-- a versão exata do protocolo — nunca muda depois de criado. Continua
-- permitido o que o próprio app faz: reassinar (signature, CityReports::Resign
-- na rotação de chave), expirar o link (expires_at — "corrigir" um relatório é
-- expirar o token e gerar outro; updated_at acompanha um update pelo modelo) e
-- apagar (PurgeExpiredReportsJob). TRUNCATE fica de fora de propósito: esvaziar
-- a tabela é uma purga, que DELETE já pode fazer.
CREATE OR REPLACE FUNCTION rota_report_snapshot_guard() RETURNS trigger AS $fn$
BEGIN
  IF NEW.id IS DISTINCT FROM OLD.id
     OR NEW.triage_id IS DISTINCT FROM OLD.triage_id
     OR NEW.protocol_definition_id IS DISTINCT FROM OLD.protocol_definition_id
     OR NEW.outcome IS DISTINCT FROM OLD.outcome
     OR NEW.payload IS DISTINCT FROM OLD.payload
     OR NEW.token IS DISTINCT FROM OLD.token
     OR NEW.created_at IS DISTINCT FROM OLD.created_at THEN
    RAISE EXCEPTION 'report_snapshots is immutable: only signature and expires_at may change';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

DO $do$
BEGIN
  IF to_regclass('public.report_snapshots') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS report_snapshots_immutable ON report_snapshots';
    EXECUTE 'CREATE TRIGGER report_snapshots_immutable
      BEFORE UPDATE ON report_snapshots
      FOR EACH ROW EXECUTE FUNCTION rota_report_snapshot_guard()';
  END IF;
END
$do$;

-- consents (ADR 0008; critério de fechamento do módulo 02): o consentimento é
-- prova do que o cidadão aceitou. Só acréscimo, exceto preencher a revogação
-- UMA vez. Versão, hash do texto, canal, data e conversa nunca mudam; uma
-- linha nunca é apagada. evidence (e updated_at) continua mudando: city:rotate_key
-- recifra a coluna com a chave nova.
CREATE OR REPLACE FUNCTION rota_consent_guard() RETURNS trigger AS $fn$
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'consents is append-only: DELETE refused';
  END IF;
  IF OLD.revoked_at IS NOT NULL AND NEW.revoked_at IS DISTINCT FROM OLD.revoked_at THEN
    RAISE EXCEPTION 'consents: already revoked';
  END IF;
  IF NEW.id IS DISTINCT FROM OLD.id
     OR NEW.conversation_id IS DISTINCT FROM OLD.conversation_id
     OR NEW.version IS DISTINCT FROM OLD.version
     OR NEW.policy_text_sha IS DISTINCT FROM OLD.policy_text_sha
     OR NEW.channel IS DISTINCT FROM OLD.channel
     OR NEW.given_at IS DISTINCT FROM OLD.given_at
     OR NEW.created_at IS DISTINCT FROM OLD.created_at THEN
    RAISE EXCEPTION 'consents: only revoked_at (once) and evidence may change';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS consents_guard ON consents;
CREATE TRIGGER consents_guard
  BEFORE UPDATE OR DELETE ON consents
  FOR EACH ROW EXECUTE FUNCTION rota_consent_guard();

DROP TRIGGER IF EXISTS consents_append_only_truncate ON consents;
CREATE TRIGGER consents_append_only_truncate
  BEFORE TRUNCATE ON consents
  FOR EACH STATEMENT EXECUTE FUNCTION rota_append_only();

-- protocol_definitions (ADR 0009; F-03.14 e critério de fechamento do módulo
-- 03): uma versão nunca é apagada — aposentar é mudar o status — e, depois de
-- publicada, definition/name/version não mudam mais: triagem e relatório
-- apontam para ESTA linha (imutabilidade por versão). draft e in_review
-- continuam editáveis. O status só anda para frente: published/active nunca
-- voltam a draft/in_review, e retired é final. published <-> active é o
-- ciclo de ativação e reversão (Protocols::Activate / RevertActivation).
CREATE OR REPLACE FUNCTION rota_protocol_definition_guard() RETURNS trigger AS $fn$
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'protocol_definitions: DELETE refused (retire the version instead)';
  END IF;
  IF OLD.status IN ('draft', 'in_review') THEN
    RETURN NEW;
  END IF;
  IF NEW.id IS DISTINCT FROM OLD.id
     OR NEW.definition IS DISTINCT FROM OLD.definition
     OR NEW.name IS DISTINCT FROM OLD.name
     OR NEW.version IS DISTINCT FROM OLD.version
     OR NEW.created_at IS DISTINCT FROM OLD.created_at THEN
    RAISE EXCEPTION 'protocol_definitions: content is frozen once published';
  END IF;
  IF OLD.status = 'retired' AND NEW.status <> 'retired' THEN
    RAISE EXCEPTION 'protocol_definitions: retired is final';
  END IF;
  IF NEW.status IN ('draft', 'in_review') THEN
    RAISE EXCEPTION 'protocol_definitions: a published version cannot go back to %', NEW.status;
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS protocol_definitions_guard ON protocol_definitions;
CREATE TRIGGER protocol_definitions_guard
  BEFORE UPDATE OR DELETE ON protocol_definitions
  FOR EACH ROW EXECUTE FUNCTION rota_protocol_definition_guard();

DROP TRIGGER IF EXISTS protocol_definitions_append_only_truncate ON protocol_definitions;
CREATE TRIGGER protocol_definitions_append_only_truncate
  BEFORE TRUNCATE ON protocol_definitions
  FOR EACH STATEMENT EXECUTE FUNCTION rota_append_only();

-- consent_terms (ADR-0013; F-06.13): o termo é append-only. O consentimento
-- do cidadão aponta para a versão e o hash do texto — mudar ou apagar um termo
-- publicado reescreveria o que ele aceitou. Versão nova é linha nova
-- (rake city:consent_term:publish). Sem trigger de TRUNCATE, como em
-- report_snapshots: a garantia é contra UPDATE/DELETE de linha.
DO $do$
BEGIN
  IF to_regclass('public.consent_terms') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS consent_terms_append_only ON consent_terms';
    EXECUTE 'CREATE TRIGGER consent_terms_append_only
      BEFORE UPDATE OR DELETE ON consent_terms
      FOR EACH ROW EXECUTE FUNCTION rota_append_only()';
  END IF;
END
$do$;

-- users e memberships (ADR-0012; fechamento do módulo 06): desativar e revogar
-- são end-dating, nunca DELETE. users continua mudando (senha, MFA,
-- deactivated_at); membership só muda para receber a revogação, UMA vez —
-- papel, usuário, quem concedeu e quando nunca mudam (updated_at acompanha o
-- update pelo modelo). Sem trigger de TRUNCATE: a garantia é contra DELETE e
-- UPDATE de linha, e a limpeza das suítes/restauração usa TRUNCATE/--clean.
CREATE OR REPLACE FUNCTION rota_membership_guard() RETURNS trigger AS $fn$
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'memberships is append-only: DELETE refused';
  END IF;
  IF OLD.revoked_at IS NOT NULL THEN
    RAISE EXCEPTION 'memberships: already revoked';
  END IF;
  IF NEW.id IS DISTINCT FROM OLD.id
     OR NEW.user_id IS DISTINCT FROM OLD.user_id
     OR NEW.role IS DISTINCT FROM OLD.role
     OR NEW.granted_by_id IS DISTINCT FROM OLD.granted_by_id
     OR NEW.granted_at IS DISTINCT FROM OLD.granted_at
     OR NEW.created_at IS DISTINCT FROM OLD.created_at THEN
    RAISE EXCEPTION 'memberships: only revoked_at may change';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

DO $do$
BEGIN
  IF to_regclass('public.memberships') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS memberships_guard ON memberships';
    EXECUTE 'CREATE TRIGGER memberships_guard
      BEFORE UPDATE OR DELETE ON memberships
      FOR EACH ROW EXECUTE FUNCTION rota_membership_guard()';
  END IF;
  IF to_regclass('public.users') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS users_no_delete ON users';
    EXECUTE 'CREATE TRIGGER users_no_delete
      BEFORE DELETE ON users
      FOR EACH ROW EXECUTE FUNCTION rota_append_only()';
  END IF;
END
$do$;

-- domain_events (ADR-0014; F-07.1, fechamento do módulo 07): a trilha de
-- auditoria da cidade é só acréscimo. A única mudança aceita é marcar a
-- publicação — published_at de NULL para um valor, UMA vez (IdempotentConsumer,
-- por update_all). DELETE só passa para evento além da retenção de 12 meses:
-- é o TTL da purga (PurgeDomainEventsJob, F-07.3) imposto pelo banco, não pelo
-- job — encurtar a retenção exige migração que troque este intervalo.
-- occurred_at é timestamp sem fuso gravado em UTC; comparar com
-- now() AT TIME ZONE 'UTC' não depende do TimeZone da sessão. Sem trigger de
-- TRUNCATE, como em memberships: a limpeza das suítes/restauração usa
-- TRUNCATE/--clean.
CREATE OR REPLACE FUNCTION rota_domain_event_guard() RETURNS trigger AS $fn$
BEGIN
  IF TG_OP = 'DELETE' THEN
    IF OLD.occurred_at >= (now() AT TIME ZONE 'UTC') - interval '12 months' THEN
      RAISE EXCEPTION 'domain_events is append-only: DELETE refused inside retention (12 months)';
    END IF;
    RETURN OLD;
  END IF;
  IF OLD.published_at IS NOT NULL THEN
    RAISE EXCEPTION 'domain_events: already published';
  END IF;
  IF NEW.id IS DISTINCT FROM OLD.id
     OR NEW.name IS DISTINCT FROM OLD.name
     OR NEW.payload IS DISTINCT FROM OLD.payload
     OR NEW.occurred_at IS DISTINCT FROM OLD.occurred_at
     OR NEW.created_at IS DISTINCT FROM OLD.created_at THEN
    RAISE EXCEPTION 'domain_events: only published_at may change';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

DO $do$
BEGIN
  IF to_regclass('public.domain_events') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS domain_events_guard ON domain_events';
    EXECUTE 'CREATE TRIGGER domain_events_guard
      BEFORE UPDATE OR DELETE ON domain_events
      FOR EACH ROW EXECUTE FUNCTION rota_domain_event_guard()';
  END IF;
END
$do$;

-- professional_links (ADR 0021; spec 2026-09-27-module-10-professionals §3.2):
-- só acréscimo, exceto encerrar UMA vez. Quem, onde, com qual CBO e desde
-- quando nunca mudam; o vínculo nunca é apagado. Sem trigger de TRUNCATE,
-- como em memberships: a limpeza das suítes/restauração usa TRUNCATE/--clean.
CREATE OR REPLACE FUNCTION rota_professional_link_guard() RETURNS trigger AS $fn$
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'professional_links is append-only: DELETE refused';
  END IF;
  IF OLD.ended_at IS NOT NULL THEN
    RAISE EXCEPTION 'professional_links: already ended';
  END IF;
  IF NEW.id IS DISTINCT FROM OLD.id
     OR NEW.professional_id IS DISTINCT FROM OLD.professional_id
     OR NEW.health_unit_id IS DISTINCT FROM OLD.health_unit_id
     OR NEW.cbo_code IS DISTINCT FROM OLD.cbo_code
     OR NEW.started_at IS DISTINCT FROM OLD.started_at
     OR NEW.started_by_user_id IS DISTINCT FROM OLD.started_by_user_id
     OR NEW.created_at IS DISTINCT FROM OLD.created_at THEN
    RAISE EXCEPTION 'professional_links: only the ending columns may change';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

-- professional_shifts (§3.3): só acréscimo, exceto cancelar UMA vez. No
-- INSERT, o profissional tem de ser o do vínculo (a coluna existe só para a
-- EXCLUDE) e o vínculo tem de estar ativo — "não existe turno em vínculo
-- encerrado" fica garantido pelo banco, não só pelo comando. O INSERT trava a
-- linha do vínculo com FOR SHARE antes de checar: sob READ COMMITTED, um
-- EXISTS puro não vê um UPDATE concorrente que ainda não commitou (o
-- encerramento do vínculo) e deixaria o turno entrar por uma fresta; o FOR
-- SHARE faz o INSERT esperar esse UPDATE terminar (commit ou rollback) antes
-- de decidir.
CREATE OR REPLACE FUNCTION rota_professional_shift_guard() RETURNS trigger AS $fn$
DECLARE
  link_professional uuid;
  link_ended timestamptz;
BEGIN
  IF TG_OP = 'INSERT' THEN
    SELECT l.professional_id, l.ended_at INTO link_professional, link_ended
      FROM professional_links l WHERE l.id = NEW.professional_link_id FOR SHARE;
    IF NOT FOUND OR link_professional IS DISTINCT FROM NEW.professional_id THEN
      RAISE EXCEPTION 'professional_shifts: professional_id must match the link';
    END IF;
    IF link_ended IS NOT NULL THEN
      RAISE EXCEPTION 'professional_shifts: link is ended';
    END IF;
    RETURN NEW;
  END IF;
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'professional_shifts is append-only: DELETE refused';
  END IF;
  IF OLD.cancelled_at IS NOT NULL THEN
    RAISE EXCEPTION 'professional_shifts: already cancelled';
  END IF;
  IF NEW.id IS DISTINCT FROM OLD.id
     OR NEW.professional_link_id IS DISTINCT FROM OLD.professional_link_id
     OR NEW.professional_id IS DISTINCT FROM OLD.professional_id
     OR NEW.starts_at IS DISTINCT FROM OLD.starts_at
     OR NEW.ends_at IS DISTINCT FROM OLD.ends_at
     OR NEW.created_by_user_id IS DISTINCT FROM OLD.created_by_user_id
     OR NEW.created_at IS DISTINCT FROM OLD.created_at THEN
    RAISE EXCEPTION 'professional_shifts: only the cancellation columns may change';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

DO $do$
BEGIN
  IF to_regclass('public.professional_links') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS professional_links_guard ON professional_links';
    EXECUTE 'CREATE TRIGGER professional_links_guard
      BEFORE UPDATE OR DELETE ON professional_links
      FOR EACH ROW EXECUTE FUNCTION rota_professional_link_guard()';
  END IF;
  IF to_regclass('public.professional_shifts') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS professional_shifts_guard ON professional_shifts';
    EXECUTE 'CREATE TRIGGER professional_shifts_guard
      BEFORE INSERT OR UPDATE OR DELETE ON professional_shifts
      FOR EACH ROW EXECUTE FUNCTION rota_professional_shift_guard()';
  END IF;
END
$do$;

-- triages.neighborhood_id (ADR 0023; spec 2026-09-28-module-11-territory §3.3):
-- o bairro do cidadão é COPIADO na criação da triagem (StartTriage) e nunca
-- muda depois — nem para outro bairro, nem de nulo para um bairro. É o que faz
-- o painel contar cada caso no bairro onde a pessoa morava quando ele
-- aconteceu. UMA exceção (decisão de 2026-09-28): ir para NULL quando a linha
-- fica em aborted_by_revocation — a anonimização da revogação
-- (AnonymizeRevokedTriageJob) apaga o bairro junto com o conteúdo clínico. As
-- outras colunas continuam mudando. A guarda é pela COLUNA, não pela tabela:
-- triages existe desde a primeira migração, e um replay do zero executa este
-- arquivo antes de a coluna existir.
-- ADR 0026: a exceção vale também para a triagem concluída anonimizada
-- (anonymized_at preenchido, na mesma atualização que zera o bairro).
CREATE OR REPLACE FUNCTION rota_triage_neighborhood_guard() RETURNS trigger AS $fn$
BEGIN
  IF NEW.neighborhood_id IS DISTINCT FROM OLD.neighborhood_id THEN
    IF NEW.neighborhood_id IS NULL
       AND (NEW.status = 'aborted_by_revocation' OR NEW.anonymized_at IS NOT NULL) THEN
      RETURN NEW;
    END IF;
    RAISE EXCEPTION 'triages: neighborhood_id never changes after insert (only to NULL on revocation)';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

DO $do$
BEGIN
  IF EXISTS (SELECT 1 FROM information_schema.columns
             WHERE table_schema = 'public' AND table_name = 'triages' AND column_name = 'neighborhood_id') THEN
    EXECUTE 'DROP TRIGGER IF EXISTS triages_neighborhood_immutable ON triages';
    EXECUTE 'CREATE TRIGGER triages_neighborhood_immutable
      BEFORE UPDATE ON triages
      FOR EACH ROW EXECUTE FUNCTION rota_triage_neighborhood_guard()';
  END IF;
END
$do$;

-- campaigns (ADR 0024; spec 2026-09-29-module-12-campaigns §3.1): a campanha
-- enviada é prova do que a secretaria mandou e para quem — em sent, cancelled
-- ou failed nenhuma coluna muda. Em sending, a única saída é o congelamento
-- (sent ou failed), mudando só as colunas dele (status, sms_enabled,
-- recipients_count, phones_count, dispatched_at, failure_reason, updated_at).
-- draft e scheduled seguem pelos comandos. Só draft se apaga (não há rota;
-- defesa contra acidente). Sem trigger de TRUNCATE, como em memberships.
CREATE OR REPLACE FUNCTION rota_campaign_guard() RETURNS trigger AS $fn$
BEGIN
  IF TG_OP = 'DELETE' THEN
    IF OLD.status = 'draft' THEN
      RETURN OLD;
    END IF;
    RAISE EXCEPTION 'campaigns: only a draft may be deleted';
  END IF;
  IF OLD.status IN ('sent', 'cancelled', 'failed') THEN
    RAISE EXCEPTION 'campaigns: frozen after send (status %)', OLD.status;
  END IF;
  IF OLD.status = 'sending' THEN
    IF NEW.status NOT IN ('sent', 'failed') THEN
      RAISE EXCEPTION 'campaigns: sending only moves to sent or failed';
    END IF;
    IF NEW.id IS DISTINCT FROM OLD.id
       OR NEW.title IS DISTINCT FROM OLD.title
       OR NEW.body IS DISTINCT FROM OLD.body
       OR NEW.audience IS DISTINCT FROM OLD.audience
       OR NEW.send_at IS DISTINCT FROM OLD.send_at
       OR NEW.created_by_user_id IS DISTINCT FROM OLD.created_by_user_id
       OR NEW.dispatched_by_user_id IS DISTINCT FROM OLD.dispatched_by_user_id
       OR NEW.cancelled_by_user_id IS DISTINCT FROM OLD.cancelled_by_user_id
       OR NEW.cancelled_at IS DISTINCT FROM OLD.cancelled_at
       OR NEW.created_at IS DISTINCT FROM OLD.created_at THEN
      RAISE EXCEPTION 'campaigns: while sending only the freeze columns change';
    END IF;
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

-- campaign_recipients (§3.2): o público congelado. Só mudam a leitura do
-- aviso (de NULL para um valor, UMA vez) e as colunas do SMS. DELETE passa: a
-- revogação que anonimiza o cidadão apaga as linhas dele (§5.6).
CREATE OR REPLACE FUNCTION rota_campaign_recipient_guard() RETURNS trigger AS $fn$
BEGIN
  IF TG_OP = 'DELETE' THEN
    RETURN OLD;
  END IF;
  IF NEW.id IS DISTINCT FROM OLD.id
     OR NEW.campaign_id IS DISTINCT FROM OLD.campaign_id
     OR NEW.citizen_id IS DISTINCT FROM OLD.citizen_id
     OR NEW.created_at IS DISTINCT FROM OLD.created_at THEN
    RAISE EXCEPTION 'campaign_recipients: only the reading and the SMS columns change';
  END IF;
  IF OLD.notice_read_at IS NOT NULL AND NEW.notice_read_at IS DISTINCT FROM OLD.notice_read_at THEN
    RAISE EXCEPTION 'campaign_recipients: notice_read_at is set once';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

DO $do$
BEGIN
  IF to_regclass('public.campaigns') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS campaigns_frozen_after_send ON campaigns';
    EXECUTE 'CREATE TRIGGER campaigns_frozen_after_send
      BEFORE UPDATE OR DELETE ON campaigns
      FOR EACH ROW EXECUTE FUNCTION rota_campaign_guard()';
  END IF;
  IF to_regclass('public.campaign_recipients') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS campaign_recipients_append_only ON campaign_recipients';
    EXECUTE 'CREATE TRIGGER campaign_recipients_append_only
      BEFORE UPDATE OR DELETE ON campaign_recipients
      FOR EACH ROW EXECUTE FUNCTION rota_campaign_recipient_guard()';
  END IF;
END
$do$;

-- citizen_erasure_requests (ADR 0026): só acréscimo; a decisão sai de pending
-- UMA vez; o cpf só muda na mesma UPDATE que decide por confirmar ou recusar
-- (vira o marcador; a recusa também não guarda o CPF).
CREATE OR REPLACE FUNCTION rota_citizen_erasure_request_guard() RETURNS trigger AS $fn$
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'citizen_erasure_requests is append-only: DELETE refused';
  END IF;
  IF OLD.status <> 'pending' THEN
    -- Linha decidida: só o cpf (e updated_at) pode mudar, para a re-cifra
    -- (CityRekey, ReencryptionJob) conseguir regravar a coluna cifrada.
    IF NEW.id IS DISTINCT FROM OLD.id
       OR NEW.status IS DISTINCT FROM OLD.status
       OR NEW.decided_by_user_id IS DISTINCT FROM OLD.decided_by_user_id
       OR NEW.decided_at IS DISTINCT FROM OLD.decided_at
       OR NEW.reject_reason IS DISTINCT FROM OLD.reject_reason
       OR NEW.presented_citizen_id IS DISTINCT FROM OLD.presented_citizen_id
       OR NEW.requested_by_user_id IS DISTINCT FROM OLD.requested_by_user_id
       OR NEW.document_checked IS DISTINCT FROM OLD.document_checked
       OR NEW.created_at IS DISTINCT FROM OLD.created_at THEN
      RAISE EXCEPTION 'citizen_erasure_requests: already decided';
    END IF;
    RETURN NEW;
  END IF;
  IF NEW.id IS DISTINCT FROM OLD.id
     OR NEW.presented_citizen_id IS DISTINCT FROM OLD.presented_citizen_id
     OR NEW.requested_by_user_id IS DISTINCT FROM OLD.requested_by_user_id
     OR NEW.document_checked IS DISTINCT FROM OLD.document_checked
     OR NEW.created_at IS DISTINCT FROM OLD.created_at
     OR (NEW.cpf IS DISTINCT FROM OLD.cpf AND NEW.status NOT IN ('confirmed', 'rejected')) THEN
    RAISE EXCEPTION 'citizen_erasure_requests: only the decision columns may change';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

DO $do$
BEGIN
  IF to_regclass('public.citizen_erasure_requests') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS citizen_erasure_requests_guard ON citizen_erasure_requests';
    EXECUTE 'CREATE TRIGGER citizen_erasure_requests_guard
      BEFORE UPDATE OR DELETE ON citizen_erasure_requests
      FOR EACH ROW EXECUTE FUNCTION rota_citizen_erasure_request_guard()';
    EXECUTE 'DROP TRIGGER IF EXISTS citizen_erasure_requests_append_only_truncate ON citizen_erasure_requests';
    EXECUTE 'CREATE TRIGGER citizen_erasure_requests_append_only_truncate
      BEFORE TRUNCATE ON citizen_erasure_requests
      FOR EACH STATEMENT EXECUTE FUNCTION rota_append_only()';
  END IF;
END
$do$;

-- appointment_reminders (api#39; ADR 0019, Revisão 2026-10-02): o lembrete de
-- confirmação é prova de que foi tentado e com que resultado. Só acréscimo;
-- um por horário (índice único).
DO $do$
BEGIN
  IF to_regclass('public.appointment_reminders') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS appointment_reminders_append_only ON appointment_reminders';
    EXECUTE 'CREATE TRIGGER appointment_reminders_append_only
      BEFORE UPDATE OR DELETE ON appointment_reminders
      FOR EACH ROW EXECUTE FUNCTION rota_append_only()';
    EXECUTE 'DROP TRIGGER IF EXISTS appointment_reminders_append_only_truncate ON appointment_reminders';
    EXECUTE 'CREATE TRIGGER appointment_reminders_append_only_truncate
      BEFORE TRUNCATE ON appointment_reminders
      FOR EACH STATEMENT EXECUTE FUNCTION rota_append_only()';
  END IF;
END
$do$;

-- health_unit_drains (api#29; F-09.3): o esvaziamento de unidade é prova de
-- quem moveu, para onde e por quê. Só acréscimo; o motivo nunca muda.
DO $do$
BEGIN
  IF to_regclass('public.health_unit_drains') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS health_unit_drains_append_only ON health_unit_drains';
    EXECUTE 'CREATE TRIGGER health_unit_drains_append_only
      BEFORE UPDATE OR DELETE ON health_unit_drains
      FOR EACH ROW EXECUTE FUNCTION rota_append_only()';
    EXECUTE 'DROP TRIGGER IF EXISTS health_unit_drains_append_only_truncate ON health_unit_drains';
    EXECUTE 'CREATE TRIGGER health_unit_drains_append_only_truncate
      BEFORE TRUNCATE ON health_unit_drains
      FOR EACH STATEMENT EXECUTE FUNCTION rota_append_only()';
  END IF;
END
$do$;

-- triage_suggestions (ADR 0027; spec 2026-10-05 §3.3): a sugestão nasce
-- pending e só sai dali uma vez, para taken (a triagem iniciada a partir dela)
-- ou expired (o protocolo deixou de estar em oferta para o par). Resolvida,
-- congela. As colunas de identidade nunca mudam. DELETE passa de propósito: a
-- exclusão do cadastro e a revogação apagam as sugestões (ADR 0026, §5.5).
CREATE OR REPLACE FUNCTION rota_triage_suggestion_guard() RETURNS trigger AS $fn$
BEGIN
  IF NEW.id IS DISTINCT FROM OLD.id
     OR NEW.citizen_id IS DISTINCT FROM OLD.citizen_id
     OR NEW.source_triage_id IS DISTINCT FROM OLD.source_triage_id
     OR NEW.protocol_name IS DISTINCT FROM OLD.protocol_name
     OR NEW.created_at IS DISTINCT FROM OLD.created_at THEN
    RAISE EXCEPTION 'triage_suggestions: only the status columns change';
  END IF;
  IF NEW.status IS DISTINCT FROM OLD.status THEN
    IF OLD.status <> 'pending' OR NEW.status NOT IN ('taken', 'expired') THEN
      RAISE EXCEPTION 'triage_suggestions: % -> % refused (only pending -> taken | expired)', OLD.status, NEW.status;
    END IF;
  ELSIF OLD.status <> 'pending'
        AND (NEW.taken_triage_id IS DISTINCT FROM OLD.taken_triage_id
             OR NEW.resolved_at IS DISTINCT FROM OLD.resolved_at) THEN
    RAISE EXCEPTION 'triage_suggestions: a resolved suggestion is frozen';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

DO $do$
BEGIN
  IF to_regclass('public.triage_suggestions') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS triage_suggestions_transition ON triage_suggestions';
    EXECUTE 'CREATE TRIGGER triage_suggestions_transition
      BEFORE UPDATE ON triage_suggestions
      FOR EACH ROW EXECUTE FUNCTION rota_triage_suggestion_guard()';
  END IF;
END
$do$;

-- ledi_outbox (ADR 0028; spec 2026-10-05-module-16 §6.3): a ficha aceita é prova
-- do que foi entregue ao PEC — não muda nem some, e o conteúdo dela já foi
-- apagado (CHECK ck_ledi_outbox_accepted_payload). A identidade da ficha nunca
-- muda; o uuid só muda no reenvio de uma recusada (rejected → pending); o
-- payload pode ir a nulo, nunca voltar. A re-cifra (ReencryptionJob) regrava o
-- payload não nulo de linhas não aceitas, o que continua permitido.
CREATE OR REPLACE FUNCTION rota_ledi_outbox_guard() RETURNS trigger AS $fn$
BEGIN
  IF TG_OP = 'DELETE' THEN
    IF OLD.status = 'accepted' THEN
      RAISE EXCEPTION 'ledi_outbox: accepted is immutable';
    END IF;
    RETURN OLD;
  END IF;
  IF OLD.status = 'accepted' THEN
    RAISE EXCEPTION 'ledi_outbox: accepted is immutable';
  END IF;
  IF NEW.id IS DISTINCT FROM OLD.id
     OR NEW.ficha_type IS DISTINCT FROM OLD.ficha_type
     OR NEW.competence IS DISTINCT FROM OLD.competence
     OR NEW.source_type IS DISTINCT FROM OLD.source_type
     OR NEW.source_id IS DISTINCT FROM OLD.source_id
     OR NEW.ledi_version IS DISTINCT FROM OLD.ledi_version
     -- via jsonb: entre as migrações 20261007300001 (que reexecuta este arquivo)
     -- e 20261007300002 (que cria a coluna) NEW.replaces_outbox_id não existe e
     -- o plpgsql falharia em todo UPDATE; ausente, os dois lados são NULL.
     OR (to_jsonb(NEW) -> 'replaces_outbox_id') IS DISTINCT FROM (to_jsonb(OLD) -> 'replaces_outbox_id')
     OR NEW.created_at IS DISTINCT FROM OLD.created_at THEN
    RAISE EXCEPTION 'ledi_outbox: identity columns never change';
  END IF;
  IF NEW.uuid IS DISTINCT FROM OLD.uuid AND NOT (OLD.status = 'rejected' AND NEW.status = 'pending') THEN
    RAISE EXCEPTION 'ledi_outbox: uuid changes only when a rejected ficha is resent';
  END IF;
  IF OLD.payload IS NULL AND NEW.payload IS NOT NULL THEN
    RAISE EXCEPTION 'ledi_outbox: payload only goes to null';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

-- appointment_types (ADR 0029; spec 2026-10-05 §3.1): o tipo da plataforma e o
-- da cidade nunca mudam de key nem de origem; desativar em vez de apagar
-- (pedidos e horários guardam a key). Sem trigger de TRUNCATE (limpeza de suíte).
CREATE OR REPLACE FUNCTION rota_appointment_type_guard() RETURNS trigger AS $fn$
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'appointment_types: DELETE refused (deactivate instead)';
  END IF;
  IF NEW.id IS DISTINCT FROM OLD.id OR NEW.key IS DISTINCT FROM OLD.key OR NEW.origin IS DISTINCT FROM OLD.origin THEN
    RAISE EXCEPTION 'appointment_types: key and origin never change';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

-- appointment_notices (ADR 0029 §6): o aviso de lembrete só registra a
-- primeira leitura; DELETE passa de propósito (exclusão do cadastro, ADR 0026).
CREATE OR REPLACE FUNCTION rota_appointment_notice_guard() RETURNS trigger AS $fn$
BEGIN
  IF NEW.id IS DISTINCT FROM OLD.id OR NEW.appointment_id IS DISTINCT FROM OLD.appointment_id
     OR NEW.citizen_id IS DISTINCT FROM OLD.citizen_id OR NEW.created_at IS DISTINCT FROM OLD.created_at
     OR (OLD.read_at IS NOT NULL AND NEW.read_at IS DISTINCT FROM OLD.read_at) THEN
    RAISE EXCEPTION 'appointment_notices: only the first read is recorded';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

DO $do$
BEGIN
  IF to_regclass('public.ledi_outbox') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS ledi_outbox_guard ON ledi_outbox';
    EXECUTE 'CREATE TRIGGER ledi_outbox_guard
      BEFORE UPDATE OR DELETE ON ledi_outbox
      FOR EACH ROW EXECUTE FUNCTION rota_ledi_outbox_guard()';
  END IF;
  IF to_regclass('public.appointment_types') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS appointment_types_guard ON appointment_types';
    EXECUTE 'CREATE TRIGGER appointment_types_guard
      BEFORE UPDATE OR DELETE ON appointment_types
      FOR EACH ROW EXECUTE FUNCTION rota_appointment_type_guard()';
  END IF;
  -- Modelo: desativar em vez de apagar (turnos apontam para ele).
  IF to_regclass('public.schedule_templates') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS schedule_templates_no_delete ON schedule_templates';
    EXECUTE 'CREATE TRIGGER schedule_templates_no_delete
      BEFORE DELETE ON schedule_templates
      FOR EACH ROW EXECUTE FUNCTION rota_append_only()';
  END IF;
  -- Ligação pedido↔triagem (fusão de triagens num pedido): só acréscimo.
  IF to_regclass('public.appointment_request_triages') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS appointment_request_triages_append_only ON appointment_request_triages';
    EXECUTE 'CREATE TRIGGER appointment_request_triages_append_only
      BEFORE UPDATE OR DELETE ON appointment_request_triages
      FOR EACH ROW EXECUTE FUNCTION rota_append_only()';
    EXECUTE 'DROP TRIGGER IF EXISTS appointment_request_triages_append_only_truncate ON appointment_request_triages';
    EXECUTE 'CREATE TRIGGER appointment_request_triages_append_only_truncate
      BEFORE TRUNCATE ON appointment_request_triages
      FOR EACH STATEMENT EXECUTE FUNCTION rota_append_only()';
  END IF;
  IF to_regclass('public.appointment_notices') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS appointment_notices_guard ON appointment_notices';
    EXECUTE 'CREATE TRIGGER appointment_notices_guard
      BEFORE UPDATE ON appointment_notices
      FOR EACH ROW EXECUTE FUNCTION rota_appointment_notice_guard()';
  END IF;
END
$do$;

-- screenings (ADR 0030; spec 2026-10-07 §3): uma por atendimento; nunca some.
-- Em curso → concluída ou abandonada; abandonada pode voltar a em curso
-- (outra profissional retoma); concluída só troca a revisão corrente e o
-- autor clínico (reavaliação).
CREATE OR REPLACE FUNCTION rota_screening_guard() RETURNS trigger AS $fn$
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'screenings is append-only: DELETE refused';
  END IF;
  IF NEW.id IS DISTINCT FROM OLD.id OR NEW.attendance_id IS DISTINCT FROM OLD.attendance_id
     OR NEW.created_at IS DISTINCT FROM OLD.created_at THEN
    RAISE EXCEPTION 'screenings: identity columns never change';
  END IF;
  IF OLD.status = 'completed'
     AND (NEW.status IS DISTINCT FROM OLD.status OR NEW.completed_at IS DISTINCT FROM OLD.completed_at
          OR NEW.destination IS DISTINCT FROM OLD.destination
          OR NEW.orientation_note IS DISTINCT FROM OLD.orientation_note
          OR NEW.appointment_request_id IS DISTINCT FROM OLD.appointment_request_id
          OR NEW.started_at IS DISTINCT FROM OLD.started_at
          OR NEW.started_by_user_id IS DISTINCT FROM OLD.started_by_user_id) THEN
    RAISE EXCEPTION 'screenings: a completed screening only gains revisions';
  END IF;
  IF NEW.status IS DISTINCT FROM OLD.status
     AND NOT ((OLD.status = 'in_progress' AND NEW.status IN ('completed', 'abandoned'))
          OR (OLD.status = 'abandoned' AND NEW.status = 'in_progress')) THEN
    RAISE EXCEPTION 'screenings: invalid transition % -> %', OLD.status, NEW.status;
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

-- Exceção na trava do módulo 13 (ADR 0030, Invariantes): fechar de waiting
-- com desfecho de escuta exige escuta concluída com aquele destino.
CREATE OR REPLACE FUNCTION rota_attendance_screening_close_guard() RETURNS trigger AS $fn$
BEGIN
  IF OLD.status = 'waiting' AND NEW.status = 'closed'
     AND NEW.outcome IN ('scheduled_from_screening', 'oriented', 'referred')
     AND NOT EXISTS (
       SELECT 1 FROM screenings s
       WHERE s.attendance_id = NEW.id AND s.status = 'completed'
         AND s.destination = CASE NEW.outcome WHEN 'scheduled_from_screening' THEN 'schedule' ELSE NEW.outcome END) THEN
    RAISE EXCEPTION 'attendances: closing from waiting with % requires a completed screening with that destination', NEW.outcome;
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

DO $do$
BEGIN
  IF to_regclass('public.screenings') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS screenings_guard ON screenings';
    EXECUTE 'CREATE TRIGGER screenings_guard
      BEFORE UPDATE OR DELETE ON screenings
      FOR EACH ROW EXECUTE FUNCTION rota_screening_guard()';
    EXECUTE 'DROP TRIGGER IF EXISTS screenings_append_only_truncate ON screenings';
    EXECUTE 'CREATE TRIGGER screenings_append_only_truncate
      BEFORE TRUNCATE ON screenings
      FOR EACH STATEMENT EXECUTE FUNCTION rota_append_only()';
    EXECUTE 'DROP TRIGGER IF EXISTS attendances_screening_close_guard ON attendances';
    EXECUTE 'CREATE TRIGGER attendances_screening_close_guard
      BEFORE UPDATE ON attendances
      FOR EACH ROW EXECUTE FUNCTION rota_attendance_screening_close_guard()';
  END IF;
  IF to_regclass('public.screening_revisions') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS screening_revisions_append_only ON screening_revisions';
    EXECUTE 'CREATE TRIGGER screening_revisions_append_only
      BEFORE UPDATE OR DELETE ON screening_revisions
      FOR EACH ROW EXECUTE FUNCTION rota_append_only()';
    EXECUTE 'DROP TRIGGER IF EXISTS screening_revisions_append_only_truncate ON screening_revisions';
    EXECUTE 'CREATE TRIGGER screening_revisions_append_only_truncate
      BEFORE TRUNCATE ON screening_revisions
      FOR EACH STATEMENT EXECUTE FUNCTION rota_append_only()';
  END IF;
END
$do$;

-- patients (ADR 0031; spec 2026-10-07 §3): um por CPF; nunca some; a
-- identidade não muda. Nome, nascimento e sexo seguem o par validado mais
-- recente (Patients::Resolve).
-- Re-cifra (CityRekey, ReencryptionJob): o cpf é cifrado DETERMINÍSTICO, e
-- trocar o material da cidade muda o texto cifrado sem mudar o valor. Só a
-- transação marcada por CityEncryption.allowing_reencryption
-- (rota.reencrypting = 'on', SET LOCAL) pode regravá-lo — e, sob a marca,
-- SÓ as colunas cifradas mudam (o mesmo critério das consultas, abaixo); id
-- e created_at não mudam nem assim. Fora da marca, os demais campos cifrados
-- (nomes, nascimento, sexo) mudam livremente (Patients::Resolve).
-- Módulo 24a (ADR 0042): paciente sem CPF tem a justificativa
-- (no_cpf_reason). O CPF só chega de nulo para valor, levando a
-- justificativa; com valor, nunca muda nem some. A justificativa só vai a
-- nulo junto com o CPF chegando — quem garante é o CHECK
-- ck_patients_cpf_or_reason (um dos dois, sempre), não este trigger. CNS e
-- match_key são cifrados determinísticos como o CPF e entram na re-cifra.
-- Módulo 32a (ADR 0050, R4; plano, Desvios 4–6): o paciente provisório da UPA
-- (unidentified, com a descrição cifrada) nunca volta a sê-lo e só deixa de
-- sê-lo sem fusão (identificado pelos dados digitados). A fusão
-- (merged_into_id) acontece UMA vez, de nulo para um paciente identificado e
-- não fundido, e nunca muda depois; o provisório fundido fica, sem nada
-- apagado. O alvo igual ao próprio id fica para o CHECK ck_patients_merged.
CREATE OR REPLACE FUNCTION rota_patient_guard() RETURNS trigger AS $fn$
DECLARE
  encrypted text[] := ARRAY['cpf', 'full_name', 'social_name', 'mother_name', 'birth_date', 'sex', 'race_color', 'ethnicity',
                            'address_zip', 'address_street', 'address_number', 'address_complement', 'address_district',
                            'cns', 'no_cpf_reason', 'match_key', 'unidentified_description'];
  old_unidentified boolean;
  new_unidentified boolean;
  old_merged uuid;
  new_merged uuid;
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'patients is append-only: DELETE refused';
  END IF;
  IF NEW.id IS DISTINCT FROM OLD.id OR NEW.created_at IS DISTINCT FROM OLD.created_at THEN
    RAISE EXCEPTION 'patients: identity columns never change';
  END IF;
  IF current_setting('rota.reencrypting', true) = 'on' THEN
    IF (to_jsonb(NEW) - encrypted) IS DISTINCT FROM (to_jsonb(OLD) - encrypted) THEN
      RAISE EXCEPTION 'patients: re-encryption only rewrites the encrypted columns';
    END IF;
    RETURN NEW;
  END IF;
  IF OLD.cpf IS NOT NULL AND NEW.cpf IS DISTINCT FROM OLD.cpf THEN
    RAISE EXCEPTION 'patients: identity columns never change';
  END IF;
  -- no_cpf_reason lido por to_jsonb: as migrações anteriores à 20261023900001
  -- reexecutam este arquivo e recriam o guarda antes de a coluna existir;
  -- NEW.no_cpf_reason direto quebraria todo UPDATE de paciente nesse
  -- intervalo (o PL/pgSQL resolve o campo ao planejar o IF).
  IF OLD.cpf IS NULL AND NEW.cpf IS NOT NULL AND (to_jsonb(NEW) ->> 'no_cpf_reason') IS NOT NULL THEN
    RAISE EXCEPTION 'patients: the CPF arrives taking the no-CPF reason away';
  END IF;
  -- Colunas do 32a lidas por to_jsonb, pelo mesmo motivo do no_cpf_reason
  -- (nascem na 20261105900002); a consulta ao alvo fica num IF aninhado, que
  -- só é planejado quando há fusão (isto é, depois de a coluna existir).
  old_unidentified := coalesce((to_jsonb(OLD) ->> 'unidentified')::boolean, false);
  new_unidentified := coalesce((to_jsonb(NEW) ->> 'unidentified')::boolean, false);
  old_merged := (to_jsonb(OLD) ->> 'merged_into_id')::uuid;
  new_merged := (to_jsonb(NEW) ->> 'merged_into_id')::uuid;
  IF NOT old_unidentified AND new_unidentified THEN
    RAISE EXCEPTION 'patients: a patient never becomes unidentified';
  END IF;
  IF old_unidentified AND NOT new_unidentified AND new_merged IS NOT NULL THEN
    RAISE EXCEPTION 'patients: only an unmerged provisional patient is identified';
  END IF;
  IF old_merged IS NOT NULL AND new_merged IS DISTINCT FROM old_merged THEN
    RAISE EXCEPTION 'patients: merged_into never changes';
  END IF;
  IF old_merged IS NULL AND new_merged IS NOT NULL AND new_merged <> NEW.id THEN
    IF NOT EXISTS (SELECT 1 FROM patients t WHERE t.id = new_merged AND NOT t.unidentified AND t.merged_into_id IS NULL) THEN
      RAISE EXCEPTION 'patients: merge target must be an identified patient';
    END IF;
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

-- citizens.patient_id (ADR 0031, Invariantes): só par validado se liga a
-- paciente; ligado, nunca troca nem desliga. A revogação (verification_level
-- volta a declared) não mexe na ligação: "revogação não afeta o prontuário".
CREATE OR REPLACE FUNCTION rota_citizen_patient_link_guard() RETURNS trigger AS $fn$
BEGIN
  IF TG_OP = 'UPDATE' AND OLD.patient_id IS NOT NULL AND NEW.patient_id IS DISTINCT FROM OLD.patient_id THEN
    RAISE EXCEPTION 'citizens: the patient link never changes';
  END IF;
  IF NEW.patient_id IS NOT NULL AND (TG_OP = 'INSERT' OR OLD.patient_id IS NULL)
     AND NEW.verification_level IS DISTINCT FROM 'verified' THEN
    RAISE EXCEPTION 'citizens: only a verified pair links to a patient';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

-- patient_problems (ADR 0031, Invariantes): o estado só nasce e só muda com
-- um evento da MESMA transação com os mesmos valores novos
-- (Patients::ApplyProblemEvent grava o evento antes; a FK do evento é
-- DEFERRABLE). Identidade fixa; nunca some.
CREATE OR REPLACE FUNCTION rota_patient_problem_guard() RETURNS trigger AS $fn$
BEGIN
  -- Módulo 32a (ADR 0050, R4): a fusão do provisório só troca `patient_id`, sob a marca.
  IF TG_OP = 'UPDATE' AND rota_patient_merge_ok(to_jsonb(OLD), to_jsonb(NEW)) THEN
    RETURN NEW;
  END IF;
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'patient_problems is append-only: DELETE refused';
  END IF;
  IF TG_OP = 'UPDATE' AND (NEW.id IS DISTINCT FROM OLD.id OR NEW.patient_id IS DISTINCT FROM OLD.patient_id
     OR NEW.terminology IS DISTINCT FROM OLD.terminology OR NEW.code IS DISTINCT FROM OLD.code
     OR NEW.created_at IS DISTINCT FROM OLD.created_at) THEN
    RAISE EXCEPTION 'patient_problems: identity columns never change';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM patient_problem_events e
    WHERE e.patient_problem_id = NEW.id AND e.txid = txid_current()
      AND e.status_after = NEW.status
      AND e.onset_on IS NOT DISTINCT FROM NEW.onset_on
      AND e.onset_precision IS NOT DISTINCT FROM NEW.onset_precision
      AND e.resolved_on IS NOT DISTINCT FROM NEW.resolved_on) THEN
    RAISE EXCEPTION 'patient_problems: changes only through an event of the same transaction';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

DO $do$
BEGIN
  IF to_regclass('public.patients') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS patients_guard ON patients';
    EXECUTE 'CREATE TRIGGER patients_guard
      BEFORE UPDATE OR DELETE ON patients
      FOR EACH ROW EXECUTE FUNCTION rota_patient_guard()';
    EXECUTE 'DROP TRIGGER IF EXISTS citizens_patient_link_guard ON citizens';
    EXECUTE 'CREATE TRIGGER citizens_patient_link_guard
      BEFORE INSERT OR UPDATE ON citizens
      FOR EACH ROW EXECUTE FUNCTION rota_citizen_patient_link_guard()';
  END IF;
  IF to_regclass('public.patient_problems') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS patient_problems_guard ON patient_problems';
    EXECUTE 'CREATE TRIGGER patient_problems_guard
      BEFORE INSERT OR UPDATE OR DELETE ON patient_problems
      FOR EACH ROW EXECUTE FUNCTION rota_patient_problem_guard()';
  END IF;
  IF to_regclass('public.patient_problem_events') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS patient_problem_events_append_only ON patient_problem_events';
    EXECUTE 'CREATE TRIGGER patient_problem_events_append_only
      BEFORE UPDATE OR DELETE ON patient_problem_events
      FOR EACH ROW EXECUTE FUNCTION rota_append_only()';
    EXECUTE 'DROP TRIGGER IF EXISTS patient_problem_events_append_only_truncate ON patient_problem_events';
    EXECUTE 'CREATE TRIGGER patient_problem_events_append_only_truncate
      BEFORE TRUNCATE ON patient_problem_events
      FOR EACH STATEMENT EXECUTE FUNCTION rota_append_only()';
  END IF;
  IF to_regclass('public.patient_profile_divergences') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS patient_profile_divergences_append_only ON patient_profile_divergences';
    EXECUTE 'CREATE TRIGGER patient_profile_divergences_append_only
      BEFORE UPDATE OR DELETE ON patient_profile_divergences
      FOR EACH ROW EXECUTE FUNCTION rota_append_only()';
    EXECUTE 'DROP TRIGGER IF EXISTS patient_profile_divergences_append_only_truncate ON patient_profile_divergences';
    EXECUTE 'CREATE TRIGGER patient_profile_divergences_append_only_truncate
      BEFORE TRUNCATE ON patient_profile_divergences
      FOR EACH STATEMENT EXECUTE FUNCTION rota_append_only()';
  END IF;
END
$do$;

-- consultations (ADR 0031, Invariantes; spec §4): uma por atendimento; nunca
-- some; a identidade não muda; o rascunho muda à vontade; finalizada nunca
-- muda. Única exceção: a re-cifra (CityEncryption.allowing_reencryption marca
-- a transação com rota.reencrypting) pode regravar SÓ o texto cifrado.
-- Rascunho órfão (card api#51): sob a marca rota.draft_admin
-- (Consultation.with_draft_admin), o rascunho pode trocar de autora
-- (designação) ou virar `discarded` (descarte; os CHECKs exigem o conteúdo
-- clínico zerado). A descartada nunca muda, como a finalizada.
-- Módulo 28 (ADR 0046): `kind` e `baseline` são identidade (nunca mudam, nem
-- no rascunho); lidos via jsonb porque este arquivo roda também nas migrações
-- anteriores à 20261030900001, antes de as colunas existirem.
CREATE OR REPLACE FUNCTION rota_consultation_guard() RETURNS trigger AS $fn$
DECLARE
  texts text[] := ARRAY['subjective', 'objective', 'assessment', 'plan'];
  -- coalesce: numa sessão que nunca viu a marca, current_setting(..., true) é
  -- NULL, e um NULL dentro de NOT (...) desligaria a recusa em silêncio.
  draft_admin boolean := coalesce(current_setting('rota.draft_admin', true), '') = 'on';
BEGIN
  -- Módulo 32a (ADR 0050, R4): a fusão do provisório só troca `patient_id`, sob a marca.
  IF TG_OP = 'UPDATE' AND rota_patient_merge_ok(to_jsonb(OLD), to_jsonb(NEW)) THEN
    RETURN NEW;
  END IF;
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'consultations is append-only: DELETE refused';
  END IF;
  IF NEW.id IS DISTINCT FROM OLD.id OR NEW.attendance_id IS DISTINCT FROM OLD.attendance_id
     OR NEW.patient_id IS DISTINCT FROM OLD.patient_id OR NEW.created_at IS DISTINCT FROM OLD.created_at
     OR (to_jsonb(NEW) -> 'kind') IS DISTINCT FROM (to_jsonb(OLD) -> 'kind')
     OR (to_jsonb(NEW) -> 'baseline') IS DISTINCT FROM (to_jsonb(OLD) -> 'baseline')
     OR (NEW.author_user_id IS DISTINCT FROM OLD.author_user_id
         AND NOT (draft_admin AND OLD.status = 'draft' AND NEW.status = 'draft')) THEN
    RAISE EXCEPTION 'consultations: identity columns never change';
  END IF;
  IF OLD.status IN ('finalized', 'discarded') THEN
    IF current_setting('rota.reencrypting', true) = 'on' AND (to_jsonb(NEW) - texts) = (to_jsonb(OLD) - texts) THEN
      RETURN NEW;
    END IF;
    IF OLD.status = 'discarded' THEN
      RAISE EXCEPTION 'consultations: a discarded consultation never changes';
    END IF;
    RAISE EXCEPTION 'consultations: a finalized consultation never changes; corrections are addenda';
  END IF;
  IF NEW.status = 'discarded' AND NOT draft_admin THEN
    RAISE EXCEPTION 'consultations: discarding a draft needs rota.draft_admin';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

-- Itens da consulta (ADR 0031; spec §4): só acréscimo. Sem adendo, só com a
-- consulta ainda em rascunho (a finalização grava os itens antes de virar o
-- status); depois, só com um adendo DESTA consulta. Módulo 28: os itens
-- odontológicos sem coluna addendum_id (procedimentos, registro periodontal,
-- periograma) leem nulo pelo jsonb: só no rascunho.
CREATE OR REPLACE FUNCTION rota_consultation_item_guard() RETURNS trigger AS $fn$
DECLARE
  addendum uuid := (to_jsonb(NEW) ->> 'addendum_id')::uuid;
BEGIN
  IF addendum IS NULL THEN
    IF NOT EXISTS (SELECT 1 FROM consultations c WHERE c.id = NEW.consultation_id AND c.status = 'draft') THEN
      RAISE EXCEPTION '%: items of a finalized consultation only come with an addendum', TG_TABLE_NAME;
    END IF;
  ELSIF NOT EXISTS (SELECT 1 FROM consultation_addenda a WHERE a.id = addendum AND a.consultation_id = NEW.consultation_id) THEN
    RAISE EXCEPTION '%: addendum of another consultation', TG_TABLE_NAME;
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

-- Adendo só em consulta finalizada (ADR 0031).
CREATE OR REPLACE FUNCTION rota_consultation_addendum_insert_guard() RETURNS trigger AS $fn$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM consultations c WHERE c.id = NEW.consultation_id AND c.status = 'finalized') THEN
    RAISE EXCEPTION 'consultation_addenda: only a finalized consultation gains addenda';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

-- Só acréscimo, com a exceção da re-cifra: as colunas passadas em TG_ARGV (as
-- cifradas) podem ser regravadas com rota.reencrypting; nada mais muda.
-- Módulo 32a (plano, Desvio 6; contrato §14 Q21): e a fusão do provisório
-- (rota_patient_merge_ok), SÓ nas tabelas que a fusão move (exam_results,
-- dispensations e external_prescriptions — a farmácia dispensa contra o
-- paciente). As demais com paciente ficam recusadas mesmo sob a marca:
-- clinical_record_openings é trilha (Urgency::Merge::KEPT); cadastros e
-- linhas do psicossocial bloqueiam a fusão (Urgency::Merge.blocking_tables).
CREATE OR REPLACE FUNCTION rota_reencryption_only() RETURNS trigger AS $fn$
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION '% is append-only: DELETE refused', TG_TABLE_NAME;
  END IF;
  -- Módulo 32a (ADR 0050, R4): a fusão do provisório só troca `patient_id`, sob a marca.
  IF TG_OP = 'UPDATE' AND TG_TABLE_NAME IN ('exam_results', 'dispensations', 'external_prescriptions')
     AND rota_patient_merge_ok(to_jsonb(OLD), to_jsonb(NEW)) THEN
    RETURN NEW;
  END IF;
  IF current_setting('rota.reencrypting', true) = 'on' AND (to_jsonb(NEW) - TG_ARGV) = (to_jsonb(OLD) - TG_ARGV) THEN
    RETURN NEW;
  END IF;
  RAISE EXCEPTION '% is append-only: UPDATE refused', TG_TABLE_NAME;
END;
$fn$ LANGUAGE plpgsql;

DO $do$
DECLARE
  item text;
BEGIN
  IF to_regclass('public.consultations') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS consultations_guard ON consultations';
    EXECUTE 'CREATE TRIGGER consultations_guard
      BEFORE UPDATE OR DELETE ON consultations
      FOR EACH ROW EXECUTE FUNCTION rota_consultation_guard()';
    EXECUTE 'DROP TRIGGER IF EXISTS consultations_append_only_truncate ON consultations';
    EXECUTE 'CREATE TRIGGER consultations_append_only_truncate
      BEFORE TRUNCATE ON consultations
      FOR EACH STATEMENT EXECUTE FUNCTION rota_append_only()';
  END IF;
  FOREACH item IN ARRAY ARRAY['consultation_problems', 'consultation_conducts', 'consultation_exam_requests'] LOOP
    IF to_regclass('public.' || item) IS NOT NULL THEN
      EXECUTE format('DROP TRIGGER IF EXISTS %I ON %I', item || '_items_guard', item);
      EXECUTE format('CREATE TRIGGER %I BEFORE INSERT ON %I FOR EACH ROW EXECUTE FUNCTION rota_consultation_item_guard()',
                     item || '_items_guard', item);
      EXECUTE format('DROP TRIGGER IF EXISTS %I ON %I', item || '_append_only', item);
      EXECUTE format('CREATE TRIGGER %I BEFORE UPDATE OR DELETE ON %I FOR EACH ROW EXECUTE FUNCTION rota_append_only()',
                     item || '_append_only', item);
      EXECUTE format('DROP TRIGGER IF EXISTS %I ON %I', item || '_append_only_truncate', item);
      EXECUTE format('CREATE TRIGGER %I BEFORE TRUNCATE ON %I FOR EACH STATEMENT EXECUTE FUNCTION rota_append_only()',
                     item || '_append_only_truncate', item);
    END IF;
  END LOOP;
  IF to_regclass('public.consultation_addenda') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS consultation_addenda_born_finalized ON consultation_addenda';
    EXECUTE 'CREATE TRIGGER consultation_addenda_born_finalized
      BEFORE INSERT ON consultation_addenda
      FOR EACH ROW EXECUTE FUNCTION rota_consultation_addendum_insert_guard()';
    EXECUTE 'DROP TRIGGER IF EXISTS consultation_addenda_reencryption_only ON consultation_addenda';
    EXECUTE 'CREATE TRIGGER consultation_addenda_reencryption_only
      BEFORE UPDATE OR DELETE ON consultation_addenda
      FOR EACH ROW EXECUTE FUNCTION rota_reencryption_only(''text'')';
    EXECUTE 'DROP TRIGGER IF EXISTS consultation_addenda_append_only_truncate ON consultation_addenda';
    EXECUTE 'CREATE TRIGGER consultation_addenda_append_only_truncate
      BEFORE TRUNCATE ON consultation_addenda
      FOR EACH STATEMENT EXECUTE FUNCTION rota_append_only()';
  END IF;
  -- Trilha do rascunho órfão (card api#51): só acréscimo; a re-cifra regrava
  -- só o motivo.
  IF to_regclass('public.consultation_draft_actions') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS consultation_draft_actions_reencryption_only ON consultation_draft_actions';
    EXECUTE 'CREATE TRIGGER consultation_draft_actions_reencryption_only
      BEFORE UPDATE OR DELETE ON consultation_draft_actions
      FOR EACH ROW EXECUTE FUNCTION rota_reencryption_only(''reason'')';
    EXECUTE 'DROP TRIGGER IF EXISTS consultation_draft_actions_append_only_truncate ON consultation_draft_actions';
    EXECUTE 'CREATE TRIGGER consultation_draft_actions_append_only_truncate
      BEFORE TRUNCATE ON consultation_draft_actions
      FOR EACH STATEMENT EXECUTE FUNCTION rota_append_only()';
  END IF;
  IF to_regclass('public.clinical_record_openings') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS clinical_record_openings_reencryption_only ON clinical_record_openings';
    EXECUTE 'CREATE TRIGGER clinical_record_openings_reencryption_only
      BEFORE UPDATE OR DELETE ON clinical_record_openings
      FOR EACH ROW EXECUTE FUNCTION rota_reencryption_only(''reason_note'')';
    EXECUTE 'DROP TRIGGER IF EXISTS clinical_record_openings_append_only_truncate ON clinical_record_openings';
    EXECUTE 'CREATE TRIGGER clinical_record_openings_append_only_truncate
      BEFORE TRUNCATE ON clinical_record_openings
      FOR EACH STATEMENT EXECUTE FUNCTION rota_append_only()';
  END IF;
END
$do$;

-- Correção de ficha aceita (ADR 0031, Invariantes; spec §6; api#41): a linha
-- que substitui uma ficha ACEITA nasce e fica correction_pending — nunca
-- pending/sending, logo nunca vai ao PEC — até o reenvio após aceite ser
-- confirmado. O conteúdo pode ser regravado (novo adendo).
CREATE OR REPLACE FUNCTION rota_ledi_outbox_correction_guard() RETURNS trigger AS $fn$
DECLARE
  -- via jsonb: este arquivo é reexecutado pela 20261007300001, antes de a
  -- 20261007300002 criar a coluna; ausente, é NULL (como no guarda acima).
  replaces uuid := (to_jsonb(NEW) ->> 'replaces_outbox_id')::uuid;
BEGIN
  IF replaces IS NOT NULL AND NEW.status <> 'correction_pending'
     AND EXISTS (SELECT 1 FROM ledi_outbox o WHERE o.id = replaces AND o.status = 'accepted') THEN
    RAISE EXCEPTION 'ledi_outbox: the correction of an accepted ficha stays correction_pending (api#41)';
  END IF;
  IF TG_OP = 'UPDATE' AND OLD.status = 'correction_pending' AND NEW.status IS DISTINCT FROM OLD.status THEN
    RAISE EXCEPTION 'ledi_outbox: the correction of an accepted ficha stays correction_pending (api#41)';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

DO $do$
BEGIN
  IF to_regclass('public.ledi_outbox') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS ledi_outbox_correction_guard ON ledi_outbox';
    EXECUTE 'CREATE TRIGGER ledi_outbox_correction_guard
      BEFORE INSERT OR UPDATE ON ledi_outbox
      FOR EACH ROW EXECUTE FUNCTION rota_ledi_outbox_correction_guard()';
  END IF;
END
$do$;

-- Leituras administrativas (Task 23 do módulo 19; decisão do usuário
-- 2026-10-09): guardadas para sempre. Nenhum UPDATE nem DELETE — sem exceção
-- de re-cifra (só ids, nada cifrado) e sem exceção de exclusão LGPD (como
-- clinical_record_openings: paciente atendido é retido, ADR 0026) — e nenhum
-- TRUNCATE.
DO $do$
BEGIN
  IF to_regclass('public.clinical_record_administrative_reads') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS clinical_record_administrative_reads_append_only ON clinical_record_administrative_reads';
    EXECUTE 'CREATE TRIGGER clinical_record_administrative_reads_append_only
      BEFORE UPDATE OR DELETE ON clinical_record_administrative_reads
      FOR EACH ROW EXECUTE FUNCTION rota_append_only()';
    EXECUTE 'DROP TRIGGER IF EXISTS clinical_record_administrative_reads_append_only_truncate ON clinical_record_administrative_reads';
    EXECUTE 'CREATE TRIGGER clinical_record_administrative_reads_append_only_truncate
      BEFORE TRUNCATE ON clinical_record_administrative_reads
      FOR EACH STATEMENT EXECUTE FUNCTION rota_append_only()';
  END IF;
END
$do$;

-- ADR 0032: assinatura gravada não muda. Só a validação (estado, instante e
-- motivos) é regravada; sob rota.reencrypting (CityEncryption.allowing_reencryption),
-- só as colunas cifradas. DELETE e TRUNCATE recusados.
CREATE OR REPLACE FUNCTION rota_signature_guard() RETURNS trigger AS $fn$
DECLARE
  verification text[] := ARRAY['last_verification', 'last_verification_at', 'last_verification_reasons'];
  encrypted text[] := ARRAY['canonical_json', 'cades', 'signed_pdf', 'validation_material', 'signer_cpf'];
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'signatures is append-only: DELETE refused';
  END IF;
  IF (to_jsonb(NEW) - verification) = (to_jsonb(OLD) - verification) THEN
    RETURN NEW;
  END IF;
  IF current_setting('rota.reencrypting', true) = 'on' AND (to_jsonb(NEW) - encrypted) = (to_jsonb(OLD) - encrypted) THEN
    RETURN NEW;
  END IF;
  RAISE EXCEPTION 'a recorded signature never changes';
END;
$fn$ LANGUAGE plpgsql;

-- ADR 0032: o pedido não troca de documento nem de autor, não some e não sai de
-- estado resolvido (signed, returned_to_paper) — exceto a re-cifra do motivo.
CREATE OR REPLACE FUNCTION rota_signature_request_guard() RETURNS trigger AS $fn$
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'signature_requests is append-only: DELETE refused';
  END IF;
  IF (NEW.document_type, NEW.document_id, NEW.consultation_id, NEW.author_user_id)
     IS DISTINCT FROM (OLD.document_type, OLD.document_id, OLD.consultation_id, OLD.author_user_id) THEN
    RAISE EXCEPTION 'signature request identity columns never change';
  END IF;
  IF OLD.status IN ('signed', 'returned_to_paper') THEN
    IF current_setting('rota.reencrypting', true) = 'on' AND (to_jsonb(NEW) - 'return_note') = (to_jsonb(OLD) - 'return_note') THEN
      RETURN NEW;
    END IF;
    RAISE EXCEPTION 'a resolved signature request never changes';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

DO $do$
BEGIN
  IF to_regclass('public.signatures') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS signatures_guard ON signatures';
    EXECUTE 'CREATE TRIGGER signatures_guard
      BEFORE UPDATE OR DELETE ON signatures
      FOR EACH ROW EXECUTE FUNCTION rota_signature_guard()';
    EXECUTE 'DROP TRIGGER IF EXISTS signatures_append_only_truncate ON signatures';
    EXECUTE 'CREATE TRIGGER signatures_append_only_truncate
      BEFORE TRUNCATE ON signatures
      FOR EACH STATEMENT EXECUTE FUNCTION rota_append_only()';
  END IF;
  IF to_regclass('public.signature_requests') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS signature_requests_guard ON signature_requests';
    EXECUTE 'CREATE TRIGGER signature_requests_guard
      BEFORE UPDATE OR DELETE ON signature_requests
      FOR EACH ROW EXECUTE FUNCTION rota_signature_request_guard()';
    EXECUTE 'DROP TRIGGER IF EXISTS signature_requests_append_only_truncate ON signature_requests';
    EXECUTE 'CREATE TRIGGER signature_requests_append_only_truncate
      BEFORE TRUNCATE ON signature_requests
      FOR EACH STATEMENT EXECUTE FUNCTION rota_append_only()';
  END IF;
END
$do$;

-- Documentos clínicos (ADR 0033, Invariantes; spec 2026-10-09 §4): nascem
-- emitidos; nunca somem; só mudam (a) de issued para cancelled, com motivo,
-- data e usuário e nada mais; (b) de digital para paper, pela volta ao papel
-- do 19b, se ainda não há assinatura gravada; (c) na re-cifra (rota.reencrypting),
-- só o conteúdo e o motivo cifrados. paper → digital nunca.
CREATE OR REPLACE FUNCTION rota_clinical_document_guard() RETURNS trigger AS $fn$
DECLARE
  cancel_cols text[] := ARRAY['status', 'cancel_reason', 'cancelled_at', 'cancelled_by_user_id'];
  encrypted text[] := ARRAY['content', 'cancel_reason'];
BEGIN
  -- Módulo 32a (ADR 0050, R4): a fusão do provisório só troca `patient_id`, sob a marca.
  IF TG_OP = 'UPDATE' AND rota_patient_merge_ok(to_jsonb(OLD), to_jsonb(NEW)) THEN
    RETURN NEW;
  END IF;
  IF TG_OP = 'INSERT' THEN
    IF NEW.status <> 'issued' THEN
      RAISE EXCEPTION 'clinical_documents: a document is born issued';
    END IF;
    -- Módulo 32a (ADR 0050; ck_clinical_documents_citizen): sem cidadão e sem
    -- ação do CAPS, só o documento de um atendimento walk_in, preso ao paciente
    -- dele (a pessoa do walk_in é o paciente). Lido via jsonb: este arquivo roda também nas migrações
    -- anteriores às colunas psychosocial_action_id e origin_kind.
    IF NEW.citizen_id IS NULL AND (to_jsonb(NEW) ->> 'psychosocial_action_id') IS NULL
       AND NOT EXISTS (SELECT 1 FROM attendances a WHERE a.id = NEW.attendance_id
                       AND (to_jsonb(a) ->> 'origin_kind') = 'walk_in'
                       AND (to_jsonb(a) ->> 'patient_id')::uuid = NEW.patient_id) THEN
      RAISE EXCEPTION 'clinical_documents: a document without citizen belongs to a walk_in attendance (its patient) or a CAPS action';
    END IF;
    RETURN NEW;
  END IF;
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'clinical_documents is append-only: DELETE refused';
  END IF;
  IF current_setting('rota.reencrypting', true) = 'on' AND (to_jsonb(NEW) - encrypted) = (to_jsonb(OLD) - encrypted) THEN
    RETURN NEW;
  END IF;
  IF OLD.status = 'issued' AND NEW.status = 'cancelled' AND (to_jsonb(NEW) - cancel_cols) = (to_jsonb(OLD) - cancel_cols) THEN
    RETURN NEW;
  END IF;
  IF OLD.issue_mode = 'digital' AND NEW.issue_mode = 'paper' AND (to_jsonb(NEW) - 'issue_mode') = (to_jsonb(OLD) - 'issue_mode')
     AND NOT EXISTS (SELECT 1 FROM signatures s WHERE s.document_type = 'ClinicalDocument' AND s.document_id = NEW.id) THEN
    RETURN NEW;
  END IF;
  RAISE EXCEPTION 'clinical_documents: an issued document never changes; it is only cancelled by its author';
END;
$fn$ LANGUAGE plpgsql;

-- Itens da receita: nascem na MESMA transação do documento (que é uma
-- receita) e nunca mudam, salvo a re-cifra dos textos.
CREATE OR REPLACE FUNCTION rota_prescription_item_insert_guard() RETURNS trigger AS $fn$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM clinical_documents d WHERE d.id = NEW.clinical_document_id AND d.kind = 'prescription'
                 AND d.txid = txid_current()) THEN
    RAISE EXCEPTION 'prescription_items are born with their prescription, in the same transaction';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

-- Itens da versão do protocolo: nascem com a versão (mesma transação).
CREATE OR REPLACE FUNCTION rota_nursing_protocol_item_insert_guard() RETURNS trigger AS $fn$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM nursing_protocol_versions v WHERE v.id = NEW.nursing_protocol_version_id
                 AND v.txid = txid_current()) THEN
    RAISE EXCEPTION 'nursing_protocol_version_items are born with their version, in the same transaction';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

-- Lista de medicamentos em uso (ADR 0033, Invariantes): o estado só nasce e só
-- muda com um evento da MESMA transação com o mesmo status
-- (Patients::ApplyMedicationEvent grava o evento antes; a FK do evento é
-- DEFERRABLE). Identidade fixa; nunca some; a re-cifra regrava só os textos.
CREATE OR REPLACE FUNCTION rota_patient_medication_guard() RETURNS trigger AS $fn$
DECLARE
  encrypted text[] := ARRAY['free_text', 'label', 'dosage_summary'];
BEGIN
  -- Módulo 32a (ADR 0050, R4): a fusão do provisório só troca `patient_id`, sob a marca.
  IF TG_OP = 'UPDATE' AND rota_patient_merge_ok(to_jsonb(OLD), to_jsonb(NEW)) THEN
    RETURN NEW;
  END IF;
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'patient_medications is append-only: DELETE refused';
  END IF;
  IF TG_OP = 'UPDATE' THEN
    IF current_setting('rota.reencrypting', true) = 'on' AND (to_jsonb(NEW) - encrypted) = (to_jsonb(OLD) - encrypted) THEN
      RETURN NEW;
    END IF;
    IF NEW.id IS DISTINCT FROM OLD.id OR NEW.patient_id IS DISTINCT FROM OLD.patient_id
       OR NEW.catalog_item_id IS DISTINCT FROM OLD.catalog_item_id OR NEW.created_at IS DISTINCT FROM OLD.created_at THEN
      RAISE EXCEPTION 'patient_medications: identity columns never change';
    END IF;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM patient_medication_events e WHERE e.patient_medication_id = NEW.id
                 AND e.txid = txid_current() AND e.status_after = NEW.status) THEN
    RAISE EXCEPTION 'patient_medications: changes only through an event of the same transaction';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

DO $do$
DECLARE
  item text;
BEGIN
  IF to_regclass('public.clinical_documents') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS clinical_documents_guard ON clinical_documents';
    EXECUTE 'CREATE TRIGGER clinical_documents_guard
      BEFORE INSERT OR UPDATE OR DELETE ON clinical_documents
      FOR EACH ROW EXECUTE FUNCTION rota_clinical_document_guard()';
    EXECUTE 'DROP TRIGGER IF EXISTS prescription_items_born_with_document ON prescription_items';
    EXECUTE 'CREATE TRIGGER prescription_items_born_with_document
      BEFORE INSERT ON prescription_items
      FOR EACH ROW EXECUTE FUNCTION rota_prescription_item_insert_guard()';
    EXECUTE 'DROP TRIGGER IF EXISTS prescription_items_reencryption_only ON prescription_items';
    EXECUTE 'CREATE TRIGGER prescription_items_reencryption_only
      BEFORE UPDATE OR DELETE ON prescription_items
      FOR EACH ROW EXECUTE FUNCTION rota_reencryption_only(''free_text'', ''printed_description'', ''dosage_instructions'')';
    EXECUTE 'DROP TRIGGER IF EXISTS patient_medications_guard ON patient_medications';
    EXECUTE 'CREATE TRIGGER patient_medications_guard
      BEFORE INSERT OR UPDATE OR DELETE ON patient_medications
      FOR EACH ROW EXECUTE FUNCTION rota_patient_medication_guard()';
    EXECUTE 'DROP TRIGGER IF EXISTS patient_medication_events_reencryption_only ON patient_medication_events';
    EXECUTE 'CREATE TRIGGER patient_medication_events_reencryption_only
      BEFORE UPDATE OR DELETE ON patient_medication_events
      FOR EACH ROW EXECUTE FUNCTION rota_reencryption_only(''dosage_summary'')';
    EXECUTE 'DROP TRIGGER IF EXISTS nursing_protocol_version_items_born_with_version ON nursing_protocol_version_items';
    EXECUTE 'CREATE TRIGGER nursing_protocol_version_items_born_with_version
      BEFORE INSERT ON nursing_protocol_version_items
      FOR EACH ROW EXECUTE FUNCTION rota_nursing_protocol_item_insert_guard()';
    FOREACH item IN ARRAY ARRAY['nursing_protocols', 'nursing_protocol_versions', 'nursing_protocol_version_items',
                                'document_verification_lookups'] LOOP
      EXECUTE format('DROP TRIGGER IF EXISTS %I ON %I', item || '_append_only', item);
      EXECUTE format('CREATE TRIGGER %I BEFORE UPDATE OR DELETE ON %I FOR EACH ROW EXECUTE FUNCTION rota_append_only()',
                     item || '_append_only', item);
    END LOOP;
    FOREACH item IN ARRAY ARRAY['clinical_documents', 'prescription_items', 'patient_medications', 'patient_medication_events',
                                'nursing_protocols', 'nursing_protocol_versions', 'nursing_protocol_version_items',
                                'document_verification_lookups'] LOOP
      EXECUTE format('DROP TRIGGER IF EXISTS %I ON %I', item || '_append_only_truncate', item);
      EXECUTE format('CREATE TRIGGER %I BEFORE TRUNCATE ON %I FOR EACH STATEMENT EXECUTE FUNCTION rota_append_only()',
                     item || '_append_only_truncate', item);
    END LOOP;
  END IF;
END
$do$;

-- 19d (ADR 0034): estoque de números SNCR. Número nasce free; só
-- free → used (com documento) e used → voided; número, tipo, lote, dono e
-- simulado nunca mudam; nada é apagado. Lote só acréscimo.
CREATE OR REPLACE FUNCTION rota_sncr_number_guard() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'sncr_numbers: DELETE refused';
  END IF;
  IF TG_OP = 'INSERT' THEN
    IF NEW.status <> 'free' OR NEW.document_id IS NOT NULL THEN
      RAISE EXCEPTION 'sncr_numbers: a number is born free';
    END IF;
    RETURN NEW;
  END IF;
  IF NEW.id <> OLD.id OR NEW.number <> OLD.number OR NEW.kind <> OLD.kind OR NEW.batch_id <> OLD.batch_id OR NEW.user_id <> OLD.user_id
     OR NEW.simulated <> OLD.simulated OR NEW.created_at <> OLD.created_at THEN
    RAISE EXCEPTION 'sncr_numbers: a number never changes';
  END IF;
  IF OLD.status = 'free' AND NEW.status = 'used' AND NEW.document_id IS NOT NULL THEN
    RETURN NEW;
  END IF;
  IF OLD.status = 'used' AND NEW.status = 'voided' AND NEW.document_id = OLD.document_id AND NEW.used_at = OLD.used_at THEN
    RETURN NEW;
  END IF;
  RAISE EXCEPTION 'sncr_numbers: transition % -> % refused', OLD.status, NEW.status;
END
$$;

CREATE OR REPLACE FUNCTION rota_sncr_append_only() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  RAISE EXCEPTION '%: append-only (% refused)', TG_TABLE_NAME, TG_OP;
END
$$;

DO $$
BEGIN
  IF to_regclass('public.sncr_numbers') IS NOT NULL THEN
    DROP TRIGGER IF EXISTS sncr_numbers_guard ON sncr_numbers;
    CREATE TRIGGER sncr_numbers_guard BEFORE INSERT OR UPDATE OR DELETE ON sncr_numbers
      FOR EACH ROW EXECUTE FUNCTION rota_sncr_number_guard();
    DROP TRIGGER IF EXISTS sncr_numbers_no_truncate ON sncr_numbers;
    CREATE TRIGGER sncr_numbers_no_truncate BEFORE TRUNCATE ON sncr_numbers
      FOR EACH STATEMENT EXECUTE FUNCTION rota_sncr_append_only();
  END IF;
  IF to_regclass('public.sncr_number_batches') IS NOT NULL THEN
    DROP TRIGGER IF EXISTS sncr_number_batches_append_only ON sncr_number_batches;
    CREATE TRIGGER sncr_number_batches_append_only BEFORE UPDATE OR DELETE ON sncr_number_batches
      FOR EACH ROW EXECUTE FUNCTION rota_sncr_append_only();
    DROP TRIGGER IF EXISTS sncr_number_batches_no_truncate ON sncr_number_batches;
    CREATE TRIGGER sncr_number_batches_no_truncate BEFORE TRUNCATE ON sncr_number_batches
      FOR EACH STATEMENT EXECUTE FUNCTION rota_sncr_append_only();
  END IF;
END
$$;

-- Módulo 21a (ADR 0036, Invariantes; Desvio 6): o pedido de exame. Nasce
-- aguardando; identidade fixa; o cache da situação (status, etapa, prazo,
-- prestador, agenda, escalonamento) só muda com um evento do MESMO pedido
-- gravado na MESMA transação; nunca some. Re-cifra: só as colunas cifradas.
CREATE OR REPLACE FUNCTION rota_exam_order_guard() RETURNS trigger AS $fn$
DECLARE
  encrypted text[] := ARRAY['requester_name', 'requester_cns'];
  identity text[] := ARRAY['id', 'patient_id', 'sigtap_code', 'sigtap_competence', 'priority', 'cid10_justification',
                           'requester_user_id', 'requester_name', 'requester_cns', 'unit_id', 'origin',
                           'consultation_exam_request_id', 'guide_file_id', 'short_code', 'created_by_user_id', 'created_at'];
BEGIN
  -- Módulo 32a (ADR 0050, R4): a fusão do provisório só troca `patient_id`, sob a marca.
  IF TG_OP = 'UPDATE' AND rota_patient_merge_ok(to_jsonb(OLD), to_jsonb(NEW)) THEN
    RETURN NEW;
  END IF;
  IF TG_OP = 'INSERT' THEN
    IF NEW.status NOT IN ('awaiting_authorization', 'awaiting_schedule') THEN
      RAISE EXCEPTION 'exam_orders: an order is born awaiting authorization or schedule';
    END IF;
    RETURN NEW;
  END IF;
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'exam_orders is append-only: DELETE refused';
  END IF;
  IF current_setting('rota.reencrypting', true) = 'on' AND (to_jsonb(NEW) - encrypted) = (to_jsonb(OLD) - encrypted) THEN
    RETURN NEW;
  END IF;
  -- ADR 0037 (F-21.24): o número do GAL é registrado UMA vez, sem evento.
  IF OLD.gal_requisition IS NOT NULL AND NEW.gal_requisition IS DISTINCT FROM OLD.gal_requisition THEN
    RAISE EXCEPTION 'exam_orders: gal_requisition is recorded once';
  END IF;
  IF OLD.gal_requisition IS NULL AND NEW.gal_requisition IS NOT NULL
     AND (to_jsonb(NEW) - 'gal_requisition' - 'updated_at') = (to_jsonb(OLD) - 'gal_requisition' - 'updated_at') THEN
    RETURN NEW;
  END IF;
  IF (SELECT jsonb_object_agg(k, v) FROM jsonb_each(to_jsonb(NEW)) AS e(k, v) WHERE k = ANY(identity))
     IS DISTINCT FROM (SELECT jsonb_object_agg(k, v) FROM jsonb_each(to_jsonb(OLD)) AS e(k, v) WHERE k = ANY(identity)) THEN
    RAISE EXCEPTION 'exam_orders: identity never changes';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM exam_order_events e WHERE e.exam_order_id = NEW.id AND e.txid = txid_current()) THEN
    RAISE EXCEPTION 'exam_orders: status changes only with an event of the same transaction';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

-- Arquivo do exame (guia, laudo): bytes cifrados nunca mudam (salvo a
-- re-cifra); consumed_at só nasce uma vez; só o arquivo nunca usado pode
-- ser apagado (purga dos órfãos de 24 h).
CREATE OR REPLACE FUNCTION rota_exam_file_guard() RETURNS trigger AS $fn$
BEGIN
  IF TG_OP = 'DELETE' THEN
    IF OLD.consumed_at IS NOT NULL THEN
      RAISE EXCEPTION 'exam_files: a consumed file is never deleted';
    END IF;
    RETURN OLD;
  END IF;
  IF current_setting('rota.reencrypting', true) = 'on' AND (to_jsonb(NEW) - 'data') = (to_jsonb(OLD) - 'data') THEN
    RETURN NEW;
  END IF;
  IF OLD.consumed_at IS NULL AND NEW.consumed_at IS NOT NULL
     AND (to_jsonb(NEW) - 'consumed_at') = (to_jsonb(OLD) - 'consumed_at') THEN
    RETURN NEW;
  END IF;
  RAISE EXCEPTION 'exam_files: a file never changes (only consumed once)';
END;
$fn$ LANGUAGE plpgsql;

DO $do$
DECLARE
  item text;
BEGIN
  IF to_regclass('public.exam_orders') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS exam_orders_guard ON exam_orders';
    EXECUTE 'CREATE TRIGGER exam_orders_guard
      BEFORE INSERT OR UPDATE OR DELETE ON exam_orders
      FOR EACH ROW EXECUTE FUNCTION rota_exam_order_guard()';
    EXECUTE 'DROP TRIGGER IF EXISTS exam_files_guard ON exam_files';
    EXECUTE 'CREATE TRIGGER exam_files_guard
      BEFORE UPDATE OR DELETE ON exam_files
      FOR EACH ROW EXECUTE FUNCTION rota_exam_file_guard()';
    EXECUTE 'DROP TRIGGER IF EXISTS exam_order_events_reencryption_only ON exam_order_events';
    EXECUTE 'CREATE TRIGGER exam_order_events_reencryption_only
      BEFORE UPDATE OR DELETE ON exam_order_events
      FOR EACH ROW EXECUTE FUNCTION rota_reencryption_only(''reason'')';
    EXECUTE 'DROP TRIGGER IF EXISTS exam_results_reencryption_only ON exam_results';
    EXECUTE 'CREATE TRIGGER exam_results_reencryption_only
      BEFORE UPDATE OR DELETE ON exam_results
      FOR EACH ROW EXECUTE FUNCTION rota_reencryption_only(''values'')';
    FOREACH item IN ARRAY ARRAY['exam_orders', 'exam_order_events', 'exam_results', 'exam_files'] LOOP
      EXECUTE format('DROP TRIGGER IF EXISTS %I ON %I', item || '_append_only_truncate', item);
      EXECUTE format('CREATE TRIGGER %I BEFORE TRUNCATE ON %I FOR EACH STATEMENT EXECUTE FUNCTION rota_append_only()',
                     item || '_append_only_truncate', item);
    END LOOP;
  END IF;
END
$do$;

-- Módulo 21b (ADR 0037, Invariantes): versão do exame, resultados, recibos
-- HL7, itens do laudo e avisos de crítico só crescem; o laudo só anda para a
-- frente (pending_signature → released|withdrawn; released → rectified) e o
-- conteúdo nunca muda; requisição, item, amostra e remessa nunca somem. A
-- sequência do número da requisição mora aqui (o dump não a representa).
CREATE OR REPLACE FUNCTION rota_lab_report_guard() RETURNS trigger AS $fn$
DECLARE
  encrypted text[] := ARRAY['content', 'rectification_reason', 'rectification_contacts'];
  moving text[] := ARRAY['status', 'released_at', 'pdf_file_id', 'pdf_sha256', 'updated_at'];
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'lab_reports is append-only: DELETE refused';
  END IF;
  IF current_setting('rota.reencrypting', true) = 'on' AND (to_jsonb(NEW) - encrypted) = (to_jsonb(OLD) - encrypted) THEN
    RETURN NEW;
  END IF;
  IF (to_jsonb(NEW) - moving) IS DISTINCT FROM (to_jsonb(OLD) - moving) THEN
    RAISE EXCEPTION 'lab_reports: a report never changes (only its status moves forward)';
  END IF;
  -- Notas #5: liberar grava data, PDF e hash juntos; devolver (withdrawn)
  -- nunca ganha liberação nem PDF; toque sem mudar a situação cai no RAISE.
  IF OLD.status = 'pending_signature' AND NEW.status = 'released'
     AND NEW.released_at IS NOT NULL AND NEW.pdf_file_id IS NOT NULL AND NEW.pdf_sha256 IS NOT NULL THEN
    RETURN NEW;
  END IF;
  IF OLD.status = 'pending_signature' AND NEW.status = 'withdrawn'
     AND NEW.released_at IS NULL AND NEW.pdf_file_id IS NULL AND NEW.pdf_sha256 IS NULL THEN
    RETURN NEW;
  END IF;
  IF OLD.status = 'released' AND NEW.status = 'rectified'
     AND (NEW.released_at, NEW.pdf_file_id, NEW.pdf_sha256) IS NOT DISTINCT FROM (OLD.released_at, OLD.pdf_file_id, OLD.pdf_sha256) THEN
    RETURN NEW;
  END IF;
  RAISE EXCEPTION 'lab_reports: status % -> % refused', OLD.status, NEW.status;
END;
$fn$ LANGUAGE plpgsql;

-- Recibo HL7 (ADR 0037; B10): o bruto cifrado só aceita a re-cifra ou a
-- purga (raw → NULL; política de retenção a decidir); nada mais muda e a
-- linha nunca some.
CREATE OR REPLACE FUNCTION rota_lab_hl7_receipt_guard() RETURNS trigger AS $fn$
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'lab_hl7_receipts is append-only: DELETE refused';
  END IF;
  IF (to_jsonb(NEW) - 'raw') = (to_jsonb(OLD) - 'raw') THEN
    IF current_setting('rota.reencrypting', true) = 'on' AND OLD.raw IS NOT NULL AND NEW.raw IS NOT NULL THEN
      RETURN NEW;
    END IF;
    IF OLD.raw IS NOT NULL AND NEW.raw IS NULL THEN
      RETURN NEW;
    END IF;
  END IF;
  RAISE EXCEPTION 'lab_hl7_receipts is append-only: UPDATE refused';
END;
$fn$ LANGUAGE plpgsql;

DO $do$
DECLARE
  item text;
BEGIN
  IF to_regclass('public.lab_requisitions') IS NOT NULL THEN
    CREATE SEQUENCE IF NOT EXISTS lab_requisition_number_seq START 1 MAXVALUE 99999999;
    EXECUTE 'DROP TRIGGER IF EXISTS lab_reports_guard ON lab_reports';
    EXECUTE 'CREATE TRIGGER lab_reports_guard BEFORE UPDATE OR DELETE ON lab_reports
      FOR EACH ROW EXECUTE FUNCTION rota_lab_report_guard()';
    FOREACH item IN ARRAY ARRAY['lab_exam_versions', 'lab_report_items'] LOOP
      EXECUTE format('DROP TRIGGER IF EXISTS %I ON %I', item || '_append_only', item);
      EXECUTE format('CREATE TRIGGER %I BEFORE UPDATE OR DELETE ON %I FOR EACH ROW EXECUTE FUNCTION rota_append_only()',
                     item || '_append_only', item);
    END LOOP;
    EXECUTE 'DROP TRIGGER IF EXISTS lab_results_reencryption_only ON lab_results';
    EXECUTE 'CREATE TRIGGER lab_results_reencryption_only BEFORE UPDATE OR DELETE ON lab_results
      FOR EACH ROW EXECUTE FUNCTION rota_reencryption_only(''value'')';
    EXECUTE 'DROP TRIGGER IF EXISTS lab_hl7_receipts_guard ON lab_hl7_receipts';
    EXECUTE 'CREATE TRIGGER lab_hl7_receipts_guard BEFORE UPDATE OR DELETE ON lab_hl7_receipts
      FOR EACH ROW EXECUTE FUNCTION rota_lab_hl7_receipt_guard()';
    EXECUTE 'DROP TRIGGER IF EXISTS lab_critical_notices_reencryption_only ON lab_critical_notices';
    EXECUTE 'CREATE TRIGGER lab_critical_notices_reencryption_only BEFORE UPDATE OR DELETE ON lab_critical_notices
      FOR EACH ROW EXECUTE FUNCTION rota_reencryption_only(''notified_person'')';
    FOREACH item IN ARRAY ARRAY['lab_requisitions', 'lab_requisition_items', 'lab_samples', 'lab_shipments'] LOOP
      EXECUTE format('DROP TRIGGER IF EXISTS %I ON %I', item || '_no_delete', item);
      EXECUTE format('CREATE TRIGGER %I BEFORE DELETE ON %I FOR EACH ROW EXECUTE FUNCTION rota_append_only()',
                     item || '_no_delete', item);
    END LOOP;
    FOREACH item IN ARRAY ARRAY['lab_exam_versions', 'lab_results', 'lab_hl7_receipts', 'lab_reports', 'lab_report_items',
                                'lab_critical_notices', 'lab_requisitions', 'lab_requisition_items', 'lab_samples', 'lab_shipments'] LOOP
      EXECUTE format('DROP TRIGGER IF EXISTS %I ON %I', item || '_append_only_truncate', item);
      EXECUTE format('CREATE TRIGGER %I BEFORE TRUNCATE ON %I FOR EACH STATEMENT EXECUTE FUNCTION rota_append_only()',
                     item || '_append_only_truncate', item);
    END LOOP;
  END IF;
END
$do$;

-- Módulo 21c (ADR 0038, Invariantes): referências, valores, códigos de
-- barras, regras, rodadas do CEQ, lotes e movimentos de estoque só crescem;
-- exceção só cresce (justificativa cifrada aceita re-cifra); a corrida só
-- piora; o lote de controle só encerra; o bloqueio ganha UMA ação corretiva
-- e fecha UMA vez, com ação; a revisão decide uma vez; o lote em uso só
-- termina; aparelho, material e item de estoque nunca somem; saldo de lote
-- nunca negativo.
CREATE OR REPLACE FUNCTION rota_lab_qc_run_guard() RETURNS trigger AS $fn$
DECLARE
  moving text[] := ARRAY['status', 'evaluated_at', 'updated_at'];
  severity jsonb := '{"open": 0, "approved": 1, "warning": 2, "rejected": 3}';
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'lab_qc_runs is append-only: DELETE refused';
  END IF;
  IF (to_jsonb(NEW) - moving) IS DISTINCT FROM (to_jsonb(OLD) - moving) THEN
    RAISE EXCEPTION 'lab_qc_runs: a run never changes (only its status worsens)';
  END IF;
  IF (severity ->> NEW.status::text)::int < (severity ->> OLD.status::text)::int THEN
    RAISE EXCEPTION 'lab_qc_runs: status % -> % refused', OLD.status, NEW.status;
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION rota_lab_qc_lot_guard() RETURNS trigger AS $fn$
DECLARE
  moving text[] := ARRAY['status', 'closed_on', 'updated_at'];
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'lab_qc_lots is append-only: DELETE refused';
  END IF;
  IF (to_jsonb(NEW) - moving) IS NOT DISTINCT FROM (to_jsonb(OLD) - moving)
     AND OLD.status = 'in_use' AND NEW.status = 'closed' AND NEW.closed_on IS NOT NULL THEN
    RETURN NEW;
  END IF;
  RAISE EXCEPTION 'lab_qc_lots: only in_use -> closed is allowed';
END;
$fn$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION rota_lab_qc_block_guard() RETURNS trigger AS $fn$
DECLARE
  action_cols text[] := ARRAY['corrective_action', 'corrective_action_by_user_id', 'corrective_action_at'];
  close_cols text[] := ARRAY['closed_by_run_id', 'closed_by_user_id', 'closed_at'];
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'lab_qc_blocks is append-only: DELETE refused';
  END IF;
  IF (to_jsonb(NEW) - action_cols - close_cols - 'updated_at') IS DISTINCT FROM (to_jsonb(OLD) - action_cols - close_cols - 'updated_at')
     OR OLD.closed_at IS NOT NULL
     OR (OLD.corrective_action IS NOT NULL
         AND (NEW.corrective_action, NEW.corrective_action_by_user_id, NEW.corrective_action_at)
             IS DISTINCT FROM (OLD.corrective_action, OLD.corrective_action_by_user_id, OLD.corrective_action_at))
     OR (NEW.closed_at IS NOT NULL AND NEW.corrective_action IS NULL) THEN
    RAISE EXCEPTION 'lab_qc_blocks: one corrective action, closed once and only with it';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION rota_lab_qc_review_guard() RETURNS trigger AS $fn$
DECLARE
  moving text[] := ARRAY['decision', 'decided_by_user_id', 'decided_at', 'note', 'updated_at'];
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'lab_qc_review_items is append-only: DELETE refused';
  END IF;
  IF current_setting('rota.reencrypting', true) = 'on' AND (to_jsonb(NEW) - 'note') = (to_jsonb(OLD) - 'note') THEN
    RETURN NEW;
  END IF;
  IF (to_jsonb(NEW) - moving) IS NOT DISTINCT FROM (to_jsonb(OLD) - moving)
     AND OLD.decision = 'pending' AND NEW.decision IN ('kept', 'rectify')
     AND NEW.decided_by_user_id IS NOT NULL AND NEW.decided_at IS NOT NULL THEN
    RETURN NEW;
  END IF;
  RAISE EXCEPTION 'lab_qc_review_items: a review is decided once';
END;
$fn$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION rota_lab_supply_in_use_guard() RETURNS trigger AS $fn$
DECLARE
  moving text[] := ARRAY['ended_at', 'ended_by_user_id', 'updated_at'];
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'lab_supply_in_use is append-only: DELETE refused';
  END IF;
  IF (to_jsonb(NEW) - moving) IS NOT DISTINCT FROM (to_jsonb(OLD) - moving)
     AND OLD.ended_at IS NULL AND NEW.ended_at IS NOT NULL THEN
    RETURN NEW;
  END IF;
  RAISE EXCEPTION 'lab_supply_in_use: a lot in use only ends, once';
END;
$fn$ LANGUAGE plpgsql;

-- Saldo do lote (soma dos movimentos) nunca negativo. A aplicação já trava o
-- lote antes de gravar; este é o cinto de segurança.
CREATE OR REPLACE FUNCTION rota_lab_supply_balance_guard() RETURNS trigger AS $fn$
BEGIN
  IF (SELECT COALESCE(SUM(quantity), 0) FROM lab_supply_movements WHERE lab_supply_lot_id = NEW.lab_supply_lot_id) < 0 THEN
    RAISE EXCEPTION 'lab_supply_movements: negative balance refused';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

DO $do$
DECLARE
  item text;
BEGIN
  IF to_regclass('public.lab_qc_runs') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS lab_qc_runs_guard ON lab_qc_runs';
    EXECUTE 'CREATE TRIGGER lab_qc_runs_guard BEFORE UPDATE OR DELETE ON lab_qc_runs FOR EACH ROW EXECUTE FUNCTION rota_lab_qc_run_guard()';
    EXECUTE 'DROP TRIGGER IF EXISTS lab_qc_lots_guard ON lab_qc_lots';
    EXECUTE 'CREATE TRIGGER lab_qc_lots_guard BEFORE UPDATE OR DELETE ON lab_qc_lots FOR EACH ROW EXECUTE FUNCTION rota_lab_qc_lot_guard()';
    EXECUTE 'DROP TRIGGER IF EXISTS lab_qc_blocks_guard ON lab_qc_blocks';
    EXECUTE 'CREATE TRIGGER lab_qc_blocks_guard BEFORE UPDATE OR DELETE ON lab_qc_blocks FOR EACH ROW EXECUTE FUNCTION rota_lab_qc_block_guard()';
    EXECUTE 'DROP TRIGGER IF EXISTS lab_qc_review_items_guard ON lab_qc_review_items';
    EXECUTE 'CREATE TRIGGER lab_qc_review_items_guard BEFORE UPDATE OR DELETE ON lab_qc_review_items FOR EACH ROW EXECUTE FUNCTION rota_lab_qc_review_guard()';
    EXECUTE 'DROP TRIGGER IF EXISTS lab_supply_in_use_guard ON lab_supply_in_use';
    EXECUTE 'CREATE TRIGGER lab_supply_in_use_guard BEFORE UPDATE OR DELETE ON lab_supply_in_use FOR EACH ROW EXECUTE FUNCTION rota_lab_supply_in_use_guard()';
    EXECUTE 'DROP TRIGGER IF EXISTS lab_supply_movements_balance ON lab_supply_movements';
    EXECUTE 'CREATE TRIGGER lab_supply_movements_balance AFTER INSERT ON lab_supply_movements FOR EACH ROW EXECUTE FUNCTION rota_lab_supply_balance_guard()';
    EXECUTE 'DROP TRIGGER IF EXISTS lab_qc_exceptions_reencryption_only ON lab_qc_exceptions';
    EXECUTE 'CREATE TRIGGER lab_qc_exceptions_reencryption_only BEFORE UPDATE OR DELETE ON lab_qc_exceptions
      FOR EACH ROW EXECUTE FUNCTION rota_reencryption_only(''justification'')';
    FOREACH item IN ARRAY ARRAY['lab_qc_lot_barcodes', 'lab_qc_targets', 'lab_qc_values', 'lab_qc_rules', 'lab_eqa_rounds', 'lab_eqa_annual_reports',
                                'lab_supply_lots', 'lab_supply_movements'] LOOP
      EXECUTE format('DROP TRIGGER IF EXISTS %I ON %I', item || '_append_only', item);
      EXECUTE format('CREATE TRIGGER %I BEFORE UPDATE OR DELETE ON %I FOR EACH ROW EXECUTE FUNCTION rota_append_only()',
                     item || '_append_only', item);
    END LOOP;
    FOREACH item IN ARRAY ARRAY['lab_instruments', 'lab_qc_materials', 'lab_supplies'] LOOP
      EXECUTE format('DROP TRIGGER IF EXISTS %I ON %I', item || '_no_delete', item);
      EXECUTE format('CREATE TRIGGER %I BEFORE DELETE ON %I FOR EACH ROW EXECUTE FUNCTION rota_append_only()',
                     item || '_no_delete', item);
    END LOOP;
    FOREACH item IN ARRAY ARRAY['lab_instruments', 'lab_qc_materials', 'lab_qc_lots', 'lab_qc_lot_barcodes', 'lab_qc_targets',
                                'lab_qc_runs', 'lab_qc_values', 'lab_qc_rules', 'lab_qc_blocks', 'lab_qc_exceptions',
                                'lab_qc_review_items', 'lab_eqa_rounds', 'lab_eqa_annual_reports', 'lab_supplies', 'lab_supply_lots',
                                'lab_supply_movements', 'lab_supply_in_use'] LOOP
      EXECUTE format('DROP TRIGGER IF EXISTS %I ON %I', item || '_append_only_truncate', item);
      EXECUTE format('CREATE TRIGGER %I BEFORE TRUNCATE ON %I FOR EACH STATEMENT EXECUTE FUNCTION rota_append_only()',
                     item || '_append_only_truncate', item);
    END LOOP;
  END IF;
END
$do$;

-- Módulo 22 (ADR 0039): o procedimento realizado só anda na crítica
-- (recalculada no fechamento), no cancelamento (uma vez) e no arquivo que o
-- incluiu; o CBO só nasce de NULL; a re-cifra regrava só o motivo.
CREATE OR REPLACE FUNCTION rota_performed_procedure_guard() RETURNS trigger AS $fn$
DECLARE
  moving text[] := ARRAY['instrument', 'billable', 'blocking_reasons', 'sigtap_competence', 'sigtap_fallback', 'cbo_code',
                         'status', 'cancel_reason', 'cancelled_at', 'cancelled_by_user_id', 'billing_export_id', 'updated_at'];
BEGIN
  -- Módulo 32a (ADR 0050, R4): a fusão do provisório só troca `patient_id`, sob a marca.
  IF TG_OP = 'UPDATE' AND rota_patient_merge_ok(to_jsonb(OLD), to_jsonb(NEW)) THEN
    RETURN NEW;
  END IF;
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'performed_procedures is append-only: DELETE refused';
  END IF;
  IF current_setting('rota.reencrypting', true) = 'on' AND (to_jsonb(NEW) - 'cancel_reason') = (to_jsonb(OLD) - 'cancel_reason') THEN
    RETURN NEW;
  END IF;
  IF (to_jsonb(NEW) - moving) IS DISTINCT FROM (to_jsonb(OLD) - moving) THEN
    RAISE EXCEPTION 'performed_procedures: clinical content is immutable';
  END IF;
  IF OLD.cbo_code IS NOT NULL AND NEW.cbo_code IS DISTINCT FROM OLD.cbo_code THEN
    RAISE EXCEPTION 'performed_procedures: cbo_code only fills once';
  END IF;
  IF OLD.status = 'cancelled' AND ROW(NEW.status, NEW.cancel_reason, NEW.cancelled_at, NEW.cancelled_by_user_id)
       IS DISTINCT FROM ROW(OLD.status, OLD.cancel_reason, OLD.cancelled_at, OLD.cancelled_by_user_id) THEN
    RAISE EXCEPTION 'performed_procedures: a cancellation is final';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

-- Competência: estabelecimento e competência imutáveis; a versão só cresce.
CREATE OR REPLACE FUNCTION rota_billing_period_guard() RETURNS trigger AS $fn$
DECLARE
  moving text[] := ARRAY['status', 'version', 'closed_at', 'closed_by_user_id', 'reopened_reason', 'reopened_at',
                         'reopened_by_user_id', 'updated_at'];
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'billing_periods is append-only: DELETE refused';
  END IF;
  IF (to_jsonb(NEW) - moving) IS DISTINCT FROM (to_jsonb(OLD) - moving) THEN
    RAISE EXCEPTION 'billing_periods: establishment and competence are immutable';
  END IF;
  IF NEW.version < OLD.version THEN
    RAISE EXCEPTION 'billing_periods: version only grows';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

DO $do$
DECLARE
  item text;
BEGIN
  IF to_regclass('public.performed_procedures') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS performed_procedures_guard ON performed_procedures';
    EXECUTE 'CREATE TRIGGER performed_procedures_guard BEFORE UPDATE OR DELETE ON performed_procedures
      FOR EACH ROW EXECUTE FUNCTION rota_performed_procedure_guard()';
    EXECUTE 'DROP TRIGGER IF EXISTS billing_periods_guard ON billing_periods';
    EXECUTE 'CREATE TRIGGER billing_periods_guard BEFORE UPDATE OR DELETE ON billing_periods
      FOR EACH ROW EXECUTE FUNCTION rota_billing_period_guard()';
    EXECUTE 'DROP TRIGGER IF EXISTS billing_exports_reencryption_only ON billing_exports';
    EXECUTE 'CREATE TRIGGER billing_exports_reencryption_only BEFORE UPDATE OR DELETE ON billing_exports
      FOR EACH ROW EXECUTE FUNCTION rota_reencryption_only(''file'')';
    FOREACH item IN ARRAY ARRAY['performed_procedures', 'billing_periods', 'billing_exports'] LOOP
      EXECUTE format('DROP TRIGGER IF EXISTS %I ON %I', item || '_append_only_truncate', item);
      EXECUTE format('CREATE TRIGGER %I BEFORE TRUNCATE ON %I FOR EACH STATEMENT EXECUTE FUNCTION rota_append_only()',
                     item || '_append_only_truncate', item);
    END LOOP;
  END IF;
END
$do$;

-- care_line_enrollments (ADR 0040; spec §4): a inscrição é ato clínico. Só a
-- saída muda, uma vez (active -> ended com motivo, data, quem e nota
-- opcional); nada se apaga (retém na exclusão LGPD).
CREATE OR REPLACE FUNCTION rota_care_line_enrollment_guard() RETURNS trigger AS $fn$
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'care_line_enrollments: rows are never deleted';
  END IF;
  -- Re-cifra (CityEncryption.allowing_reencryption): só o texto cifrado muda.
  IF current_setting('rota.reencrypting', true) = 'on'
     AND (to_jsonb(NEW) - ARRAY['anchor_date', 'ended_note']) = (to_jsonb(OLD) - ARRAY['anchor_date', 'ended_note']) THEN
    RETURN NEW;
  END IF;
  IF NEW.id IS DISTINCT FROM OLD.id OR NEW.patient_id IS DISTINCT FROM OLD.patient_id
     OR NEW.care_line_id IS DISTINCT FROM OLD.care_line_id OR NEW.team_id IS DISTINCT FROM OLD.team_id
     OR NEW.enrolled_by_user_id IS DISTINCT FROM OLD.enrolled_by_user_id OR NEW.suggestion_id IS DISTINCT FROM OLD.suggestion_id
     OR NEW.enrolled_at IS DISTINCT FROM OLD.enrolled_at OR NEW.source IS DISTINCT FROM OLD.source
     OR NEW.anchor_date IS DISTINCT FROM OLD.anchor_date OR NEW.created_at IS DISTINCT FROM OLD.created_at THEN
    RAISE EXCEPTION 'care_line_enrollments: only the ending columns change';
  END IF;
  IF OLD.status = 'ended' AND (NEW.status, NEW.ended_reason, NEW.ended_note, NEW.ended_at, NEW.ended_by_user_id)
     IS DISTINCT FROM (OLD.status, OLD.ended_reason, OLD.ended_note, OLD.ended_at, OLD.ended_by_user_id) THEN
    RAISE EXCEPTION 'care_line_enrollments: an ended enrollment is frozen';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

-- care_line_suggestions: pending -> accepted | dismissed, uma vez; decidida
-- congela. DELETE passa (exclusão LGPD do par).
CREATE OR REPLACE FUNCTION rota_care_line_suggestion_guard() RETURNS trigger AS $fn$
BEGIN
  -- Re-cifra (CityEncryption.allowing_reencryption): só o texto cifrado muda.
  IF current_setting('rota.reencrypting', true) = 'on' AND (to_jsonb(NEW) - 'dismiss_reason') = (to_jsonb(OLD) - 'dismiss_reason') THEN
    RETURN NEW;
  END IF;
  IF (NEW.id, NEW.patient_id, NEW.citizen_id, NEW.care_line_id, NEW.team_id, NEW.enrollment_id, NEW.reason, NEW.evidence_ref, NEW.created_at)
     IS DISTINCT FROM (OLD.id, OLD.patient_id, OLD.citizen_id, OLD.care_line_id, OLD.team_id, OLD.enrollment_id, OLD.reason, OLD.evidence_ref, OLD.created_at) THEN
    RAISE EXCEPTION 'care_line_suggestions: only the decision columns change';
  END IF;
  IF OLD.status <> 'pending' THEN
    RAISE EXCEPTION 'care_line_suggestions: a decided suggestion is frozen';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

-- care_outreach_contacts: só acréscimo.
CREATE OR REPLACE FUNCTION rota_care_outreach_contact_append_only() RETURNS trigger AS $fn$
BEGIN
  -- Re-cifra (CityEncryption.allowing_reencryption): só a nota cifrada muda.
  IF TG_OP = 'UPDATE' AND current_setting('rota.reencrypting', true) = 'on' AND (to_jsonb(NEW) - 'note') = (to_jsonb(OLD) - 'note') THEN
    RETURN NEW;
  END IF;
  RAISE EXCEPTION 'care_outreach_contacts: append-only (% refused)', TG_OP;
END;
$fn$ LANGUAGE plpgsql;

-- citizen_declared_conditions: só acréscimo; retirar grava withdrawn_at uma
-- vez. DELETE passa (a exclusão LGPD apaga e não retém).
CREATE OR REPLACE FUNCTION rota_citizen_declared_condition_guard() RETURNS trigger AS $fn$
BEGIN
  -- Re-cifra (CityEncryption.allowing_reencryption): só o texto cifrado muda.
  IF current_setting('rota.reencrypting', true) = 'on' AND (to_jsonb(NEW) - 'condition') = (to_jsonb(OLD) - 'condition') THEN
    RETURN NEW;
  END IF;
  IF (NEW.id, NEW.citizen_id, NEW.condition, NEW.declared_at) IS DISTINCT FROM (OLD.id, OLD.citizen_id, OLD.condition, OLD.declared_at)
     OR OLD.withdrawn_at IS NOT NULL OR NEW.withdrawn_at IS NULL THEN
    RAISE EXCEPTION 'citizen_declared_conditions: only withdrawn_at, once';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

DO $do$
BEGIN
  IF to_regclass('public.care_line_enrollments') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS care_line_enrollments_guard ON care_line_enrollments';
    EXECUTE 'CREATE TRIGGER care_line_enrollments_guard BEFORE UPDATE OR DELETE ON care_line_enrollments
      FOR EACH ROW EXECUTE FUNCTION rota_care_line_enrollment_guard()';
    EXECUTE 'DROP TRIGGER IF EXISTS care_line_suggestions_guard ON care_line_suggestions';
    EXECUTE 'CREATE TRIGGER care_line_suggestions_guard BEFORE UPDATE ON care_line_suggestions
      FOR EACH ROW EXECUTE FUNCTION rota_care_line_suggestion_guard()';
    EXECUTE 'DROP TRIGGER IF EXISTS care_outreach_contacts_append_only ON care_outreach_contacts';
    EXECUTE 'CREATE TRIGGER care_outreach_contacts_append_only BEFORE UPDATE OR DELETE ON care_outreach_contacts
      FOR EACH ROW EXECUTE FUNCTION rota_care_outreach_contact_append_only()';
    EXECUTE 'DROP TRIGGER IF EXISTS citizen_declared_conditions_guard ON citizen_declared_conditions';
    EXECUTE 'CREATE TRIGGER citizen_declared_conditions_guard BEFORE UPDATE ON citizen_declared_conditions
      FOR EACH ROW EXECUTE FUNCTION rota_citizen_declared_condition_guard()';
  END IF;
END
$do$;

-- Módulo 24a (ADR 0042): cadastro territorial. As versões de domicílio e de
-- cadastro individual são a fonte imutável da ficha LEDI: só acréscimo, e a
-- re-cifra regrava só as colunas cifradas. Microárea, domicílio, família e
-- cadastro nunca somem; a microárea não troca de equipe nem de código; a
-- família não troca de domicílio nem de responsável; o cadastro sai uma vez
-- (mudança ou óbito) e, saído, congela (só a re-cifra do cifrado passa).
CREATE OR REPLACE FUNCTION rota_no_delete() RETURNS trigger AS $fn$
BEGIN
  RAISE EXCEPTION '% : DELETE refused', TG_TABLE_NAME;
END;
$fn$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION rota_micro_area_guard() RETURNS trigger AS $fn$
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'micro_areas : DELETE refused';
  END IF;
  IF (NEW.id, NEW.team_id, NEW.code) IS DISTINCT FROM (OLD.id, OLD.team_id, OLD.code) THEN
    RAISE EXCEPTION 'micro_areas: id, team and code never change';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION rota_family_guard() RETURNS trigger AS $fn$
BEGIN
  IF (NEW.id, NEW.household_id, NEW.responsible_patient_id, NEW.created_at)
     IS DISTINCT FROM (OLD.id, OLD.household_id, OLD.responsible_patient_id, OLD.created_at) THEN
    RAISE EXCEPTION 'families: household and responsible never change';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION rota_individual_registration_guard() RETURNS trigger AS $fn$
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'individual_registrations: rows are never deleted';
  END IF;
  IF (NEW.id, NEW.patient_id, NEW.created_at) IS DISTINCT FROM (OLD.id, OLD.patient_id, OLD.created_at) THEN
    RAISE EXCEPTION 'individual_registrations: id, patient and created_at never change';
  END IF;
  -- Saída uma vez: com OLD.exit_reason preenchido nada muda (nem o motivo
  -- volta a nulo); só a re-cifra do texto cifrado passa.
  IF OLD.exit_reason IS NOT NULL THEN
    IF current_setting('rota.reencrypting', true) = 'on'
       AND (to_jsonb(NEW) - ARRAY['refused', 'death_certificate']) = (to_jsonb(OLD) - ARRAY['refused', 'death_certificate']) THEN
      RETURN NEW;
    END IF;
    RAISE EXCEPTION 'individual_registrations: an exited registration is frozen';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

DO $do$
DECLARE
  item text;
BEGIN
  IF to_regclass('public.individual_registrations') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS household_versions_reencryption_only ON household_versions';
    EXECUTE 'CREATE TRIGGER household_versions_reencryption_only BEFORE UPDATE OR DELETE ON household_versions
      FOR EACH ROW EXECUTE FUNCTION rota_reencryption_only(''address'', ''living_conditions'', ''contact_phone'', ''refused'', ''families_snapshot'', ''location'')';
    EXECUTE 'DROP TRIGGER IF EXISTS individual_registration_versions_reencryption_only ON individual_registration_versions';
    EXECUTE 'CREATE TRIGGER individual_registration_versions_reencryption_only BEFORE UPDATE OR DELETE ON individual_registration_versions
      FOR EACH ROW EXECUTE FUNCTION rota_reencryption_only(''identity'', ''identification'', ''sociodemographic'', ''health_conditions'',
                                                           ''street_situation'', ''refused'', ''death_certificate'')';
    EXECUTE 'DROP TRIGGER IF EXISTS individual_registrations_guard ON individual_registrations';
    EXECUTE 'CREATE TRIGGER individual_registrations_guard BEFORE UPDATE OR DELETE ON individual_registrations
      FOR EACH ROW EXECUTE FUNCTION rota_individual_registration_guard()';
    EXECUTE 'DROP TRIGGER IF EXISTS micro_areas_guard ON micro_areas';
    EXECUTE 'CREATE TRIGGER micro_areas_guard BEFORE UPDATE OR DELETE ON micro_areas
      FOR EACH ROW EXECUTE FUNCTION rota_micro_area_guard()';
    EXECUTE 'DROP TRIGGER IF EXISTS families_guard ON families';
    EXECUTE 'CREATE TRIGGER families_guard BEFORE UPDATE ON families
      FOR EACH ROW EXECUTE FUNCTION rota_family_guard()';
    FOREACH item IN ARRAY ARRAY['households', 'families'] LOOP
      EXECUTE format('DROP TRIGGER IF EXISTS %I ON %I', item || '_no_delete', item);
      EXECUTE format('CREATE TRIGGER %I BEFORE DELETE ON %I FOR EACH ROW EXECUTE FUNCTION rota_no_delete()',
                     item || '_no_delete', item);
    END LOOP;
    FOREACH item IN ARRAY ARRAY['micro_areas', 'households', 'household_versions', 'families', 'individual_registrations',
                                'individual_registration_versions'] LOOP
      EXECUTE format('DROP TRIGGER IF EXISTS %I ON %I', item || '_append_only_truncate', item);
      EXECUTE format('CREATE TRIGGER %I BEFORE TRUNCATE ON %I FOR EACH STATEMENT EXECUTE FUNCTION rota_append_only()',
                     item || '_append_only_truncate', item);
    END LOOP;
  END IF;
END
$do$;

-- Módulo 25 (ADR 0043): vigilância epidemiológica. A notificação nunca some
-- nem troca de paciente, doença, versão da lista, origem, consulta, adendo,
-- unidade ou data de criação; digitada (entered) e descartada (dismissed) são
-- terminais. As demais transições (ordem, versão otimista) ficam no código.
-- O andamento só recebe a re-cifra do motivo; a negativa semanal é só
-- acréscimo; a doença local nunca é apagada (desativa-se); TRUNCATE recusado.
CREATE OR REPLACE FUNCTION rota_disease_notification_guard() RETURNS trigger AS $fn$
BEGIN
  -- Módulo 32a (ADR 0050, R4): a fusão do provisório só troca `patient_id`, sob a marca.
  IF TG_OP = 'UPDATE' AND rota_patient_merge_ok(to_jsonb(OLD), to_jsonb(NEW)) THEN
    RETURN NEW;
  END IF;
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'disease_notifications: DELETE refused';
  END IF;
  IF (NEW.id, NEW.patient_id, NEW.disease_code, NEW.disease_list_version, NEW.origin, NEW.consultation_id, NEW.addendum_id,
      NEW.health_unit_id, NEW.created_at)
     IS DISTINCT FROM (OLD.id, OLD.patient_id, OLD.disease_code, OLD.disease_list_version, OLD.origin, OLD.consultation_id, OLD.addendum_id,
                       OLD.health_unit_id, OLD.created_at) THEN
    RAISE EXCEPTION 'disease_notifications: patient, disease, list version, origin, consultation, addendum, unit and created_at never change';
  END IF;
  IF OLD.status IN ('entered', 'dismissed') AND NEW.status IS DISTINCT FROM OLD.status THEN
    RAISE EXCEPTION 'disease_notifications: a % notification never changes status', OLD.status;
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

DO $do$
DECLARE
  item text;
BEGIN
  IF to_regclass('public.disease_notifications') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS disease_notifications_guard ON disease_notifications';
    EXECUTE 'CREATE TRIGGER disease_notifications_guard BEFORE UPDATE OR DELETE ON disease_notifications
      FOR EACH ROW EXECUTE FUNCTION rota_disease_notification_guard()';
    EXECUTE 'DROP TRIGGER IF EXISTS disease_notification_events_reencryption_only ON disease_notification_events';
    EXECUTE 'CREATE TRIGGER disease_notification_events_reencryption_only BEFORE UPDATE OR DELETE ON disease_notification_events
      FOR EACH ROW EXECUTE FUNCTION rota_reencryption_only(''reason'')';
    EXECUTE 'DROP TRIGGER IF EXISTS weekly_negative_reports_append_only ON weekly_negative_reports';
    EXECUTE 'CREATE TRIGGER weekly_negative_reports_append_only BEFORE UPDATE OR DELETE ON weekly_negative_reports
      FOR EACH ROW EXECUTE FUNCTION rota_append_only()';
    EXECUTE 'DROP TRIGGER IF EXISTS local_notifiable_diseases_no_delete ON local_notifiable_diseases';
    EXECUTE 'CREATE TRIGGER local_notifiable_diseases_no_delete BEFORE DELETE ON local_notifiable_diseases
      FOR EACH ROW EXECUTE FUNCTION rota_no_delete()';
    FOREACH item IN ARRAY ARRAY['disease_notifications', 'disease_notification_events', 'weekly_negative_reports',
                                'local_notifiable_diseases'] LOOP
      EXECUTE format('DROP TRIGGER IF EXISTS %I ON %I', item || '_append_only_truncate', item);
      EXECUTE format('CREATE TRIGGER %I BEFORE TRUNCATE ON %I FOR EACH STATEMENT EXECUTE FUNCTION rota_append_only()',
                     item || '_append_only_truncate', item);
    END LOOP;
  END IF;
END
$do$;

-- Módulo 26a (ADR 0044): regulação municipal. O rascunho na consulta (draft)
-- muda à vontade e pode ser apagado (consulta descartada); fora do rascunho o
-- pedido nunca some nem troca de paciente, consulta, solicitante (usuário,
-- CBO e unidade: o complemento não muda a autoria), alvo, data do pedido ou
-- data de criação, e encerrado (completed, denied,
-- cancelled, closed) não muda de situação. As demais transições (ordem,
-- versão otimista) ficam em CareRegulation::Transition. O diagnóstico (cid10,
-- ciap2) pode mudar fora do rascunho, pelo complemento.
CREATE OR REPLACE FUNCTION rota_regulation_request_guard() RETURNS trigger AS $fn$
BEGIN
  -- Módulo 32a (ADR 0050, R4): a fusão do provisório só troca `patient_id`, sob a marca.
  IF TG_OP = 'UPDATE' AND rota_patient_merge_ok(to_jsonb(OLD), to_jsonb(NEW)) THEN
    RETURN NEW;
  END IF;
  IF TG_OP = 'DELETE' THEN
    IF OLD.status = 'draft' THEN
      RETURN OLD;
    END IF;
    RAISE EXCEPTION 'regulation_requests: only a draft is deleted';
  END IF;
  IF NEW.id IS DISTINCT FROM OLD.id THEN
    RAISE EXCEPTION 'regulation_requests: id never changes';
  END IF;
  -- Módulo 26b (pré-voo A-c10): o tipo da autorização (authorization_kind)
  -- também não muda fora do rascunho. Lido por to_jsonb (N-n5: o arquivo roda
  -- em migrações anteriores à coluna).
  IF OLD.status <> 'draft'
     AND (NEW.patient_id, NEW.consultation_id, NEW.requester_user_id, NEW.requester_cbo, NEW.requester_unit_id, NEW.target_type,
          NEW.target_code, NEW.requested_at, NEW.created_at, to_jsonb(NEW) ->> 'authorization_kind')
         IS DISTINCT FROM (OLD.patient_id, OLD.consultation_id, OLD.requester_user_id, OLD.requester_cbo, OLD.requester_unit_id,
                           OLD.target_type, OLD.target_code, OLD.requested_at, OLD.created_at, to_jsonb(OLD) ->> 'authorization_kind') THEN
    RAISE EXCEPTION 'regulation_requests: patient, consultation, requester, unit, target, authorization kind, requested_at and created_at never change';
  END IF;
  IF OLD.status IN ('completed', 'denied', 'cancelled', 'closed') AND NEW.status IS DISTINCT FROM OLD.status THEN
    RAISE EXCEPTION 'regulation_requests: a % request never changes status', OLD.status;
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

-- Autorização: nunca some; só a liberação (released_at e release_reason),
-- uma vez, de nulo para preenchido — falta e atendimento não liberam, e uma
-- autorização liberada nunca volta a contar na cota. Sob rota.reencrypting
-- (CityEncryption.allowing_reencryption) só o motivo de pular é regravado.
-- Módulo 26b (Q17, pré-voo B2): redefinida no bloco "Módulo 26b" (fim do
-- arquivo), com número, estágio, validade da AIH e o motivo do teto; esta
-- definição fica aqui porque o trigger logo abaixo precisa da função criada.
CREATE OR REPLACE FUNCTION rota_regulation_authorization_guard() RETURNS trigger AS $fn$
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'regulation_authorizations: DELETE refused';
  END IF;
  IF current_setting('rota.reencrypting', true) = 'on' AND (to_jsonb(NEW) - 'skip_reason') = (to_jsonb(OLD) - 'skip_reason') THEN
    RETURN NEW;
  END IF;
  IF (to_jsonb(NEW) - ARRAY['released_at', 'release_reason']) IS DISTINCT FROM (to_jsonb(OLD) - ARRAY['released_at', 'release_reason']) THEN
    RAISE EXCEPTION 'regulation_authorizations: only released_at and release_reason change';
  END IF;
  IF OLD.released_at IS NOT NULL
     AND (NEW.released_at, NEW.release_reason) IS DISTINCT FROM (OLD.released_at, OLD.release_reason) THEN
    RAISE EXCEPTION 'regulation_authorizations: already released';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

DO $do$
DECLARE
  item text;
BEGIN
  IF to_regclass('public.regulation_requests') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS regulation_requests_guard ON regulation_requests';
    EXECUTE 'CREATE TRIGGER regulation_requests_guard BEFORE UPDATE OR DELETE ON regulation_requests
      FOR EACH ROW EXECUTE FUNCTION rota_regulation_request_guard()';
    EXECUTE 'DROP TRIGGER IF EXISTS regulation_request_events_reencryption_only ON regulation_request_events';
    EXECUTE 'CREATE TRIGGER regulation_request_events_reencryption_only BEFORE UPDATE OR DELETE ON regulation_request_events
      FOR EACH ROW EXECUTE FUNCTION rota_reencryption_only(''reason'')';
    EXECUTE 'DROP TRIGGER IF EXISTS regulation_authorizations_guard ON regulation_authorizations';
    EXECUTE 'CREATE TRIGGER regulation_authorizations_guard BEFORE UPDATE OR DELETE ON regulation_authorizations
      FOR EACH ROW EXECUTE FUNCTION rota_regulation_authorization_guard()';
    FOREACH item IN ARRAY ARRAY['care_providers', 'care_offers', 'regulation_risk_deadlines'] LOOP
      EXECUTE format('DROP TRIGGER IF EXISTS %I ON %I', item || '_no_delete', item);
      EXECUTE format('CREATE TRIGGER %I BEFORE DELETE ON %I FOR EACH ROW EXECUTE FUNCTION rota_no_delete()',
                     item || '_no_delete', item);
    END LOOP;
    -- nurse_requestable_items é configuração (a lista do enfermeiro): sai e
    -- volta, sem trigger.
    FOREACH item IN ARRAY ARRAY['regulation_requests', 'regulation_request_events', 'regulation_authorizations', 'care_providers',
                                'care_offers', 'regulation_risk_deadlines'] LOOP
      EXECUTE format('DROP TRIGGER IF EXISTS %I ON %I', item || '_append_only_truncate', item);
      EXECUTE format('CREATE TRIGGER %I BEFORE TRUNCATE ON %I FOR EACH STATEMENT EXECUTE FUNCTION rota_append_only()',
                     item || '_append_only_truncate', item);
    END LOOP;
  END IF;
END
$do$;

-- Módulo 27a (ADR 0045): farmácia e almoxarifado. O saldo é a soma dos
-- movimentos por (local, lote), só acréscimo, e nunca fica negativo (a
-- aplicação trava os lotes antes de gravar; este é o cinto de segurança, como
-- o do 21c). Lote, entrada, abertura e item de dispensação: só acréscimo.
-- Movimento, dispensação e receita externa: só a re-cifra do cifrado. A
-- transferência só é recebida (uma vez, de sent); o item dela só ganha o
-- recebido e o motivo da diferença (uma vez); o ajuste só é decidido (uma vez,
-- de pending); o vínculo do local só é revogado (uma vez). Local, mínimo e
-- parâmetros nunca somem. TRUNCATE recusado nas 15 tabelas.
CREATE OR REPLACE FUNCTION rota_stock_balance_guard() RETURNS trigger AS $fn$
BEGIN
  -- catalog_item_id é cópia do lote (para somar por item sem junção): nunca diverge.
  IF NEW.catalog_item_id IS DISTINCT FROM (SELECT catalog_item_id FROM stock_lots WHERE id = NEW.stock_lot_id) THEN
    RAISE EXCEPTION 'stock_movements: catalog_item_id differs from the lot';
  END IF;
  -- Módulo 29: o código do imunobiológico também é cópia do lote. Lido por
  -- to_jsonb: a coluna só nasce na 20261102900001, e este arquivo roda também
  -- nas migrações anteriores (como o I1 do módulo 23).
  IF (to_jsonb(NEW) ->> 'immunobiological_code') IS DISTINCT FROM
     (SELECT to_jsonb(l) ->> 'immunobiological_code' FROM stock_lots l WHERE l.id = NEW.stock_lot_id) THEN
    RAISE EXCEPTION 'stock_movements: immunobiological_code differs from the lot';
  END IF;
  -- Módulo 35a: o produto da vigilância ambiental também é cópia do lote
  -- (to_jsonb: a coluna só nasce na 20261116900002).
  IF (to_jsonb(NEW) ->> 'vector_product_id') IS DISTINCT FROM
     (SELECT to_jsonb(l) ->> 'vector_product_id' FROM stock_lots l WHERE l.id = NEW.stock_lot_id) THEN
    RAISE EXCEPTION 'stock_movements: vector_product_id differs from the lot';
  END IF;
  -- Módulo 27 insumos: o material do catálogo da plataforma também é cópia do
  -- lote (to_jsonb: a coluna só nasce na 20261127900001).
  IF (to_jsonb(NEW) ->> 'supply_catalog_item_id') IS DISTINCT FROM
     (SELECT to_jsonb(l) ->> 'supply_catalog_item_id' FROM stock_lots l WHERE l.id = NEW.stock_lot_id) THEN
    RAISE EXCEPTION 'stock_movements: supply_catalog_item_id differs from the lot';
  END IF;
  IF (SELECT COALESCE(SUM(quantity), 0) FROM stock_movements
      WHERE stock_location_id = NEW.stock_location_id AND stock_lot_id = NEW.stock_lot_id) < 0 THEN
    RAISE EXCEPTION 'stock_movements: negative balance refused';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

-- O item dispensado copia o item do catálogo do lote: nunca diverge.
CREATE OR REPLACE FUNCTION rota_dispensation_item_insert_guard() RETURNS trigger AS $fn$
BEGIN
  IF NEW.catalog_item_id IS DISTINCT FROM (SELECT catalog_item_id FROM stock_lots WHERE id = NEW.stock_lot_id) THEN
    RAISE EXCEPTION 'dispensation_items: catalog_item_id differs from the lot';
  END IF;
  -- Módulo 27 insumos (pré-voo A5): o material do catálogo da plataforma
  -- também é cópia do lote; e a linha de insumo só entra na dispensação por
  -- inscrição, que só leva linha de insumo. Lidos por to_jsonb: as colunas só
  -- nascem na 20261127900001 (lote) e na 20261127900002 (item e dispensação).
  IF (to_jsonb(NEW) ->> 'supply_catalog_item_id') IS DISTINCT FROM
     (SELECT to_jsonb(l) ->> 'supply_catalog_item_id' FROM stock_lots l WHERE l.id = NEW.stock_lot_id) THEN
    RAISE EXCEPTION 'dispensation_items: supply_catalog_item_id differs from the lot';
  END IF;
  IF ((to_jsonb(NEW) ->> 'supply_catalog_item_id') IS NOT NULL) IS DISTINCT FROM
     ((SELECT to_jsonb(d) ->> 'supply_enrollment_id' FROM dispensations d WHERE d.id = NEW.dispensation_id) IS NOT NULL) THEN
    RAISE EXCEPTION 'dispensation_items: a supply line belongs only to an enrollment dispensation, and only supply lines to it';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION rota_stock_transfer_guard() RETURNS trigger AS $fn$
DECLARE
  moving text[] := ARRAY['status', 'received_by_user_id', 'received_at'];
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'stock_transfers: DELETE refused';
  END IF;
  IF (to_jsonb(NEW) - moving) IS DISTINCT FROM (to_jsonb(OLD) - moving) THEN
    RAISE EXCEPTION 'stock_transfers: only status, received_by_user_id and received_at change';
  END IF;
  IF OLD.status <> 'sent' OR NEW.status = 'sent' THEN
    RAISE EXCEPTION 'stock_transfers: a transfer is received once';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION rota_stock_transfer_item_guard() RETURNS trigger AS $fn$
DECLARE
  moving text[] := ARRAY['quantity_received', 'difference_reason'];
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'stock_transfer_items: DELETE refused';
  END IF;
  IF current_setting('rota.reencrypting', true) = 'on'
     AND (to_jsonb(NEW) - 'difference_reason') = (to_jsonb(OLD) - 'difference_reason') THEN
    RETURN NEW;
  END IF;
  IF (to_jsonb(NEW) - moving) IS DISTINCT FROM (to_jsonb(OLD) - moving) THEN
    RAISE EXCEPTION 'stock_transfer_items: only quantity_received and difference_reason change';
  END IF;
  IF OLD.quantity_received IS NOT NULL OR OLD.difference_reason IS NOT NULL OR NEW.quantity_received IS NULL THEN
    RAISE EXCEPTION 'stock_transfer_items: an item is received once';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION rota_stock_adjustment_guard() RETURNS trigger AS $fn$
DECLARE
  moving text[] := ARRAY['status', 'decided_by_user_id', 'decided_at', 'decision_reason'];
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'stock_adjustments: DELETE refused';
  END IF;
  IF current_setting('rota.reencrypting', true) = 'on'
     AND (to_jsonb(NEW) - ARRAY['reason', 'decision_reason']) = (to_jsonb(OLD) - ARRAY['reason', 'decision_reason']) THEN
    RETURN NEW;
  END IF;
  IF (to_jsonb(NEW) - moving) IS DISTINCT FROM (to_jsonb(OLD) - moving) THEN
    RAISE EXCEPTION 'stock_adjustments: only status, decided_by_user_id, decided_at and decision_reason change';
  END IF;
  IF OLD.status <> 'pending' OR NEW.status NOT IN ('approved', 'rejected') THEN
    RAISE EXCEPTION 'stock_adjustments: a pending adjustment is decided once';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION rota_stock_location_staff_guard() RETURNS trigger AS $fn$
DECLARE
  moving text[] := ARRAY['revoked_at', 'revoked_by_user_id'];
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'stock_location_staff: DELETE refused';
  END IF;
  IF (to_jsonb(NEW) - moving) IS DISTINCT FROM (to_jsonb(OLD) - moving) THEN
    RAISE EXCEPTION 'stock_location_staff: only revoked_at and revoked_by_user_id change';
  END IF;
  IF OLD.revoked_at IS NOT NULL OR NEW.revoked_at IS NULL THEN
    RAISE EXCEPTION 'stock_location_staff: a link is revoked once';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

DO $do$
DECLARE
  item text;
BEGIN
  IF to_regclass('public.stock_movements') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS stock_movements_balance ON stock_movements';
    EXECUTE 'CREATE TRIGGER stock_movements_balance AFTER INSERT ON stock_movements
      FOR EACH ROW EXECUTE FUNCTION rota_stock_balance_guard()';
    EXECUTE 'DROP TRIGGER IF EXISTS dispensation_items_lot_item ON dispensation_items';
    EXECUTE 'CREATE TRIGGER dispensation_items_lot_item BEFORE INSERT ON dispensation_items
      FOR EACH ROW EXECUTE FUNCTION rota_dispensation_item_insert_guard()';
    EXECUTE 'DROP TRIGGER IF EXISTS stock_movements_reencryption_only ON stock_movements';
    EXECUTE 'CREATE TRIGGER stock_movements_reencryption_only BEFORE UPDATE OR DELETE ON stock_movements
      FOR EACH ROW EXECUTE FUNCTION rota_reencryption_only(''reason'')';
    -- Módulo 27 insumos (pré-voo A10): quem retira (20261127900002) também
    -- é regravado pela re-cifra. A lista com colunas que ainda não existem é
    -- inofensiva (jsonb - chave ausente).
    EXECUTE 'DROP TRIGGER IF EXISTS dispensations_reencryption_only ON dispensations';
    EXECUTE 'CREATE TRIGGER dispensations_reencryption_only BEFORE UPDATE OR DELETE ON dispensations
      FOR EACH ROW EXECUTE FUNCTION rota_reencryption_only(''notification_number'', ''collector_name'', ''collector_document'')';
    -- Módulo 27 insumos (pré-voo A10): o item dispensado deixa o só-acréscimo
    -- puro pela re-cifra do motivo da exceção de cota (20261127900002); o
    -- resto segue recusado.
    EXECUTE 'DROP TRIGGER IF EXISTS dispensation_items_append_only ON dispensation_items';
    EXECUTE 'DROP TRIGGER IF EXISTS dispensation_items_reencryption_only ON dispensation_items';
    EXECUTE 'CREATE TRIGGER dispensation_items_reencryption_only BEFORE UPDATE OR DELETE ON dispensation_items
      FOR EACH ROW EXECUTE FUNCTION rota_reencryption_only(''quota_override_reason'')';
    EXECUTE 'DROP TRIGGER IF EXISTS external_prescriptions_reencryption_only ON external_prescriptions';
    EXECUTE 'CREATE TRIGGER external_prescriptions_reencryption_only BEFORE UPDATE OR DELETE ON external_prescriptions
      FOR EACH ROW EXECUTE FUNCTION rota_reencryption_only(''notification_number'')';
    EXECUTE 'DROP TRIGGER IF EXISTS external_prescription_items_reencryption_only ON external_prescription_items';
    EXECUTE 'CREATE TRIGGER external_prescription_items_reencryption_only BEFORE UPDATE OR DELETE ON external_prescription_items
      FOR EACH ROW EXECUTE FUNCTION rota_reencryption_only(''dosage_instructions'')';
    EXECUTE 'DROP TRIGGER IF EXISTS stock_transfers_guard ON stock_transfers';
    EXECUTE 'CREATE TRIGGER stock_transfers_guard BEFORE UPDATE OR DELETE ON stock_transfers
      FOR EACH ROW EXECUTE FUNCTION rota_stock_transfer_guard()';
    EXECUTE 'DROP TRIGGER IF EXISTS stock_transfer_items_guard ON stock_transfer_items';
    EXECUTE 'CREATE TRIGGER stock_transfer_items_guard BEFORE UPDATE OR DELETE ON stock_transfer_items
      FOR EACH ROW EXECUTE FUNCTION rota_stock_transfer_item_guard()';
    EXECUTE 'DROP TRIGGER IF EXISTS stock_adjustments_guard ON stock_adjustments';
    EXECUTE 'CREATE TRIGGER stock_adjustments_guard BEFORE UPDATE OR DELETE ON stock_adjustments
      FOR EACH ROW EXECUTE FUNCTION rota_stock_adjustment_guard()';
    EXECUTE 'DROP TRIGGER IF EXISTS stock_location_staff_guard ON stock_location_staff';
    EXECUTE 'CREATE TRIGGER stock_location_staff_guard BEFORE UPDATE OR DELETE ON stock_location_staff
      FOR EACH ROW EXECUTE FUNCTION rota_stock_location_staff_guard()';
    FOREACH item IN ARRAY ARRAY['stock_lots', 'stock_entries', 'stock_openings'] LOOP
      EXECUTE format('DROP TRIGGER IF EXISTS %I ON %I', item || '_append_only', item);
      EXECUTE format('CREATE TRIGGER %I BEFORE UPDATE OR DELETE ON %I FOR EACH ROW EXECUTE FUNCTION rota_append_only()',
                     item || '_append_only', item);
    END LOOP;
    FOREACH item IN ARRAY ARRAY['stock_locations', 'stock_minimums', 'pharmacy_settings'] LOOP
      EXECUTE format('DROP TRIGGER IF EXISTS %I ON %I', item || '_no_delete', item);
      EXECUTE format('CREATE TRIGGER %I BEFORE DELETE ON %I FOR EACH ROW EXECUTE FUNCTION rota_no_delete()',
                     item || '_no_delete', item);
    END LOOP;
    FOREACH item IN ARRAY ARRAY['stock_locations', 'stock_location_staff', 'pharmacy_settings', 'stock_minimums', 'stock_lots',
                                'stock_entries', 'stock_openings', 'stock_transfers', 'stock_transfer_items', 'stock_adjustments',
                                'external_prescriptions', 'external_prescription_items', 'dispensations', 'dispensation_items',
                                'stock_movements'] LOOP
      EXECUTE format('DROP TRIGGER IF EXISTS %I ON %I', item || '_append_only_truncate', item);
      EXECUTE format('CREATE TRIGGER %I BEFORE TRUNCATE ON %I FOR EACH STATEMENT EXECUTE FUNCTION rota_append_only()',
                     item || '_append_only_truncate', item);
    END LOOP;
  END IF;
END
$do$;

-- Módulo 28 (ADR 0046): saúde bucal. Procedimentos, eventos do odontograma,
-- registro periodontal, periograma (e seus sítios) e sessões de endodontia são
-- itens da consulta (no rascunho, ou com adendo desta consulta: só os eventos
-- têm addendum_id) e nunca mudam; as etapas da prótese só crescem (a
-- re-cifra regrava só o motivo da etapa). O plano fecha uma vez, de `open`; o
-- item muda uma vez, de `planned`; a endodontia muda só em andamento; o pedido
-- de prótese anda impression → sent → received → installed, ou é cancelado
-- antes de instalado; instalado e cancelado nunca mudam. Sob rota.reencrypting,
-- plano e item regravam só cancel_reason. O perfil do CEO nunca some.
-- TRUNCATE recusado nas 13 tabelas.
-- Sítio do periograma: só enquanto a consulta do periograma é rascunho (a
-- finalização grava periograma e sítios antes de virar o status), como os
-- itens da consulta.
CREATE OR REPLACE FUNCTION rota_periodontal_site_guard() RETURNS trigger AS $fn$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM periodontal_charts pc JOIN consultations c ON c.id = pc.consultation_id
                 WHERE pc.id = NEW.periodontal_chart_id AND c.status = 'draft') THEN
    RAISE EXCEPTION 'periodontal_sites: sites of a finalized consultation never change';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION rota_dental_plan_guard() RETURNS trigger AS $fn$
DECLARE
  moving text[] := ARRAY['status', 'closed_in_consultation_id', 'closed_by_user_id', 'closed_at', 'cancel_reason', 'updated_at'];
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'dental_treatment_plans: DELETE refused';
  END IF;
  IF current_setting('rota.reencrypting', true) = 'on'
     AND (to_jsonb(NEW) - 'cancel_reason') = (to_jsonb(OLD) - 'cancel_reason') THEN
    RETURN NEW;
  END IF;
  IF (to_jsonb(NEW) - moving) IS DISTINCT FROM (to_jsonb(OLD) - moving) THEN
    RAISE EXCEPTION 'dental_treatment_plans: only status, closed_*, cancel_reason and updated_at change';
  END IF;
  IF OLD.status <> 'open' OR NEW.status = 'open' THEN
    RAISE EXCEPTION 'dental_treatment_plans: a plan is closed once, from open';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION rota_dental_plan_item_guard() RETURNS trigger AS $fn$
DECLARE
  moving text[] := ARRAY['status', 'done_in_consultation_id', 'cancelled_in_consultation_id', 'cancelled_in_addendum_id',
                         'cancel_reason', 'updated_at'];
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'dental_treatment_plan_items: DELETE refused';
  END IF;
  IF current_setting('rota.reencrypting', true) = 'on'
     AND (to_jsonb(NEW) - 'cancel_reason') = (to_jsonb(OLD) - 'cancel_reason') THEN
    RETURN NEW;
  END IF;
  IF (to_jsonb(NEW) - moving) IS DISTINCT FROM (to_jsonb(OLD) - moving) THEN
    RAISE EXCEPTION 'dental_treatment_plan_items: only status, done_in_consultation_id, cancelled_in_*, cancel_reason and updated_at change';
  END IF;
  IF OLD.status <> 'planned' OR NEW.status = 'planned' THEN
    RAISE EXCEPTION 'dental_treatment_plan_items: an item is changed once, from planned';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION rota_endodontic_treatment_guard() RETURNS trigger AS $fn$
DECLARE
  moving text[] := ARRAY['canals', 'status', 'completed_in_consultation_id', 'updated_at'];
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'endodontic_treatments: DELETE refused';
  END IF;
  IF OLD.status <> 'in_progress' THEN
    RAISE EXCEPTION 'endodontic_treatments: a completed treatment never changes';
  END IF;
  IF (to_jsonb(NEW) - moving) IS DISTINCT FROM (to_jsonb(OLD) - moving) THEN
    RAISE EXCEPTION 'endodontic_treatments: only canals, status, completed_in_consultation_id and updated_at change';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION rota_dental_prosthesis_order_guard() RETURNS trigger AS $fn$
DECLARE
  moving text[] := ARRAY['stage', 'installed_in_consultation_id', 'updated_at'];
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'dental_prosthesis_orders: DELETE refused';
  END IF;
  IF OLD.stage IN ('installed', 'cancelled') THEN
    RAISE EXCEPTION 'dental_prosthesis_orders: an installed or cancelled order never changes';
  END IF;
  IF (to_jsonb(NEW) - moving) IS DISTINCT FROM (to_jsonb(OLD) - moving) THEN
    RAISE EXCEPTION 'dental_prosthesis_orders: only stage, installed_in_consultation_id and updated_at change';
  END IF;
  IF NOT ((OLD.stage = 'impression' AND NEW.stage IN ('sent', 'cancelled'))
          OR (OLD.stage = 'sent' AND NEW.stage IN ('received', 'cancelled'))
          OR (OLD.stage = 'received' AND NEW.stage IN ('installed', 'cancelled'))) THEN
    RAISE EXCEPTION 'dental_prosthesis_orders: invalid stage transition';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

DO $do$
DECLARE
  item text;
BEGIN
  IF to_regclass('public.dental_chart_events') IS NOT NULL THEN
    FOREACH item IN ARRAY ARRAY['dental_procedures', 'dental_chart_events', 'periodontal_screenings', 'periodontal_charts',
                                'endodontic_sessions'] LOOP
      EXECUTE format('DROP TRIGGER IF EXISTS %I ON %I', item || '_items_guard', item);
      EXECUTE format('CREATE TRIGGER %I BEFORE INSERT ON %I FOR EACH ROW EXECUTE FUNCTION rota_consultation_item_guard()',
                     item || '_items_guard', item);
    END LOOP;
    FOREACH item IN ARRAY ARRAY['dental_procedures', 'dental_chart_events', 'periodontal_screenings', 'periodontal_charts',
                                'periodontal_sites', 'endodontic_sessions'] LOOP
      EXECUTE format('DROP TRIGGER IF EXISTS %I ON %I', item || '_append_only', item);
      EXECUTE format('CREATE TRIGGER %I BEFORE UPDATE OR DELETE ON %I FOR EACH ROW EXECUTE FUNCTION rota_append_only()',
                     item || '_append_only', item);
    END LOOP;
    EXECUTE 'DROP TRIGGER IF EXISTS periodontal_sites_items_guard ON periodontal_sites';
    EXECUTE 'CREATE TRIGGER periodontal_sites_items_guard BEFORE INSERT ON periodontal_sites
      FOR EACH ROW EXECUTE FUNCTION rota_periodontal_site_guard()';
    EXECUTE 'DROP TRIGGER IF EXISTS dental_prosthesis_stages_reencryption_only ON dental_prosthesis_stages';
    EXECUTE 'CREATE TRIGGER dental_prosthesis_stages_reencryption_only BEFORE UPDATE OR DELETE ON dental_prosthesis_stages
      FOR EACH ROW EXECUTE FUNCTION rota_reencryption_only(''reason'')';
    EXECUTE 'DROP TRIGGER IF EXISTS dental_treatment_plans_guard ON dental_treatment_plans';
    EXECUTE 'CREATE TRIGGER dental_treatment_plans_guard BEFORE UPDATE OR DELETE ON dental_treatment_plans
      FOR EACH ROW EXECUTE FUNCTION rota_dental_plan_guard()';
    EXECUTE 'DROP TRIGGER IF EXISTS dental_treatment_plan_items_guard ON dental_treatment_plan_items';
    EXECUTE 'CREATE TRIGGER dental_treatment_plan_items_guard BEFORE UPDATE OR DELETE ON dental_treatment_plan_items
      FOR EACH ROW EXECUTE FUNCTION rota_dental_plan_item_guard()';
    EXECUTE 'DROP TRIGGER IF EXISTS endodontic_treatments_guard ON endodontic_treatments';
    EXECUTE 'CREATE TRIGGER endodontic_treatments_guard BEFORE UPDATE OR DELETE ON endodontic_treatments
      FOR EACH ROW EXECUTE FUNCTION rota_endodontic_treatment_guard()';
    EXECUTE 'DROP TRIGGER IF EXISTS dental_prosthesis_orders_guard ON dental_prosthesis_orders';
    EXECUTE 'CREATE TRIGGER dental_prosthesis_orders_guard BEFORE UPDATE OR DELETE ON dental_prosthesis_orders
      FOR EACH ROW EXECUTE FUNCTION rota_dental_prosthesis_order_guard()';
    EXECUTE 'DROP TRIGGER IF EXISTS ceo_profiles_no_delete ON ceo_profiles';
    EXECUTE 'CREATE TRIGGER ceo_profiles_no_delete BEFORE DELETE ON ceo_profiles
      FOR EACH ROW EXECUTE FUNCTION rota_no_delete()';
    FOREACH item IN ARRAY ARRAY['ceo_profiles', 'dental_auxiliary_procedures', 'dental_procedures', 'dental_chart_events',
                                'dental_treatment_plans', 'dental_treatment_plan_items', 'periodontal_screenings', 'periodontal_charts',
                                'periodontal_sites', 'endodontic_treatments', 'endodontic_sessions', 'dental_prosthesis_orders',
                                'dental_prosthesis_stages'] LOOP
      EXECUTE format('DROP TRIGGER IF EXISTS %I ON %I', item || '_append_only_truncate', item);
      EXECUTE format('CREATE TRIGGER %I BEFORE TRUNCATE ON %I FOR EACH STATEMENT EXECUTE FUNCTION rota_append_only()',
                     item || '_append_only_truncate', item);
    END LOOP;
  END IF;
END
$do$;

-- Módulo 29 (ADR 0047): sala de vacina. A dose (immunizations) nunca muda:
-- só o cancelamento (cancelled_at, cancelled_by_user_id, cancel_reason), uma
-- vez; sob rota.reencrypting regrava só as cifradas (lote, fabricante e local
-- da transcrição, justificativa e motivo do cancelamento). O frasco só fecha,
-- uma vez (descarte ou vencimento); sob rota.reencrypting regrava só o motivo.
-- A excursão só é decidida, uma vez; o bloqueio de lote congela ao ser
-- liberado (guarda própria). Leitura de temperatura e conferência da
-- caderneta: só acréscimo. O vínculo da sala só é revogado, uma vez. Sala,
-- equipamento, fila RNDS, bloqueio de lote e parâmetros nunca somem. A
-- situação materializada (vaccination_statuses) é cópia recalculável: DELETE
-- e INSERT por paciente, sem guarda de linha. TRUNCATE recusado nas 12 tabelas.
CREATE OR REPLACE FUNCTION rota_immunization_guard() RETURNS trigger AS $fn$
DECLARE
  moving text[] := ARRAY['cancelled_at', 'cancelled_by_user_id', 'cancel_reason'];
  encrypted text[] := ARRAY['lot_number_text', 'manufacturer_text', 'place_text', 'override_reason', 'cancel_reason'];
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'immunizations: DELETE refused';
  END IF;
  IF current_setting('rota.reencrypting', true) = 'on' AND (to_jsonb(NEW) - encrypted) = (to_jsonb(OLD) - encrypted) THEN
    RETURN NEW;
  END IF;
  IF (to_jsonb(NEW) - moving) IS DISTINCT FROM (to_jsonb(OLD) - moving) THEN
    RAISE EXCEPTION 'immunizations: only cancelled_at, cancelled_by_user_id and cancel_reason change';
  END IF;
  IF OLD.cancelled_at IS NOT NULL OR NEW.cancelled_at IS NULL THEN
    RAISE EXCEPTION 'immunizations: a dose is cancelled once';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION rota_vial_opening_guard() RETURNS trigger AS $fn$
DECLARE
  moving text[] := ARRAY['closed_at', 'closed_by_user_id', 'close_reason', 'technical_loss_doses'];
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'vial_openings: DELETE refused';
  END IF;
  IF current_setting('rota.reencrypting', true) = 'on'
     AND (to_jsonb(NEW) - 'close_reason') = (to_jsonb(OLD) - 'close_reason') THEN
    RETURN NEW;
  END IF;
  IF (to_jsonb(NEW) - moving) IS DISTINCT FROM (to_jsonb(OLD) - moving) THEN
    RAISE EXCEPTION 'vial_openings: only closed_at, closed_by_user_id, close_reason and technical_loss_doses change';
  END IF;
  IF OLD.closed_at IS NOT NULL OR NEW.closed_at IS NULL THEN
    RAISE EXCEPTION 'vial_openings: a vial is closed once';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION rota_cold_chain_excursion_guard() RETURNS trigger AS $fn$
DECLARE
  moving text[] := ARRAY['decided_at', 'decided_by_user_id'];
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'cold_chain_excursions: DELETE refused';
  END IF;
  IF (to_jsonb(NEW) - moving) IS DISTINCT FROM (to_jsonb(OLD) - moving) THEN
    RAISE EXCEPTION 'cold_chain_excursions: only decided_at and decided_by_user_id change';
  END IF;
  IF OLD.decided_at IS NOT NULL OR NEW.decided_at IS NULL THEN
    RAISE EXCEPTION 'cold_chain_excursions: an excursion is decided once';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

-- Bloqueio de lote pela excursão (Task 14, fix round 1): registro da conduta.
-- Local, lote e excursão nunca mudam. Enquanto aberto, só mudam as colunas da
-- conduta (released_at, decision, decided_by_user_id, decision_reason) e o
-- ajuste ligado (stock_adjustment_id): o descarte recusado é refeito (V24).
-- Liberado (released_at preenchido), a linha congela: a liberação é gravada
-- uma vez. Sob rota.reencrypting regrava só o motivo cifrado.
CREATE OR REPLACE FUNCTION rota_stock_lot_block_guard() RETURNS trigger AS $fn$
DECLARE
  moving text[] := ARRAY['released_at', 'decision', 'decided_by_user_id', 'decision_reason', 'stock_adjustment_id'];
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'stock_lot_blocks: DELETE refused';
  END IF;
  IF current_setting('rota.reencrypting', true) = 'on'
     AND (to_jsonb(NEW) - 'decision_reason') = (to_jsonb(OLD) - 'decision_reason') THEN
    RETURN NEW;
  END IF;
  IF (to_jsonb(NEW) - moving) IS DISTINCT FROM (to_jsonb(OLD) - moving) THEN
    RAISE EXCEPTION 'stock_lot_blocks: only the decision columns and stock_adjustment_id change';
  END IF;
  IF OLD.released_at IS NOT NULL THEN
    RAISE EXCEPTION 'stock_lot_blocks: a released block never changes';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION rota_vaccine_room_staff_guard() RETURNS trigger AS $fn$
DECLARE
  moving text[] := ARRAY['revoked_at', 'revoked_by_user_id'];
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'vaccine_room_staff: DELETE refused';
  END IF;
  IF (to_jsonb(NEW) - moving) IS DISTINCT FROM (to_jsonb(OLD) - moving) THEN
    RAISE EXCEPTION 'vaccine_room_staff: only revoked_at and revoked_by_user_id change';
  END IF;
  IF OLD.revoked_at IS NOT NULL OR NEW.revoked_at IS NULL THEN
    RAISE EXCEPTION 'vaccine_room_staff: a link is revoked once';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

DO $do$
DECLARE
  item text;
BEGIN
  IF to_regclass('public.immunizations') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS immunizations_guard ON immunizations';
    EXECUTE 'CREATE TRIGGER immunizations_guard BEFORE UPDATE OR DELETE ON immunizations
      FOR EACH ROW EXECUTE FUNCTION rota_immunization_guard()';
    EXECUTE 'DROP TRIGGER IF EXISTS vial_openings_guard ON vial_openings';
    EXECUTE 'CREATE TRIGGER vial_openings_guard BEFORE UPDATE OR DELETE ON vial_openings
      FOR EACH ROW EXECUTE FUNCTION rota_vial_opening_guard()';
    EXECUTE 'DROP TRIGGER IF EXISTS cold_chain_excursions_guard ON cold_chain_excursions';
    EXECUTE 'CREATE TRIGGER cold_chain_excursions_guard BEFORE UPDATE OR DELETE ON cold_chain_excursions
      FOR EACH ROW EXECUTE FUNCTION rota_cold_chain_excursion_guard()';
    EXECUTE 'DROP TRIGGER IF EXISTS stock_lot_blocks_no_delete ON stock_lot_blocks';
    EXECUTE 'DROP TRIGGER IF EXISTS stock_lot_blocks_guard ON stock_lot_blocks';
    EXECUTE 'CREATE TRIGGER stock_lot_blocks_guard BEFORE UPDATE OR DELETE ON stock_lot_blocks
      FOR EACH ROW EXECUTE FUNCTION rota_stock_lot_block_guard()';
    EXECUTE 'DROP TRIGGER IF EXISTS vaccine_room_staff_guard ON vaccine_room_staff';
    EXECUTE 'CREATE TRIGGER vaccine_room_staff_guard BEFORE UPDATE OR DELETE ON vaccine_room_staff
      FOR EACH ROW EXECUTE FUNCTION rota_vaccine_room_staff_guard()';
    FOREACH item IN ARRAY ARRAY['cold_chain_readings', 'vaccination_record_checks'] LOOP
      EXECUTE format('DROP TRIGGER IF EXISTS %I ON %I', item || '_append_only', item);
      EXECUTE format('CREATE TRIGGER %I BEFORE UPDATE OR DELETE ON %I FOR EACH ROW EXECUTE FUNCTION rota_append_only()',
                     item || '_append_only', item);
    END LOOP;
    FOREACH item IN ARRAY ARRAY['vaccine_rooms', 'cold_chain_equipments', 'rnds_outbox', 'vaccination_settings'] LOOP
      EXECUTE format('DROP TRIGGER IF EXISTS %I ON %I', item || '_no_delete', item);
      EXECUTE format('CREATE TRIGGER %I BEFORE DELETE ON %I FOR EACH ROW EXECUTE FUNCTION rota_no_delete()',
                     item || '_no_delete', item);
    END LOOP;
    FOREACH item IN ARRAY ARRAY['vaccination_settings', 'vaccine_rooms', 'vaccine_room_staff', 'immunizations', 'rnds_outbox',
                                'vial_openings', 'stock_lot_blocks', 'cold_chain_equipments', 'cold_chain_readings',
                                'cold_chain_excursions', 'vaccination_record_checks', 'vaccination_statuses'] LOOP
      EXECUTE format('DROP TRIGGER IF EXISTS %I ON %I', item || '_append_only_truncate', item);
      EXECUTE format('CREATE TRIGGER %I BEFORE TRUNCATE ON %I FOR EACH STATEMENT EXECUTE FUNCTION rota_append_only()',
                     item || '_append_only_truncate', item);
    END LOOP;
  END IF;
END
$do$;

-- Módulo 30 (ADR 0048): transporte sanitário e TFD. O passageiro nunca some
-- nem troca de viagem, paciente, origem ou referência; a retirada é gravada
-- uma vez; a presença (attendance/companion_attendance) só muda com a viagem
-- in_progress ou sob rota.transport_correction (Transport::CorrectAttendance,
-- pelo TransportTripPassenger.with_attendance_correction) — antes da saída, só
-- o acompanhante entra (NULL → pending) ou sai (pending → NULL); a
-- anonimização (LGPD) é gravada uma vez e, na mesma escrita, as colunas
-- cifradas só vão a NULL; anonimizado, congela. Sob rota.reencrypting
-- regrava só as cifradas. Parada com passageiro não sai. O aviso ao cidadão só
-- é lido, uma vez (a exclusão do par o apaga). Diário de bordo, correção de
-- presença (o motivo regravado uma vez na exclusão LGPD), andamento, ajuda de custo, pagamento e prestação de contas do TFD:
-- só acréscimo (as cifradas pela re-cifra). Frota, destino, viagem, série,
-- processo, trecho e parâmetros nunca somem. TRUNCATE recusado nas 18 tabelas.
CREATE OR REPLACE FUNCTION rota_transport_trip_passenger_guard() RETURNS trigger AS $fn$
DECLARE
  encrypted text[] := ARRAY['provider_name', 'address', 'companion_name', 'companion_document', 'companion_reason',
                            'exception_note', 'remove_reason'];
  item text;
  trip_status text;
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'transport_trip_passengers: DELETE refused';
  END IF;
  IF current_setting('rota.reencrypting', true) = 'on' AND (to_jsonb(NEW) - encrypted) = (to_jsonb(OLD) - encrypted) THEN
    RETURN NEW;
  END IF;
  IF OLD.anonymized_at IS NOT NULL THEN
    RAISE EXCEPTION 'transport_trip_passengers: an anonymized passenger never changes';
  END IF;
  IF ROW(NEW.transport_trip_id, NEW.patient_id, NEW.origin, NEW.regulation_request_id, NEW.appointment_id, NEW.tfd_case_id,
         NEW.transport_series_id)
     IS DISTINCT FROM ROW(OLD.transport_trip_id, OLD.patient_id, OLD.origin, OLD.regulation_request_id, OLD.appointment_id,
                          OLD.tfd_case_id, OLD.transport_series_id) THEN
    RAISE EXCEPTION 'transport_trip_passengers: trip, patient, origin and references never change';
  END IF;
  IF NEW.anonymized_at IS NOT NULL THEN
    FOREACH item IN ARRAY encrypted LOOP
      IF to_jsonb(NEW) -> item <> 'null'::jsonb AND (to_jsonb(NEW) -> item) IS DISTINCT FROM (to_jsonb(OLD) -> item) THEN
        RAISE EXCEPTION 'transport_trip_passengers: on anonymization the encrypted columns only go to NULL';
      END IF;
    END LOOP;
    IF (to_jsonb(NEW) - encrypted - 'anonymized_at' - 'updated_at') IS DISTINCT FROM (to_jsonb(OLD) - encrypted - 'anonymized_at' - 'updated_at') THEN
      RAISE EXCEPTION 'transport_trip_passengers: anonymization only clears the encrypted columns';
    END IF;
    RETURN NEW;
  END IF;
  IF OLD.removed_at IS NOT NULL AND NEW.removed_at IS DISTINCT FROM OLD.removed_at THEN
    RAISE EXCEPTION 'transport_trip_passengers: a passenger is removed once';
  END IF;
  IF NEW.attendance IS DISTINCT FROM OLD.attendance OR NEW.companion_attendance IS DISTINCT FROM OLD.companion_attendance THEN
    IF current_setting('rota.transport_correction', true) = 'on' THEN
      RETURN NEW;
    END IF;
    SELECT status INTO trip_status FROM transport_trips WHERE id = NEW.transport_trip_id;
    IF trip_status = 'in_progress' THEN
      RETURN NEW;
    END IF;
    IF trip_status IN ('planned', 'confirmed') AND NEW.attendance = OLD.attendance
       AND ((OLD.companion_attendance IS NULL AND NEW.companion_attendance = 'pending')
            OR (OLD.companion_attendance = 'pending' AND NEW.companion_attendance IS NULL)) THEN
      RETURN NEW;
    END IF;
    RAISE EXCEPTION 'transport_trip_passengers: attendance is frozen';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

-- Correção de presença: só acréscimo; a re-cifra regrava só o motivo; e, na
-- exclusão LGPD (Transport::Anonymize, sob rota.transport_erasure =
-- 'on' pelo TransportAttendanceCorrection.with_erasure), o motivo é
-- regravado UMA vez com o texto fixo — só enquanto o passageiro ainda não
-- foi anonimizado (a anonimização vem logo depois, na mesma transação).
CREATE OR REPLACE FUNCTION rota_transport_attendance_correction_guard() RETURNS trigger AS $fn$
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'transport_attendance_corrections is append-only: DELETE refused';
  END IF;
  IF (to_jsonb(NEW) - 'reason') = (to_jsonb(OLD) - 'reason') THEN
    IF current_setting('rota.reencrypting', true) = 'on' THEN
      RETURN NEW;
    END IF;
    IF current_setting('rota.transport_erasure', true) = 'on'
       AND EXISTS (SELECT 1 FROM transport_trip_passengers
                   WHERE id = NEW.transport_trip_passenger_id AND anonymized_at IS NULL) THEN
      RETURN NEW;
    END IF;
  END IF;
  RAISE EXCEPTION 'transport_attendance_corrections is append-only: UPDATE refused';
END;
$fn$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION rota_transport_trip_stop_guard() RETURNS trigger AS $fn$
BEGIN
  IF EXISTS (SELECT 1 FROM transport_trip_passengers WHERE transport_trip_stop_id = OLD.id) THEN
    RAISE EXCEPTION 'transport_trip_stops: stop in use, DELETE refused';
  END IF;
  RETURN OLD;
END;
$fn$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION rota_transport_trip_notice_guard() RETURNS trigger AS $fn$
BEGIN
  IF (to_jsonb(NEW) - 'read_at') IS DISTINCT FROM (to_jsonb(OLD) - 'read_at') THEN
    RAISE EXCEPTION 'transport_trip_notices: only read_at changes';
  END IF;
  IF OLD.read_at IS NOT NULL OR NEW.read_at IS NULL THEN
    RAISE EXCEPTION 'transport_trip_notices: a notice is read once';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

-- Trecho do TFD: `done_at` uma vez; anular (voided_at + void_reason) só o
-- trecho aberto, uma vez, sem mexer em mais nada; o anulado nunca muda.
CREATE OR REPLACE FUNCTION rota_tfd_leg_guard() RETURNS trigger AS $fn$
BEGIN
  IF OLD.voided_at IS NOT NULL THEN
    RAISE EXCEPTION 'tfd_legs: a voided leg never changes';
  END IF;
  IF OLD.done_at IS NOT NULL AND NEW.done_at IS DISTINCT FROM OLD.done_at THEN
    RAISE EXCEPTION 'tfd_legs: a leg is done once';
  END IF;
  IF NEW.voided_at IS NOT NULL OR NEW.void_reason IS NOT NULL THEN
    IF OLD.done_at IS NOT NULL THEN
      RAISE EXCEPTION 'tfd_legs: a done leg is never voided';
    END IF;
    IF (to_jsonb(NEW) - 'voided_at' - 'void_reason' - 'updated_at') IS DISTINCT FROM (to_jsonb(OLD) - 'voided_at' - 'void_reason' - 'updated_at') THEN
      RAISE EXCEPTION 'tfd_legs: voiding only sets voided_at and void_reason';
    END IF;
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

DO $do$
DECLARE
  item text;
BEGIN
  IF to_regclass('public.transport_trips') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS tfd_legs_guard ON tfd_legs';
    EXECUTE 'CREATE TRIGGER tfd_legs_guard BEFORE UPDATE ON tfd_legs FOR EACH ROW EXECUTE FUNCTION rota_tfd_leg_guard()';
    EXECUTE 'DROP TRIGGER IF EXISTS transport_trip_passengers_guard ON transport_trip_passengers';
    EXECUTE 'CREATE TRIGGER transport_trip_passengers_guard BEFORE UPDATE OR DELETE ON transport_trip_passengers
      FOR EACH ROW EXECUTE FUNCTION rota_transport_trip_passenger_guard()';
    EXECUTE 'DROP TRIGGER IF EXISTS transport_trip_stops_guard ON transport_trip_stops';
    EXECUTE 'CREATE TRIGGER transport_trip_stops_guard BEFORE DELETE ON transport_trip_stops
      FOR EACH ROW EXECUTE FUNCTION rota_transport_trip_stop_guard()';
    EXECUTE 'DROP TRIGGER IF EXISTS transport_trip_notices_guard ON transport_trip_notices';
    EXECUTE 'CREATE TRIGGER transport_trip_notices_guard BEFORE UPDATE ON transport_trip_notices
      FOR EACH ROW EXECUTE FUNCTION rota_transport_trip_notice_guard()';
    EXECUTE 'DROP TRIGGER IF EXISTS transport_attendance_corrections_reencryption_only ON transport_attendance_corrections';
    EXECUTE 'CREATE TRIGGER transport_attendance_corrections_reencryption_only BEFORE UPDATE OR DELETE ON transport_attendance_corrections
      FOR EACH ROW EXECUTE FUNCTION rota_transport_attendance_correction_guard()';
    EXECUTE 'DROP TRIGGER IF EXISTS tfd_case_events_reencryption_only ON tfd_case_events';
    EXECUTE 'CREATE TRIGGER tfd_case_events_reencryption_only BEFORE UPDATE OR DELETE ON tfd_case_events
      FOR EACH ROW EXECUTE FUNCTION rota_reencryption_only(''reason'')';
    EXECUTE 'DROP TRIGGER IF EXISTS tfd_accountability_reencryption_only ON tfd_accountability';
    EXECUTE 'CREATE TRIGGER tfd_accountability_reencryption_only BEFORE UPDATE OR DELETE ON tfd_accountability
      FOR EACH ROW EXECUTE FUNCTION rota_reencryption_only(''filename'')';
    FOREACH item IN ARRAY ARRAY['transport_trip_logs', 'tfd_allowances', 'tfd_payments'] LOOP
      EXECUTE format('DROP TRIGGER IF EXISTS %I ON %I', item || '_append_only', item);
      EXECUTE format('CREATE TRIGGER %I BEFORE UPDATE OR DELETE ON %I FOR EACH ROW EXECUTE FUNCTION rota_append_only()',
                     item || '_append_only', item);
    END LOOP;
    FOREACH item IN ARRAY ARRAY['transport_settings', 'transport_vehicles', 'transport_drivers', 'transport_destinations',
                                'transport_series', 'transport_trips', 'tfd_cases', 'tfd_legs'] LOOP
      EXECUTE format('DROP TRIGGER IF EXISTS %I ON %I', item || '_no_delete', item);
      EXECUTE format('CREATE TRIGGER %I BEFORE DELETE ON %I FOR EACH ROW EXECUTE FUNCTION rota_no_delete()',
                     item || '_no_delete', item);
    END LOOP;
    FOREACH item IN ARRAY ARRAY['transport_settings', 'transport_vehicles', 'transport_drivers', 'transport_destinations',
                                'transport_series', 'transport_trips', 'transport_trip_stops', 'transport_trip_passengers',
                                'transport_trip_logs', 'transport_attendance_corrections', 'transport_pending_items',
                                'transport_trip_notices', 'tfd_cases', 'tfd_case_events', 'tfd_legs', 'tfd_allowances',
                                'tfd_payments', 'tfd_accountability'] LOOP
      EXECUTE format('DROP TRIGGER IF EXISTS %I ON %I', item || '_append_only_truncate', item);
      EXECUTE format('CREATE TRIGGER %I BEFORE TRUNCATE ON %I FOR EACH STATEMENT EXECUTE FUNCTION rota_append_only()',
                     item || '_append_only_truncate', item);
    END LOOP;
  END IF;
END
$do$;

-- Módulo 31 (ADR 0049): atenção psicossocial (CAPS). A ação nunca muda: só o
-- cancelamento (cancelled_at, cancelled_by_user_id, cancel_reason), uma vez;
-- e nunca nasce num mês com fechamento ativo do CAPS (o mês é o local, gravado
-- pelo Ruby). Participante, versão do PTS, aviso de revisão, matriciamento,
-- caso compartilhado e remessa: só acréscimo (as cifradas pela re-cifra). A
-- RAAS do mês nunca troca de matrícula, mês ou CAPS e, exportada, congela
-- (salvo a re-cifra da foto). A permanência aberta só recebe o fechamento (e a
-- reavaliação, uma vez); fechada, congela (salvo a re-cifra dos motivos). O
-- fechamento do mês só é reaberto, uma vez. Encaminhamento, acolhimento,
-- matrícula, leito, grupo e parâmetros nunca somem. TRUNCATE recusado nas 16
-- tabelas. Sob rota.reencrypting, só as cifradas são regravadas.
-- Encaminhamento e acolhimento (LGPD, ADR 0026; contrato §14, P17), no padrão
-- do passageiro do transporte: referências nunca mudam; a exclusão do cadastro
-- os anonimiza uma vez — na mesma UPDATE, anonymized_at gravado e a cifrada
-- (reason, notes) a NULL, nada mais além de updated_at; fora disso a cifrada
-- nunca muda; anonimizado, congela. Do encaminhamento só muda, além disso, o
-- recebimento (pending → received, com received_at); o acolhimento não muda.
-- Sob rota.reencrypting, só a cifrada é regravada.
CREATE OR REPLACE FUNCTION rota_psychosocial_referral_guard() RETURNS trigger AS $fn$
DECLARE
  encrypted text[] := ARRAY['reason'];
BEGIN
  IF current_setting('rota.reencrypting', true) = 'on' AND (to_jsonb(NEW) - encrypted) = (to_jsonb(OLD) - encrypted) THEN
    RETURN NEW;
  END IF;
  IF OLD.anonymized_at IS NOT NULL THEN
    RAISE EXCEPTION 'psychosocial_referrals: an anonymized row never changes';
  END IF;
  IF NEW.anonymized_at IS NOT NULL THEN
    IF NEW.reason IS NOT NULL THEN
      RAISE EXCEPTION 'psychosocial_referrals: anonymization clears the encrypted columns';
    END IF;
    IF (to_jsonb(NEW) - encrypted - 'anonymized_at' - 'updated_at')
       IS DISTINCT FROM (to_jsonb(OLD) - encrypted - 'anonymized_at' - 'updated_at') THEN
      RAISE EXCEPTION 'psychosocial_referrals: anonymization only clears the encrypted columns';
    END IF;
    RETURN NEW;
  END IF;
  IF NEW.reason IS DISTINCT FROM OLD.reason THEN
    RAISE EXCEPTION 'psychosocial_referrals: the encrypted columns only go to NULL with the anonymization';
  END IF;
  IF (to_jsonb(NEW) - 'status' - 'received_at' - 'updated_at') IS DISTINCT FROM (to_jsonb(OLD) - 'status' - 'received_at' - 'updated_at') THEN
    RAISE EXCEPTION 'psychosocial_referrals: only the reception changes';
  END IF;
  IF ROW(NEW.status, NEW.received_at) IS DISTINCT FROM ROW(OLD.status, OLD.received_at)
     AND NOT (OLD.status = 'pending' AND NEW.status = 'received' AND NEW.received_at IS NOT NULL) THEN
    RAISE EXCEPTION 'psychosocial_referrals: only pending → received with received_at';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION rota_psychosocial_reception_guard() RETURNS trigger AS $fn$
DECLARE
  encrypted text[] := ARRAY['notes'];
BEGIN
  IF current_setting('rota.reencrypting', true) = 'on' AND (to_jsonb(NEW) - encrypted) = (to_jsonb(OLD) - encrypted) THEN
    RETURN NEW;
  END IF;
  IF OLD.anonymized_at IS NOT NULL THEN
    RAISE EXCEPTION 'psychosocial_receptions: an anonymized row never changes';
  END IF;
  IF NEW.anonymized_at IS NOT NULL THEN
    IF NEW.notes IS NOT NULL THEN
      RAISE EXCEPTION 'psychosocial_receptions: anonymization clears the encrypted columns';
    END IF;
    IF (to_jsonb(NEW) - encrypted - 'anonymized_at') IS DISTINCT FROM (to_jsonb(OLD) - encrypted - 'anonymized_at') THEN
      RAISE EXCEPTION 'psychosocial_receptions: anonymization only clears the encrypted columns';
    END IF;
    RETURN NEW;
  END IF;
  IF NEW.notes IS DISTINCT FROM OLD.notes THEN
    RAISE EXCEPTION 'psychosocial_receptions: the encrypted columns only go to NULL with the anonymization';
  END IF;
  RAISE EXCEPTION 'psychosocial_receptions: only the anonymization changes';
END;
$fn$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION rota_psychosocial_action_guard() RETURNS trigger AS $fn$
DECLARE
  moving text[] := ARRAY['cancelled_at', 'cancelled_by_user_id', 'cancel_reason'];
  encrypted text[] := ARRAY['notes', 'cancel_reason'];
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'psychosocial_actions: DELETE refused';
  END IF;
  IF TG_OP = 'INSERT' THEN
    IF EXISTS (SELECT 1 FROM psychosocial_month_closures c
               WHERE c.health_unit_id = NEW.health_unit_id AND c.month = NEW.month AND c.reopened_at IS NULL) THEN
      RAISE EXCEPTION 'psychosocial_actions: month closed';
    END IF;
    RETURN NEW;
  END IF;
  IF current_setting('rota.reencrypting', true) = 'on' AND (to_jsonb(NEW) - encrypted) = (to_jsonb(OLD) - encrypted) THEN
    RETURN NEW;
  END IF;
  IF (to_jsonb(NEW) - moving) IS DISTINCT FROM (to_jsonb(OLD) - moving) THEN
    RAISE EXCEPTION 'psychosocial_actions: only the cancellation changes';
  END IF;
  IF OLD.cancelled_at IS NOT NULL OR NEW.cancelled_at IS NULL THEN
    RAISE EXCEPTION 'psychosocial_actions: an action is cancelled once';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION rota_psychosocial_monthly_record_guard() RETURNS trigger AS $fn$
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'psychosocial_monthly_records: DELETE refused';
  END IF;
  IF OLD.status = 'exported' THEN
    IF current_setting('rota.reencrypting', true) = 'on' AND (to_jsonb(NEW) - 'snapshot') = (to_jsonb(OLD) - 'snapshot') THEN
      RETURN NEW;
    END IF;
    RAISE EXCEPTION 'psychosocial_monthly_records: an exported record never changes';
  END IF;
  IF NEW.psychosocial_enrollment_id IS DISTINCT FROM OLD.psychosocial_enrollment_id
     OR NEW.month IS DISTINCT FROM OLD.month
     OR NEW.health_unit_id IS DISTINCT FROM OLD.health_unit_id THEN
    RAISE EXCEPTION 'psychosocial_monthly_records: enrollment, month and unit never change';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION rota_psychosocial_night_stay_guard() RETURNS trigger AS $fn$
DECLARE
  moving text[] := ARRAY['ended_at', 'end_reason', 'closed_by_user_id', 'reassessment_reason', 'reassessed_by_user_id', 'updated_at'];
  encrypted text[] := ARRAY['end_reason', 'reassessment_reason'];
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'psychosocial_night_stays: DELETE refused';
  END IF;
  IF current_setting('rota.reencrypting', true) = 'on' AND (to_jsonb(NEW) - encrypted) = (to_jsonb(OLD) - encrypted) THEN
    RETURN NEW;
  END IF;
  IF OLD.ended_at IS NOT NULL THEN
    RAISE EXCEPTION 'psychosocial_night_stays: a closed stay never changes';
  END IF;
  IF (to_jsonb(NEW) - moving) IS DISTINCT FROM (to_jsonb(OLD) - moving) OR NEW.ended_at IS NULL THEN
    RAISE EXCEPTION 'psychosocial_night_stays: an open stay only receives the closing';
  END IF;
  IF OLD.reassessment_reason IS NOT NULL
     AND (NEW.reassessment_reason IS DISTINCT FROM OLD.reassessment_reason
          OR NEW.reassessed_by_user_id IS DISTINCT FROM OLD.reassessed_by_user_id) THEN
    RAISE EXCEPTION 'psychosocial_night_stays: a stay is reassessed once';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION rota_psychosocial_month_closure_guard() RETURNS trigger AS $fn$
DECLARE
  moving text[] := ARRAY['reopened_at', 'reopened_by_user_id', 'reopen_reason'];
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'psychosocial_month_closures: DELETE refused';
  END IF;
  IF current_setting('rota.reencrypting', true) = 'on'
     AND (to_jsonb(NEW) - 'reopen_reason') = (to_jsonb(OLD) - 'reopen_reason') THEN
    RETURN NEW;
  END IF;
  IF (to_jsonb(NEW) - moving) IS DISTINCT FROM (to_jsonb(OLD) - moving) THEN
    RAISE EXCEPTION 'psychosocial_month_closures: only the reopening changes';
  END IF;
  IF OLD.reopened_at IS NOT NULL OR NEW.reopened_at IS NULL THEN
    RAISE EXCEPTION 'psychosocial_month_closures: a month is reopened once';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

DO $do$
DECLARE
  item text;
BEGIN
  IF to_regclass('public.psychosocial_actions') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS psychosocial_actions_guard ON psychosocial_actions';
    EXECUTE 'CREATE TRIGGER psychosocial_actions_guard BEFORE INSERT OR UPDATE OR DELETE ON psychosocial_actions
      FOR EACH ROW EXECUTE FUNCTION rota_psychosocial_action_guard()';
    EXECUTE 'DROP TRIGGER IF EXISTS psychosocial_monthly_records_guard ON psychosocial_monthly_records';
    EXECUTE 'CREATE TRIGGER psychosocial_monthly_records_guard BEFORE UPDATE OR DELETE ON psychosocial_monthly_records
      FOR EACH ROW EXECUTE FUNCTION rota_psychosocial_monthly_record_guard()';
    EXECUTE 'DROP TRIGGER IF EXISTS psychosocial_night_stays_guard ON psychosocial_night_stays';
    EXECUTE 'CREATE TRIGGER psychosocial_night_stays_guard BEFORE UPDATE OR DELETE ON psychosocial_night_stays
      FOR EACH ROW EXECUTE FUNCTION rota_psychosocial_night_stay_guard()';
    EXECUTE 'DROP TRIGGER IF EXISTS psychosocial_month_closures_guard ON psychosocial_month_closures';
    EXECUTE 'CREATE TRIGGER psychosocial_month_closures_guard BEFORE UPDATE OR DELETE ON psychosocial_month_closures
      FOR EACH ROW EXECUTE FUNCTION rota_psychosocial_month_closure_guard()';
    EXECUTE 'DROP TRIGGER IF EXISTS psychosocial_care_plan_alerts_append_only ON psychosocial_care_plan_alerts';
    EXECUTE 'CREATE TRIGGER psychosocial_care_plan_alerts_append_only BEFORE UPDATE OR DELETE ON psychosocial_care_plan_alerts
      FOR EACH ROW EXECUTE FUNCTION rota_append_only()';
    EXECUTE 'DROP TRIGGER IF EXISTS psychosocial_action_participants_reencryption_only ON psychosocial_action_participants';
    EXECUTE 'CREATE TRIGGER psychosocial_action_participants_reencryption_only BEFORE UPDATE OR DELETE ON psychosocial_action_participants
      FOR EACH ROW EXECUTE FUNCTION rota_reencryption_only(''family_name'')';
    EXECUTE 'DROP TRIGGER IF EXISTS psychosocial_care_plans_reencryption_only ON psychosocial_care_plans';
    EXECUTE 'CREATE TRIGGER psychosocial_care_plans_reencryption_only BEFORE UPDATE OR DELETE ON psychosocial_care_plans
      FOR EACH ROW EXECUTE FUNCTION rota_reencryption_only(''needs'', ''goals'')';
    EXECUTE 'DROP TRIGGER IF EXISTS psychosocial_matrix_supports_reencryption_only ON psychosocial_matrix_supports';
    EXECUTE 'CREATE TRIGGER psychosocial_matrix_supports_reencryption_only BEFORE UPDATE OR DELETE ON psychosocial_matrix_supports
      FOR EACH ROW EXECUTE FUNCTION rota_reencryption_only(''topic'')';
    EXECUTE 'DROP TRIGGER IF EXISTS psychosocial_matrix_cases_reencryption_only ON psychosocial_matrix_cases';
    EXECUTE 'CREATE TRIGGER psychosocial_matrix_cases_reencryption_only BEFORE UPDATE OR DELETE ON psychosocial_matrix_cases
      FOR EACH ROW EXECUTE FUNCTION rota_reencryption_only(''shared_text'')';
    EXECUTE 'DROP TRIGGER IF EXISTS psychosocial_raas_exports_reencryption_only ON psychosocial_raas_exports';
    EXECUTE 'CREATE TRIGGER psychosocial_raas_exports_reencryption_only BEFORE UPDATE OR DELETE ON psychosocial_raas_exports
      FOR EACH ROW EXECUTE FUNCTION rota_reencryption_only(''file_data'')';
    EXECUTE 'DROP TRIGGER IF EXISTS psychosocial_referrals_guard ON psychosocial_referrals';
    EXECUTE 'CREATE TRIGGER psychosocial_referrals_guard BEFORE UPDATE ON psychosocial_referrals
      FOR EACH ROW EXECUTE FUNCTION rota_psychosocial_referral_guard()';
    EXECUTE 'DROP TRIGGER IF EXISTS psychosocial_receptions_guard ON psychosocial_receptions';
    EXECUTE 'CREATE TRIGGER psychosocial_receptions_guard BEFORE UPDATE ON psychosocial_receptions
      FOR EACH ROW EXECUTE FUNCTION rota_psychosocial_reception_guard()';
    FOREACH item IN ARRAY ARRAY['psychosocial_referrals', 'psychosocial_receptions', 'psychosocial_enrollments', 'psychosocial_beds',
                                'psychosocial_groups', 'psychosocial_settings'] LOOP
      EXECUTE format('DROP TRIGGER IF EXISTS %I ON %I', item || '_no_delete', item);
      EXECUTE format('CREATE TRIGGER %I BEFORE DELETE ON %I FOR EACH ROW EXECUTE FUNCTION rota_no_delete()',
                     item || '_no_delete', item);
    END LOOP;
    FOREACH item IN ARRAY ARRAY['psychosocial_settings', 'psychosocial_beds', 'psychosocial_groups', 'psychosocial_referrals',
                                'psychosocial_receptions', 'psychosocial_enrollments', 'psychosocial_care_plans',
                                'psychosocial_care_plan_alerts', 'psychosocial_night_stays', 'psychosocial_actions',
                                'psychosocial_action_participants', 'psychosocial_month_closures', 'psychosocial_raas_exports',
                                'psychosocial_monthly_records', 'psychosocial_matrix_supports', 'psychosocial_matrix_cases'] LOOP
      EXECUTE format('DROP TRIGGER IF EXISTS %I ON %I', item || '_append_only_truncate', item);
      EXECUTE format('CREATE TRIGGER %I BEFORE TRUNCATE ON %I FOR EACH STATEMENT EXECUTE FUNCTION rota_append_only()',
                     item || '_append_only_truncate', item);
    END LOOP;
  END IF;
END
$do$;

-- Módulo 32a (ADR 0050; contrato §13; plano, Desvio 8): urgência e sala de
-- espera. O encontro nunca some nem troca de atendimento ou de criação; a
-- consulta é ligada uma vez; a 1ª classificação é gravada uma vez; o estado
-- só anda para frente (waiting_classification → classified → in_care →
-- closed; da espera ou de classificado direto a closed, a evasão); a
-- classificação vigente é sempre do MESMO encontro; fechado, congela.
-- Classificações e desfecho: só acréscimo (as cifradas pela re-cifra).
-- Chamadas: só acréscimo. Local e TV nunca somem (desativados, revogados).
-- TRUNCATE recusado nas seis tabelas.
CREATE OR REPLACE FUNCTION rota_urgency_encounter_guard() RETURNS trigger AS $fn$
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'urgency_encounters: DELETE refused';
  END IF;
  IF TG_OP = 'UPDATE' THEN
    IF OLD.state = 'closed' THEN
      RAISE EXCEPTION 'urgency_encounters: a closed encounter never changes';
    END IF;
    IF NEW.id IS DISTINCT FROM OLD.id OR NEW.attendance_id IS DISTINCT FROM OLD.attendance_id
       OR NEW.created_at IS DISTINCT FROM OLD.created_at THEN
      RAISE EXCEPTION 'urgency_encounters: attendance and creation never change';
    END IF;
    -- R4: o provisório com que o encontro nasceu nunca muda (nem na fusão).
    IF NEW.provisional_patient_id IS DISTINCT FROM OLD.provisional_patient_id THEN
      RAISE EXCEPTION 'urgency_encounters: the provisional patient never changes';
    END IF;
    IF NEW.state IS DISTINCT FROM OLD.state
       AND NOT ((OLD.state = 'waiting_classification' AND NEW.state IN ('classified', 'closed'))
                OR (OLD.state = 'classified' AND NEW.state IN ('in_care', 'closed'))
                OR (OLD.state = 'in_care' AND NEW.state = 'closed')) THEN
      RAISE EXCEPTION 'urgency_encounters: state only moves forward';
    END IF;
    IF OLD.consultation_id IS NOT NULL AND NEW.consultation_id IS DISTINCT FROM OLD.consultation_id THEN
      RAISE EXCEPTION 'urgency_encounters: consultation is linked once';
    END IF;
    IF OLD.first_classified_at IS NOT NULL AND NEW.first_classified_at IS DISTINCT FROM OLD.first_classified_at THEN
      RAISE EXCEPTION 'urgency_encounters: first classification is recorded once';
    END IF;
  END IF;
  -- Nasce com o provisório do próprio atendimento, ou sem nenhum.
  IF TG_OP = 'INSERT' AND NEW.provisional_patient_id IS NOT NULL
     AND NOT EXISTS (SELECT 1 FROM attendances a JOIN patients p ON p.id = a.patient_id
                     WHERE a.id = NEW.attendance_id AND p.id = NEW.provisional_patient_id AND p.unidentified
                       AND p.merged_into_id IS NULL) THEN
    RAISE EXCEPTION 'urgency_encounters: the provisional patient is the attendance''s unidentified patient';
  END IF;
  IF NEW.current_classification_id IS NOT NULL
     AND (TG_OP = 'INSERT' OR NEW.current_classification_id IS DISTINCT FROM OLD.current_classification_id)
     AND NOT EXISTS (SELECT 1 FROM urgency_classifications c
                     WHERE c.id = NEW.current_classification_id AND c.urgency_encounter_id = NEW.id) THEN
    RAISE EXCEPTION 'urgency_encounters: classification of another encounter';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

DO $do$
DECLARE
  item text;
BEGIN
  IF to_regclass('public.urgency_encounters') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS urgency_encounters_guard ON urgency_encounters';
    EXECUTE 'CREATE TRIGGER urgency_encounters_guard BEFORE INSERT OR UPDATE OR DELETE ON urgency_encounters
      FOR EACH ROW EXECUTE FUNCTION rota_urgency_encounter_guard()';
    EXECUTE 'DROP TRIGGER IF EXISTS urgency_classifications_reencryption_only ON urgency_classifications';
    EXECUTE 'CREATE TRIGGER urgency_classifications_reencryption_only BEFORE UPDATE OR DELETE ON urgency_classifications
      FOR EACH ROW EXECUTE FUNCTION rota_reencryption_only(''complaint'', ''vital_signs'', ''criterion'', ''justification'')';
    EXECUTE 'DROP TRIGGER IF EXISTS urgency_outcomes_reencryption_only ON urgency_outcomes';
    EXECUTE 'CREATE TRIGGER urgency_outcomes_reencryption_only BEFORE UPDATE OR DELETE ON urgency_outcomes
      FOR EACH ROW EXECUTE FUNCTION rota_reencryption_only(''destination'', ''vacancy_request'', ''return_reason'', ''error_reason'')';
    FOREACH item IN ARRAY ARRAY['urgency_encounters', 'urgency_classifications', 'urgency_outcomes'] LOOP
      EXECUTE format('DROP TRIGGER IF EXISTS %I ON %I', item || '_append_only_truncate', item);
      EXECUTE format('CREATE TRIGGER %I BEFORE TRUNCATE ON %I FOR EACH STATEMENT EXECUTE FUNCTION rota_append_only()',
                     item || '_append_only_truncate', item);
    END LOOP;
  END IF;
  IF to_regclass('public.waiting_room_displays') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS attendance_calls_append_only ON attendance_calls';
    EXECUTE 'CREATE TRIGGER attendance_calls_append_only BEFORE UPDATE OR DELETE ON attendance_calls
      FOR EACH ROW EXECUTE FUNCTION rota_append_only()';
    FOREACH item IN ARRAY ARRAY['call_locations', 'waiting_room_displays'] LOOP
      EXECUTE format('DROP TRIGGER IF EXISTS %I ON %I', item || '_no_delete', item);
      EXECUTE format('CREATE TRIGGER %I BEFORE DELETE ON %I FOR EACH ROW EXECUTE FUNCTION rota_no_delete()',
                     item || '_no_delete', item);
    END LOOP;
    FOREACH item IN ARRAY ARRAY['call_locations', 'attendance_calls', 'waiting_room_displays'] LOOP
      EXECUTE format('DROP TRIGGER IF EXISTS %I ON %I', item || '_append_only_truncate', item);
      EXECUTE format('CREATE TRIGGER %I BEFORE TRUNCATE ON %I FOR EACH STATEMENT EXECUTE FUNCTION rota_append_only()',
                     item || '_append_only_truncate', item);
    END LOOP;
  END IF;
END
$do$;

-- Módulo 32b (ADR 0050; contrato §1 e §11; plano, Desvio 1): a observação da
-- UPA. O leito só nasce em unidade `upa`, nunca troca de unidade nem de
-- criação e nunca some (desativado sai do mapa). A estadia só nasce com o
-- encontro em atendimento (`in_care`), num leito ativo da MESMA unidade da
-- estadia e do atendimento, já aberta; fechada, nunca muda; aberta, só recebe
-- o fechamento. O ocupante único do leito e a estadia aberta única do
-- encontro são da exclusion e do índice parcial. Sem coluna cifrada: não há
-- re-cifra. TRUNCATE recusado nas duas.
CREATE OR REPLACE FUNCTION rota_urgency_bed_guard() RETURNS trigger AS $fn$
BEGIN
  IF TG_OP = 'INSERT' THEN
    IF NOT EXISTS (SELECT 1 FROM health_units u WHERE u.id = NEW.health_unit_id AND u.kind = 'upa') THEN
      RAISE EXCEPTION 'urgency_beds: only at an upa';
    END IF;
  ELSIF NEW.health_unit_id IS DISTINCT FROM OLD.health_unit_id OR NEW.created_at IS DISTINCT FROM OLD.created_at THEN
    RAISE EXCEPTION 'urgency_beds: unit and creation never change';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION rota_urgency_bed_stay_guard() RETURNS trigger AS $fn$
DECLARE
  moving text[] := ARRAY['ended_at', 'end_kind', 'ended_by_user_id', 'updated_at'];
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'urgency_bed_stays: DELETE refused';
  END IF;
  IF TG_OP = 'INSERT' THEN
    IF NOT EXISTS (SELECT 1 FROM urgency_encounters e WHERE e.id = NEW.urgency_encounter_id AND e.state = 'in_care') THEN
      RAISE EXCEPTION 'urgency_bed_stays: the encounter is not in care';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM urgency_beds b WHERE b.id = NEW.urgency_bed_id AND b.active AND b.health_unit_id = NEW.health_unit_id)
       OR NOT EXISTS (SELECT 1 FROM urgency_encounters e JOIN attendances a ON a.id = e.attendance_id
                      WHERE e.id = NEW.urgency_encounter_id AND a.health_unit_id = NEW.health_unit_id) THEN
      RAISE EXCEPTION 'urgency_bed_stays: bed of another unit or inactive';
    END IF;
    IF NEW.ended_at IS NOT NULL THEN
      RAISE EXCEPTION 'urgency_bed_stays: a stay is born open';
    END IF;
    RETURN NEW;
  END IF;
  IF OLD.ended_at IS NOT NULL THEN
    RAISE EXCEPTION 'urgency_bed_stays: a closed stay never changes';
  END IF;
  IF (to_jsonb(NEW) - moving) IS DISTINCT FROM (to_jsonb(OLD) - moving) OR NEW.ended_at IS NULL THEN
    RAISE EXCEPTION 'urgency_bed_stays: an open stay only receives the closing';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

DO $do$
DECLARE
  item text;
BEGIN
  IF to_regclass('public.urgency_beds') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS urgency_beds_guard ON urgency_beds';
    EXECUTE 'CREATE TRIGGER urgency_beds_guard BEFORE INSERT OR UPDATE ON urgency_beds
      FOR EACH ROW EXECUTE FUNCTION rota_urgency_bed_guard()';
    EXECUTE 'DROP TRIGGER IF EXISTS urgency_beds_no_delete ON urgency_beds';
    EXECUTE 'CREATE TRIGGER urgency_beds_no_delete BEFORE DELETE ON urgency_beds
      FOR EACH ROW EXECUTE FUNCTION rota_no_delete()';
    EXECUTE 'DROP TRIGGER IF EXISTS urgency_bed_stays_guard ON urgency_bed_stays';
    EXECUTE 'CREATE TRIGGER urgency_bed_stays_guard BEFORE INSERT OR UPDATE OR DELETE ON urgency_bed_stays
      FOR EACH ROW EXECUTE FUNCTION rota_urgency_bed_stay_guard()';
    FOREACH item IN ARRAY ARRAY['urgency_beds', 'urgency_bed_stays'] LOOP
      EXECUTE format('DROP TRIGGER IF EXISTS %I ON %I', item || '_append_only_truncate', item);
      EXECUTE format('CREATE TRIGGER %I BEFORE TRUNCATE ON %I FOR EACH STATEMENT EXECUTE FUNCTION rota_append_only()',
                     item || '_append_only_truncate', item);
    END LOOP;
  END IF;
END
$do$;

-- Módulo 32b (ADR 0050; contrato §5 e §12 Q4/Q5; plano, Desvio 2): a prescrição
-- e a checagem da observação. A prescrição nasce `active`, com o encontro
-- aberto e a anterior (`supersedes_id`) do MESMO encontro; depois, só o
-- status anda (uma vez, de `active` para a frente) com o carimbo e o
-- motivo da suspensão; a re-cifra regrava só o motivo (antes de tudo). Nunca
-- some. O item só nasce em prescrição `active`; a administração, com o
-- encontro aberto e o item de prescrição `active` do MESMO encontro. Item e
-- administração: só acréscimo (re-cifra de `instructions` e de `reason`).
-- TRUNCATE recusado nas três.
CREATE OR REPLACE FUNCTION rota_urgency_prescription_guard() RETURNS trigger AS $fn$
DECLARE
  moving text[] := ARRAY['status', 'status_changed_at', 'status_changed_by_user_id', 'suspension_reason', 'updated_at'];
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'urgency_prescriptions: DELETE refused';
  END IF;
  IF TG_OP = 'UPDATE' THEN
    IF current_setting('rota.reencrypting', true) = 'on'
       AND (to_jsonb(NEW) - 'suspension_reason') = (to_jsonb(OLD) - 'suspension_reason') THEN
      RETURN NEW;
    END IF;
    IF OLD.status <> 'active' OR NEW.status = 'active' THEN
      RAISE EXCEPTION 'urgency_prescriptions: status only moves forward';
    END IF;
    IF (to_jsonb(NEW) - moving) IS DISTINCT FROM (to_jsonb(OLD) - moving) THEN
      RAISE EXCEPTION 'urgency_prescriptions: only the status change is accepted';
    END IF;
    RETURN NEW;
  END IF;
  IF EXISTS (SELECT 1 FROM urgency_encounters e WHERE e.id = NEW.urgency_encounter_id AND e.state = 'closed') THEN
    RAISE EXCEPTION 'urgency_prescriptions: the encounter is closed';
  END IF;
  IF NEW.status <> 'active' THEN
    RAISE EXCEPTION 'urgency_prescriptions: a prescription is born active';
  END IF;
  IF NEW.supersedes_id IS NOT NULL
     AND NOT EXISTS (SELECT 1 FROM urgency_prescriptions p WHERE p.id = NEW.supersedes_id AND p.urgency_encounter_id = NEW.urgency_encounter_id) THEN
    RAISE EXCEPTION 'urgency_prescriptions: supersedes a prescription of another encounter';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION rota_urgency_prescription_item_insert_guard() RETURNS trigger AS $fn$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM urgency_prescriptions p WHERE p.id = NEW.urgency_prescription_id AND p.status = 'active') THEN
    RAISE EXCEPTION 'urgency_prescription_items: prescription is not active';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION rota_urgency_administration_insert_guard() RETURNS trigger AS $fn$
BEGIN
  IF EXISTS (SELECT 1 FROM urgency_encounters e WHERE e.id = NEW.urgency_encounter_id AND e.state = 'closed') THEN
    RAISE EXCEPTION 'urgency_administrations: the encounter is closed';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM urgency_prescription_items i JOIN urgency_prescriptions p ON p.id = i.urgency_prescription_id
                 WHERE i.id = NEW.urgency_prescription_item_id AND p.status = 'active'
                   AND p.urgency_encounter_id = NEW.urgency_encounter_id) THEN
    RAISE EXCEPTION 'urgency_administrations: item of another encounter or of an inactive prescription';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

DO $do$
DECLARE
  item text;
BEGIN
  IF to_regclass('public.urgency_prescriptions') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS urgency_prescriptions_guard ON urgency_prescriptions';
    EXECUTE 'CREATE TRIGGER urgency_prescriptions_guard BEFORE INSERT OR UPDATE OR DELETE ON urgency_prescriptions
      FOR EACH ROW EXECUTE FUNCTION rota_urgency_prescription_guard()';
    EXECUTE 'DROP TRIGGER IF EXISTS urgency_prescription_items_insert_guard ON urgency_prescription_items';
    EXECUTE 'CREATE TRIGGER urgency_prescription_items_insert_guard BEFORE INSERT ON urgency_prescription_items
      FOR EACH ROW EXECUTE FUNCTION rota_urgency_prescription_item_insert_guard()';
    EXECUTE 'DROP TRIGGER IF EXISTS urgency_prescription_items_reencryption_only ON urgency_prescription_items';
    EXECUTE 'CREATE TRIGGER urgency_prescription_items_reencryption_only BEFORE UPDATE OR DELETE ON urgency_prescription_items
      FOR EACH ROW EXECUTE FUNCTION rota_reencryption_only(''instructions'')';
    EXECUTE 'DROP TRIGGER IF EXISTS urgency_administrations_insert_guard ON urgency_administrations';
    EXECUTE 'CREATE TRIGGER urgency_administrations_insert_guard BEFORE INSERT ON urgency_administrations
      FOR EACH ROW EXECUTE FUNCTION rota_urgency_administration_insert_guard()';
    EXECUTE 'DROP TRIGGER IF EXISTS urgency_administrations_reencryption_only ON urgency_administrations';
    EXECUTE 'CREATE TRIGGER urgency_administrations_reencryption_only BEFORE UPDATE OR DELETE ON urgency_administrations
      FOR EACH ROW EXECUTE FUNCTION rota_reencryption_only(''reason'')';
    FOREACH item IN ARRAY ARRAY['urgency_prescriptions', 'urgency_prescription_items', 'urgency_administrations'] LOOP
      EXECUTE format('DROP TRIGGER IF EXISTS %I ON %I', item || '_append_only_truncate', item);
      EXECUTE format('CREATE TRIGGER %I BEFORE TRUNCATE ON %I FOR EACH STATEMENT EXECUTE FUNCTION rota_append_only()',
                     item || '_append_only_truncate', item);
    END LOOP;
  END IF;
END
$do$;

-- Módulo 32b (ADR 0050; contrato §6 e §12 Q7; R7): a falta de estoque da
-- checagem da UPA. A re-cifra da nota passa antes de tudo; a conciliada nunca
-- muda; a aberta só recebe os três campos da conciliação e `updated_at`.
-- Nunca some: DELETE e TRUNCATE recusados.
CREATE OR REPLACE FUNCTION rota_urgency_shortfall_guard() RETURNS trigger AS $fn$
DECLARE
  moving text[] := ARRAY['reconciled_at', 'reconciled_by_user_id', 'reconciliation_note', 'updated_at'];
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'urgency_stock_shortfalls: DELETE refused';
  END IF;
  IF current_setting('rota.reencrypting', true) = 'on'
     AND (to_jsonb(NEW) - 'reconciliation_note') = (to_jsonb(OLD) - 'reconciliation_note') THEN
    RETURN NEW;
  END IF;
  IF OLD.reconciled_at IS NOT NULL THEN
    RAISE EXCEPTION 'urgency_stock_shortfalls: reconciled once';
  END IF;
  IF (to_jsonb(NEW) - moving) IS DISTINCT FROM (to_jsonb(OLD) - moving) OR NEW.reconciled_at IS NULL THEN
    RAISE EXCEPTION 'urgency_stock_shortfalls: an open shortfall only receives the reconciliation';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

DO $do$
BEGIN
  IF to_regclass('public.urgency_stock_shortfalls') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS urgency_stock_shortfalls_guard ON urgency_stock_shortfalls';
    EXECUTE 'CREATE TRIGGER urgency_stock_shortfalls_guard BEFORE UPDATE OR DELETE ON urgency_stock_shortfalls
      FOR EACH ROW EXECUTE FUNCTION rota_urgency_shortfall_guard()';
    EXECUTE 'DROP TRIGGER IF EXISTS urgency_stock_shortfalls_append_only_truncate ON urgency_stock_shortfalls';
    EXECUTE 'CREATE TRIGGER urgency_stock_shortfalls_append_only_truncate BEFORE TRUNCATE ON urgency_stock_shortfalls
      FOR EACH STATEMENT EXECUTE FUNCTION rota_append_only()';
  END IF;
END
$do$;

-- Módulo 33 (ADR 0051): os setores da secretaria nunca são apagados (desativa-se).
DO $do$
BEGIN
  IF to_regclass('public.departments') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS departments_no_delete ON departments';
    EXECUTE 'CREATE TRIGGER departments_no_delete BEFORE DELETE ON departments
      FOR EACH ROW EXECUTE FUNCTION rota_no_delete()';
    EXECUTE 'DROP TRIGGER IF EXISTS departments_append_only_truncate ON departments';
    EXECUTE 'CREATE TRIGGER departments_append_only_truncate BEFORE TRUNCATE ON departments
      FOR EACH STATEMENT EXECUTE FUNCTION rota_append_only()';
  END IF;
END
$do$;

-- Módulo 33 (ADR 0051; plano, Task 3; contrato §16 U1): o domínio da
-- ouvidoria. Protocolo pela sequência ombudsman_protocol_seq (sem reiniciar
-- por ano). A manifestação nunca some; a re-cifra das colunas cifradas passa
-- antes de tudo; protocolo, texto, canal, modo, recebimento, criador e número
-- do OuvidorSUS nunca mudam; citizen_id só vai de um valor a NULL (exclusão
-- LGPD), e só então os manifestant_* podem passar de NULL a preenchidos (o
-- declarado no registro fica; manifestant_phone, o telefone do cidadão
-- excluído, §16 Q57, segue a mesma regra); fora disso os manifestant_* não
-- mudam. Linha do tempo e acessos: só acréscimo (a re-cifra do texto e da
-- justificativa); satisfação: só acréscimo. Encaminhamento: extrato, destino e
-- criação imutáveis, sai de pending uma vez (e então congela), prorroga uma
-- vez com prazo e motivo juntos. Anexo: o órfão some (a cascata do ExamFile
-- órfão), o ligado nunca; liga uma vez. Pedido de reabertura: decidido uma
-- vez, motivo imutável. Aviso: só read_at, uma vez; apagado na exclusão LGPD.
-- Relatório anual publicado nunca muda. Assuntos em dois níveis. Respondentes,
-- assuntos, configuração e marcas diárias nunca somem. TRUNCATE recusado nas
-- 13 tabelas.
CREATE OR REPLACE FUNCTION rota_ombudsman_manifestation_guard() RETURNS trigger AS $fn$
DECLARE
  ciphered text[] := ARRAY['body', 'extension_reason', 'manifestant_name', 'manifestant_contact', 'manifestant_cpf', 'manifestant_phone',
                           'place_address'];
  manifestant text[] := ARRAY['manifestant_name', 'manifestant_contact', 'manifestant_cpf', 'manifestant_phone'];
  item text;
  old_value text;
  new_value text;
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'ombudsman_manifestations: DELETE refused';
  END IF;
  IF current_setting('rota.reencrypting', true) = 'on' AND (to_jsonb(NEW) - ciphered) = (to_jsonb(OLD) - ciphered) THEN
    RETURN NEW;
  END IF;
  IF NEW.id IS DISTINCT FROM OLD.id OR NEW.protocol IS DISTINCT FROM OLD.protocol OR NEW.body IS DISTINCT FROM OLD.body
     OR NEW.channel IS DISTINCT FROM OLD.channel OR NEW.identification_mode IS DISTINCT FROM OLD.identification_mode
     OR NEW.received_at IS DISTINCT FROM OLD.received_at OR NEW.created_by_user_id IS DISTINCT FROM OLD.created_by_user_id
     OR NEW.ouvidorsus_number IS DISTINCT FROM OLD.ouvidorsus_number OR NEW.created_at IS DISTINCT FROM OLD.created_at
     -- Módulo 35b (§4, Q15): o endereço da ocorrência é do registro, como o
     -- texto (to_jsonb: a coluna nasce na 20261123900001).
     OR (to_jsonb(NEW) -> 'place_address') IS DISTINCT FROM (to_jsonb(OLD) -> 'place_address') THEN
    RAISE EXCEPTION 'ombudsman_manifestations: the registration columns never change';
  END IF;
  IF NEW.citizen_id IS DISTINCT FROM OLD.citizen_id THEN
    IF OLD.citizen_id IS NULL OR NEW.citizen_id IS NOT NULL THEN
      RAISE EXCEPTION 'ombudsman_manifestations: citizen_id only goes to NULL';
    END IF;
    FOREACH item IN ARRAY manifestant LOOP
      old_value := to_jsonb(OLD) ->> item;
      new_value := to_jsonb(NEW) ->> item;
      IF new_value IS DISTINCT FROM old_value AND old_value IS NOT NULL THEN
        RAISE EXCEPTION 'ombudsman_manifestations: manifestant_* only go from NULL to a value when citizen_id goes to NULL';
      END IF;
    END LOOP;
  ELSIF NEW.manifestant_name IS DISTINCT FROM OLD.manifestant_name OR NEW.manifestant_contact IS DISTINCT FROM OLD.manifestant_contact
        OR NEW.manifestant_cpf IS DISTINCT FROM OLD.manifestant_cpf OR NEW.manifestant_phone IS DISTINCT FROM OLD.manifestant_phone THEN
    RAISE EXCEPTION 'ombudsman_manifestations: manifestant_* never change';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION rota_ombudsman_subject_guard() RETURNS trigger AS $fn$
BEGIN
  IF NEW.parent_id IS NOT NULL
     AND (NEW.parent_id = NEW.id
          OR EXISTS (SELECT 1 FROM ombudsman_subjects WHERE id = NEW.parent_id AND parent_id IS NOT NULL)
          OR EXISTS (SELECT 1 FROM ombudsman_subjects WHERE parent_id = NEW.id)) THEN
    RAISE EXCEPTION 'ombudsman_subjects: only two levels (a parent has no parent; a subject with children is never a child)';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION rota_ombudsman_forwarding_guard() RETURNS trigger AS $fn$
DECLARE
  ciphered text[] := ARRAY['extract', 'reply', 'extension_reason'];
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'ombudsman_forwardings: DELETE refused';
  END IF;
  IF current_setting('rota.reencrypting', true) = 'on' AND (to_jsonb(NEW) - ciphered) = (to_jsonb(OLD) - ciphered) THEN
    RETURN NEW;
  END IF;
  IF OLD.state <> 'pending' THEN
    RAISE EXCEPTION 'ombudsman_forwardings: a forwarding leaves pending once and then never changes';
  END IF;
  IF NEW.id IS DISTINCT FROM OLD.id OR NEW.ombudsman_manifestation_id IS DISTINCT FROM OLD.ombudsman_manifestation_id
     OR NEW.department_id IS DISTINCT FROM OLD.department_id OR NEW.health_unit_id IS DISTINCT FROM OLD.health_unit_id
     OR NEW.extract IS DISTINCT FROM OLD.extract OR NEW.created_by_user_id IS DISTINCT FROM OLD.created_by_user_id
     OR NEW.created_at IS DISTINCT FROM OLD.created_at
     -- Módulo 35b (Q13): o ator do sistema também é da criação (to_jsonb: a
     -- coluna nasce na 20261123900001).
     OR (to_jsonb(NEW) -> 'created_by_system') IS DISTINCT FROM (to_jsonb(OLD) -> 'created_by_system') THEN
    RAISE EXCEPTION 'ombudsman_forwardings: extract, destination and creation never change';
  END IF;
  IF NEW.extended IS DISTINCT FROM OLD.extended THEN
    IF OLD.extended OR NOT NEW.extended THEN
      RAISE EXCEPTION 'ombudsman_forwardings: extended once';
    END IF;
    IF NEW.due_on IS NOT DISTINCT FROM OLD.due_on OR NEW.extension_reason IS NULL THEN
      RAISE EXCEPTION 'ombudsman_forwardings: the extension sets due_on and extension_reason together';
    END IF;
  ELSIF NEW.due_on IS DISTINCT FROM OLD.due_on OR NEW.extension_reason IS DISTINCT FROM OLD.extension_reason THEN
    RAISE EXCEPTION 'ombudsman_forwardings: due_on and extension_reason only change with the extension';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION rota_ombudsman_attachment_guard() RETURNS trigger AS $fn$
BEGIN
  IF TG_OP = 'DELETE' THEN
    IF OLD.ombudsman_manifestation_id IS NULL THEN
      RETURN OLD;
    END IF;
    RAISE EXCEPTION 'ombudsman_attachments: a linked attachment is never deleted';
  END IF;
  IF current_setting('rota.reencrypting', true) = 'on' AND (to_jsonb(NEW) - 'filename') = (to_jsonb(OLD) - 'filename') THEN
    RETURN NEW;
  END IF;
  IF OLD.ombudsman_manifestation_id IS NULL AND OLD.event_id IS NULL AND NEW.ombudsman_manifestation_id IS NOT NULL
     AND (to_jsonb(NEW) - 'ombudsman_manifestation_id' - 'event_id') = (to_jsonb(OLD) - 'ombudsman_manifestation_id' - 'event_id') THEN
    -- O arquivo ligado já está consumido: senão o delete_all do órfão de 24 h
    -- (Exams::DailyJob) esbarraria na cascata e abortaria a cidade inteira.
    IF NOT EXISTS (SELECT 1 FROM exam_files WHERE id = NEW.exam_file_id AND consumed_at IS NOT NULL) THEN
      RAISE EXCEPTION 'ombudsman_attachments: the linked exam_file must be consumed';
    END IF;
    RETURN NEW;
  END IF;
  RAISE EXCEPTION 'ombudsman_attachments: only the link (once) or the re-encryption';
END;
$fn$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION rota_ombudsman_reopen_request_guard() RETURNS trigger AS $fn$
DECLARE
  ciphered text[] := ARRAY['reason', 'decision_text'];
  moving text[] := ARRAY['state', 'decision_text', 'decided_by_user_id', 'decided_at', 'updated_at'];
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'ombudsman_reopen_requests: DELETE refused';
  END IF;
  IF current_setting('rota.reencrypting', true) = 'on' AND (to_jsonb(NEW) - ciphered) = (to_jsonb(OLD) - ciphered) THEN
    RETURN NEW;
  END IF;
  IF OLD.state <> 'pending' THEN
    RAISE EXCEPTION 'ombudsman_reopen_requests: a request is decided once';
  END IF;
  IF (to_jsonb(NEW) - moving) IS DISTINCT FROM (to_jsonb(OLD) - moving) THEN
    RAISE EXCEPTION 'ombudsman_reopen_requests: reason, manifestation and cycle never change';
  END IF;
  IF NEW.state NOT IN ('accepted', 'rejected') THEN
    RAISE EXCEPTION 'ombudsman_reopen_requests: a pending request only receives the decision';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION rota_ombudsman_notice_guard() RETURNS trigger AS $fn$
BEGIN
  IF (to_jsonb(NEW) - 'read_at') IS DISTINCT FROM (to_jsonb(OLD) - 'read_at') THEN
    RAISE EXCEPTION 'ombudsman_notices: only read_at changes';
  END IF;
  IF OLD.read_at IS NOT NULL OR NEW.read_at IS NULL THEN
    RAISE EXCEPTION 'ombudsman_notices: a notice is read once';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION rota_ombudsman_annual_report_guard() RETURNS trigger AS $fn$
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'ombudsman_annual_reports: DELETE refused';
  END IF;
  IF OLD.state = 'published' THEN
    RAISE EXCEPTION 'ombudsman_annual_reports: a published report never changes';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

DO $do$
DECLARE
  item text;
BEGIN
  IF to_regclass('public.ombudsman_manifestations') IS NOT NULL THEN
    CREATE SEQUENCE IF NOT EXISTS ombudsman_protocol_seq START 1;
    EXECUTE 'DROP TRIGGER IF EXISTS ombudsman_manifestations_guard ON ombudsman_manifestations';
    EXECUTE 'CREATE TRIGGER ombudsman_manifestations_guard BEFORE UPDATE OR DELETE ON ombudsman_manifestations
      FOR EACH ROW EXECUTE FUNCTION rota_ombudsman_manifestation_guard()';
    EXECUTE 'DROP TRIGGER IF EXISTS ombudsman_subjects_guard ON ombudsman_subjects';
    EXECUTE 'CREATE TRIGGER ombudsman_subjects_guard BEFORE INSERT OR UPDATE ON ombudsman_subjects
      FOR EACH ROW EXECUTE FUNCTION rota_ombudsman_subject_guard()';
    EXECUTE 'DROP TRIGGER IF EXISTS ombudsman_forwardings_guard ON ombudsman_forwardings';
    EXECUTE 'CREATE TRIGGER ombudsman_forwardings_guard BEFORE UPDATE OR DELETE ON ombudsman_forwardings
      FOR EACH ROW EXECUTE FUNCTION rota_ombudsman_forwarding_guard()';
    EXECUTE 'DROP TRIGGER IF EXISTS ombudsman_attachments_guard ON ombudsman_attachments';
    EXECUTE 'CREATE TRIGGER ombudsman_attachments_guard BEFORE UPDATE OR DELETE ON ombudsman_attachments
      FOR EACH ROW EXECUTE FUNCTION rota_ombudsman_attachment_guard()';
    EXECUTE 'DROP TRIGGER IF EXISTS ombudsman_reopen_requests_guard ON ombudsman_reopen_requests';
    EXECUTE 'CREATE TRIGGER ombudsman_reopen_requests_guard BEFORE UPDATE OR DELETE ON ombudsman_reopen_requests
      FOR EACH ROW EXECUTE FUNCTION rota_ombudsman_reopen_request_guard()';
    EXECUTE 'DROP TRIGGER IF EXISTS ombudsman_notices_guard ON ombudsman_notices';
    EXECUTE 'CREATE TRIGGER ombudsman_notices_guard BEFORE UPDATE ON ombudsman_notices
      FOR EACH ROW EXECUTE FUNCTION rota_ombudsman_notice_guard()';
    EXECUTE 'DROP TRIGGER IF EXISTS ombudsman_annual_reports_guard ON ombudsman_annual_reports';
    EXECUTE 'CREATE TRIGGER ombudsman_annual_reports_guard BEFORE UPDATE OR DELETE ON ombudsman_annual_reports
      FOR EACH ROW EXECUTE FUNCTION rota_ombudsman_annual_report_guard()';
    EXECUTE 'DROP TRIGGER IF EXISTS ombudsman_events_reencryption_only ON ombudsman_events';
    EXECUTE 'CREATE TRIGGER ombudsman_events_reencryption_only BEFORE UPDATE OR DELETE ON ombudsman_events
      FOR EACH ROW EXECUTE FUNCTION rota_reencryption_only(''text'')';
    EXECUTE 'DROP TRIGGER IF EXISTS ombudsman_identity_accesses_reencryption_only ON ombudsman_identity_accesses';
    EXECUTE 'CREATE TRIGGER ombudsman_identity_accesses_reencryption_only BEFORE UPDATE OR DELETE ON ombudsman_identity_accesses
      FOR EACH ROW EXECUTE FUNCTION rota_reencryption_only(''justification'')';
    EXECUTE 'DROP TRIGGER IF EXISTS ombudsman_satisfaction_responses_append_only ON ombudsman_satisfaction_responses';
    EXECUTE 'CREATE TRIGGER ombudsman_satisfaction_responses_append_only BEFORE UPDATE OR DELETE ON ombudsman_satisfaction_responses
      FOR EACH ROW EXECUTE FUNCTION rota_append_only()';
    FOREACH item IN ARRAY ARRAY['ombudsman_responders', 'ombudsman_subjects', 'ombudsman_settings', 'ombudsman_daily_runs'] LOOP
      EXECUTE format('DROP TRIGGER IF EXISTS %I ON %I', item || '_no_delete', item);
      EXECUTE format('CREATE TRIGGER %I BEFORE DELETE ON %I FOR EACH ROW EXECUTE FUNCTION rota_no_delete()',
                     item || '_no_delete', item);
    END LOOP;
    FOREACH item IN ARRAY ARRAY['ombudsman_responders', 'ombudsman_subjects', 'ombudsman_settings', 'ombudsman_manifestations',
                                'ombudsman_events', 'ombudsman_forwardings', 'ombudsman_identity_accesses', 'ombudsman_attachments',
                                'ombudsman_reopen_requests', 'ombudsman_satisfaction_responses', 'ombudsman_notices',
                                'ombudsman_annual_reports', 'ombudsman_daily_runs'] LOOP
      EXECUTE format('DROP TRIGGER IF EXISTS %I ON %I', item || '_append_only_truncate', item);
      EXECUTE format('CREATE TRIGGER %I BEFORE TRUNCATE ON %I FOR EACH STATEMENT EXECUTE FUNCTION rota_append_only()',
                     item || '_append_only_truncate', item);
    END LOOP;
  END IF;
END
$do$;

-- Módulo 24b (ADR 0052; plano, Task 3; contrato §1 e §13): visita domiciliar.
-- A folha fecha uma vez (open -> closed, com closed_at/closed_by juntos) e então
-- congela; nunca é apagada. A visita nunca é apagada: a re-cifra das colunas
-- cifradas passa antes de tudo; fora dela só mudam withdrawn_at,
-- withdrawn_by_user_id e withdrawal_reason (de NULL a valor, uma vez) e só com a
-- folha aberta (lida aqui, no trigger); e só entra em folha aberta (INSERT,
-- mesma leitura). A atribuição de microárea só encerra
-- (ended_at/ended_by_user_id, de NULL a valor, uma vez). TRUNCATE recusado nas
-- três. As funções leem as colunas por to_jsonb(NEW)/(OLD): este arquivo roda de
-- novo em migrações antigas, em bancos ainda sem as colunas.
CREATE OR REPLACE FUNCTION rota_home_visit_day_guard() RETURNS trigger AS $fn$
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'home_visit_days: DELETE refused';
  END IF;
  IF to_jsonb(OLD) ->> 'state' = 'closed' THEN
    RAISE EXCEPTION 'home_visit_days: a closed day never changes';
  END IF;
  IF to_jsonb(NEW) ->> 'state' IS DISTINCT FROM 'closed'
     OR (to_jsonb(NEW) - ARRAY['state', 'closed_at', 'closed_by', 'closed_by_user_id'])
        IS DISTINCT FROM (to_jsonb(OLD) - ARRAY['state', 'closed_at', 'closed_by', 'closed_by_user_id']) THEN
    RAISE EXCEPTION 'home_visit_days: a day only goes from open to closed, with the closing columns together';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION rota_home_visit_guard() RETURNS trigger AS $fn$
DECLARE
  ciphered text[] := ARRAY['reasons', 'measurements', 'note', 'withdrawal_reason', 'location'];
  withdrawal text[] := ARRAY['withdrawn_at', 'withdrawn_by_user_id', 'withdrawal_reason'];
  old_row jsonb := to_jsonb(OLD);
  new_row jsonb := to_jsonb(NEW);
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'home_visits: DELETE refused';
  END IF;
  IF current_setting('rota.reencrypting', true) = 'on' AND (new_row - ciphered) = (old_row - ciphered) THEN
    RETURN NEW;
  END IF;
  IF (new_row - withdrawal) IS DISTINCT FROM (old_row - withdrawal) THEN
    RAISE EXCEPTION 'home_visits: only the withdrawal columns change';
  END IF;
  IF old_row ->> 'withdrawn_at' IS NOT NULL THEN
    RAISE EXCEPTION 'home_visits: a visit is withdrawn once';
  END IF;
  IF new_row ->> 'withdrawn_at' IS NULL OR new_row ->> 'withdrawn_by_user_id' IS NULL OR new_row ->> 'withdrawal_reason' IS NULL THEN
    RAISE EXCEPTION 'home_visits: the withdrawal columns go from NULL to a value together';
  END IF;
  -- FOR SHARE: a close racing this withdrawal waits for it (and vice versa), as in
  -- rota_professional_shift_guard.
  IF NOT EXISTS (SELECT 1 FROM home_visit_days WHERE id = (old_row ->> 'home_visit_day_id')::uuid AND state = 'open' FOR SHARE) THEN
    RAISE EXCEPTION 'home_visits: a visit is withdrawn only while its day is open';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

-- A visita só entra em folha aberta (§5, decisão 3; revisão final A-I1): a
-- ficha 8 da folha fechada já foi gerada sem ela. A folha é lida com FOR SHARE:
-- o HomeVisits::Record já a tem FOR UPDATE (sem espera nova) e um fechamento
-- concorrente espera este INSERT (e vice-versa). Na 100ª visita (closed_by
-- "full") a cheia fecha e a próxima abre na mesma transação: o INSERT vai à
-- nova, aberta. A re-cifra passa antes, como nos outros guards.
CREATE OR REPLACE FUNCTION rota_home_visit_insert_guard() RETURNS trigger AS $fn$
DECLARE
  day_state text;
BEGIN
  IF current_setting('rota.reencrypting', true) = 'on' THEN
    RETURN NEW;
  END IF;
  SELECT state INTO day_state FROM home_visit_days WHERE id = (to_jsonb(NEW) ->> 'home_visit_day_id')::uuid FOR SHARE;
  IF NOT FOUND THEN
    RETURN NEW; -- a FK recusa
  END IF;
  IF day_state IS DISTINCT FROM 'open' THEN
    RAISE EXCEPTION 'home_visits: a visit enters only an open day';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION rota_micro_area_field_assignment_guard() RETURNS trigger AS $fn$
DECLARE
  ending text[] := ARRAY['ended_at', 'ended_by_user_id'];
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'micro_area_field_assignments: DELETE refused';
  END IF;
  IF (to_jsonb(NEW) - ending) IS DISTINCT FROM (to_jsonb(OLD) - ending) THEN
    RAISE EXCEPTION 'micro_area_field_assignments: only ended_at and ended_by_user_id change';
  END IF;
  IF to_jsonb(OLD) ->> 'ended_at' IS NOT NULL OR to_jsonb(NEW) ->> 'ended_at' IS NULL
     OR to_jsonb(NEW) ->> 'ended_by_user_id' IS NULL THEN
    RAISE EXCEPTION 'micro_area_field_assignments: an assignment ends once, from NULL to a value';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

DO $do$
DECLARE
  item text;
BEGIN
  IF to_regclass('public.home_visits') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS home_visit_days_guard ON home_visit_days';
    EXECUTE 'CREATE TRIGGER home_visit_days_guard BEFORE UPDATE OR DELETE ON home_visit_days
      FOR EACH ROW EXECUTE FUNCTION rota_home_visit_day_guard()';
    EXECUTE 'DROP TRIGGER IF EXISTS home_visits_guard ON home_visits';
    EXECUTE 'CREATE TRIGGER home_visits_guard BEFORE UPDATE OR DELETE ON home_visits
      FOR EACH ROW EXECUTE FUNCTION rota_home_visit_guard()';
    EXECUTE 'DROP TRIGGER IF EXISTS home_visits_insert_guard ON home_visits';
    EXECUTE 'CREATE TRIGGER home_visits_insert_guard BEFORE INSERT ON home_visits
      FOR EACH ROW EXECUTE FUNCTION rota_home_visit_insert_guard()';
    EXECUTE 'DROP TRIGGER IF EXISTS micro_area_field_assignments_guard ON micro_area_field_assignments';
    EXECUTE 'CREATE TRIGGER micro_area_field_assignments_guard BEFORE UPDATE OR DELETE ON micro_area_field_assignments
      FOR EACH ROW EXECUTE FUNCTION rota_micro_area_field_assignment_guard()';
    FOREACH item IN ARRAY ARRAY['micro_area_field_assignments', 'home_visit_days', 'home_visits'] LOOP
      EXECUTE format('DROP TRIGGER IF EXISTS %I ON %I', item || '_append_only_truncate', item);
      EXECUTE format('CREATE TRIGGER %I BEFORE TRUNCATE ON %I FOR EACH STATEMENT EXECUTE FUNCTION rota_append_only()',
                     item || '_append_only_truncate', item);
    END LOOP;
  END IF;
END
$do$;

-- Módulo 24b (ADR 0052; plano, Task 4; contrato §1 e §13): atividade coletiva.
-- A atividade nunca é apagada: a re-cifra das colunas cifradas passa antes de
-- tudo; fora dela só mudam mistaken_at, mistaken_by_user_id e mistaken_reason
-- (de NULL a valor, juntos, uma vez). Profissionais e participantes só crescem; a
-- re-cifra do participante regrava só as três colunas cifradas. TRUNCATE recusado
-- nas três. As colunas são lidas por to_jsonb(NEW)/(OLD): este arquivo roda de novo
-- em migrações antigas, em bancos ainda sem elas.
CREATE OR REPLACE FUNCTION rota_collective_activity_guard() RETURNS trigger AS $fn$
DECLARE
  ciphered text[] := ARRAY['meeting_topics', 'target_audience', 'health_topics', 'health_practices',
                           'procedure_code', 'mistaken_reason'];
  mistaken text[] := ARRAY['mistaken_at', 'mistaken_by_user_id', 'mistaken_reason'];
  old_row jsonb := to_jsonb(OLD);
  new_row jsonb := to_jsonb(NEW);
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'collective_activities: DELETE refused';
  END IF;
  IF current_setting('rota.reencrypting', true) = 'on' AND (new_row - ciphered) = (old_row - ciphered) THEN
    RETURN NEW;
  END IF;
  IF (new_row - mistaken) IS DISTINCT FROM (old_row - mistaken) THEN
    RAISE EXCEPTION 'collective_activities: only the mistaken columns change';
  END IF;
  IF old_row ->> 'mistaken_at' IS NOT NULL THEN
    RAISE EXCEPTION 'collective_activities: an activity is marked mistaken once';
  END IF;
  IF new_row ->> 'mistaken_at' IS NULL OR new_row ->> 'mistaken_by_user_id' IS NULL OR new_row ->> 'mistaken_reason' IS NULL THEN
    RAISE EXCEPTION 'collective_activities: the mistaken columns go from NULL to a value together';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

-- Profissionais e participantes entram só na transação que gravou a atividade
-- (a gravação é a atividade inteira, §4) e nunca numa atividade marcada por
-- engano. A atividade é lida com FOR SHARE; a linha-mãe visível e de transação
-- "in progress" só pode ser desta mesma transação (ou subtransação), porque a
-- de outra sessão ainda não commitada não é visível. A re-cifra passa antes.
CREATE OR REPLACE FUNCTION rota_collective_activity_child_guard() RETURNS trigger AS $fn$
DECLARE
  parent record;
BEGIN
  IF current_setting('rota.reencrypting', true) = 'on' THEN
    RETURN NEW;
  END IF;
  SELECT mistaken_at, xmin::text AS born INTO parent FROM collective_activities
    WHERE id = (to_jsonb(NEW) ->> 'collective_activity_id')::uuid FOR SHARE;
  IF NOT FOUND THEN
    RETURN NEW; -- a FK recusa
  END IF;
  IF parent.mistaken_at IS NOT NULL THEN
    RAISE EXCEPTION '%: the activity is marked mistaken', TG_TABLE_NAME;
  END IF;
  IF pg_xact_status((((pg_current_xact_id()::text::bigint >> 32) << 32) | parent.born::bigint)::text::xid8) IS DISTINCT FROM 'in progress' THEN
    RAISE EXCEPTION '%: rows enter only in the transaction that recorded the activity', TG_TABLE_NAME;
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

DO $do$
DECLARE
  item text;
BEGIN
  IF to_regclass('public.collective_activities') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS collective_activities_guard ON collective_activities';
    EXECUTE 'CREATE TRIGGER collective_activities_guard BEFORE UPDATE OR DELETE ON collective_activities
      FOR EACH ROW EXECUTE FUNCTION rota_collective_activity_guard()';
    EXECUTE 'DROP TRIGGER IF EXISTS collective_activity_professionals_append_only ON collective_activity_professionals';
    EXECUTE 'CREATE TRIGGER collective_activity_professionals_append_only BEFORE UPDATE OR DELETE ON collective_activity_professionals
      FOR EACH ROW EXECUTE FUNCTION rota_append_only()';
    EXECUTE 'DROP TRIGGER IF EXISTS collective_activity_participants_reencryption_only ON collective_activity_participants';
    EXECUTE 'CREATE TRIGGER collective_activity_participants_reencryption_only BEFORE UPDATE OR DELETE ON collective_activity_participants
      FOR EACH ROW EXECUTE FUNCTION rota_reencryption_only(''altered_evaluation'', ''measurements'', ''smoking'')';
    FOREACH item IN ARRAY ARRAY['collective_activity_professionals', 'collective_activity_participants'] LOOP
      EXECUTE format('DROP TRIGGER IF EXISTS %I ON %I', item || '_child_guard', item);
      EXECUTE format('CREATE TRIGGER %I BEFORE INSERT ON %I FOR EACH ROW EXECUTE FUNCTION rota_collective_activity_child_guard()',
                     item || '_child_guard', item);
    END LOOP;
    FOREACH item IN ARRAY ARRAY['collective_activities', 'collective_activity_professionals', 'collective_activity_participants'] LOOP
      EXECUTE format('DROP TRIGGER IF EXISTS %I ON %I', item || '_append_only_truncate', item);
      EXECUTE format('CREATE TRIGGER %I BEFORE TRUNCATE ON %I FOR EACH STATEMENT EXECUTE FUNCTION rota_append_only()',
                     item || '_append_only_truncate', item);
    END LOOP;
  END IF;
END
$do$;

-- Módulo 24b (ADR 0052; plano, Task 5; contrato §1 e §13): aparelho de campo e
-- sincronização. O aparelho nunca é apagado e só muda `last_used_at` (livre) e as
-- colunas de revogação, de NULL a valor, juntas, uma vez; token_digest, user_id,
-- professional_id, name e created_at são imutáveis. O livro de idempotência e as
-- lápides são só acréscimo. A re-cifra de cidade não toca o aparelho (nenhuma
-- coluna cifrada), então não há exceção para ela. As colunas são lidas por
-- to_jsonb(NEW)/(OLD): este arquivo roda de novo em migrações antigas, em bancos
-- ainda sem elas.
CREATE OR REPLACE FUNCTION rota_field_device_guard() RETURNS trigger AS $fn$
DECLARE
  free text[] := ARRAY['last_used_at'];
  revocation text[] := ARRAY['revoked_at', 'revoked_by_user_id', 'revoked_reason'];
  old_row jsonb := to_jsonb(OLD);
  new_row jsonb := to_jsonb(NEW);
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'field_devices: DELETE refused';
  END IF;
  IF (new_row - free - revocation) IS DISTINCT FROM (old_row - free - revocation) THEN
    RAISE EXCEPTION 'field_devices: only last_used_at and the revocation columns change';
  END IF;
  IF (new_row - free) = (old_row - free) THEN
    RETURN NEW;
  END IF;
  IF old_row ->> 'revoked_at' IS NOT NULL THEN
    RAISE EXCEPTION 'field_devices: a device is revoked once';
  END IF;
  IF new_row ->> 'revoked_at' IS NULL OR new_row ->> 'revoked_reason' IS NULL THEN
    RAISE EXCEPTION 'field_devices: the revocation columns go from NULL to a value together';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

DO $do$
DECLARE
  item text;
BEGIN
  IF to_regclass('public.field_devices') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS field_devices_guard ON field_devices';
    EXECUTE 'CREATE TRIGGER field_devices_guard BEFORE UPDATE OR DELETE ON field_devices
      FOR EACH ROW EXECUTE FUNCTION rota_field_device_guard()';
    FOREACH item IN ARRAY ARRAY['field_sync_receipts', 'field_sync_tombstones'] LOOP
      EXECUTE format('DROP TRIGGER IF EXISTS %I ON %I', item || '_append_only', item);
      EXECUTE format('CREATE TRIGGER %I BEFORE UPDATE OR DELETE ON %I FOR EACH ROW EXECUTE FUNCTION rota_append_only()',
                     item || '_append_only', item);
    END LOOP;
    FOREACH item IN ARRAY ARRAY['field_devices', 'field_sync_receipts', 'field_sync_tombstones'] LOOP
      EXECUTE format('DROP TRIGGER IF EXISTS %I ON %I', item || '_append_only_truncate', item);
      EXECUTE format('CREATE TRIGGER %I BEFORE TRUNCATE ON %I FOR EACH STATEMENT EXECUTE FUNCTION rota_append_only()',
                     item || '_append_only_truncate', item);
    END LOOP;
  END IF;
END
$do$;

-- Módulo 35a — território (ADR 0054; plano, Task 2; contrato §1): quarteirões,
-- vizinhos, perfil do imóvel, cadência, ciclos, parâmetros e ajustes. Nenhuma
-- das sete aceita TRUNCATE, e só a cadência aceita DELETE (o PUT /cadences
-- troca a lista inteira; o quarteirão desativa; o resto muda no lugar). As versões dos parâmetros são só acréscimo (a vigente é a maior). O
-- par de vizinhos só se desfaz: ended_at de NULL a valor, uma vez; refazer é
-- linha nova (A-6). As colunas são lidas por to_jsonb(NEW)/(OLD): este arquivo
-- roda de novo em migrações antigas, em bancos ainda sem elas.
CREATE OR REPLACE FUNCTION rota_city_block_neighbor_guard() RETURNS trigger AS $fn$
DECLARE
  old_row jsonb := to_jsonb(OLD);
  new_row jsonb := to_jsonb(NEW);
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'city_block_neighbors: DELETE refused';
  END IF;
  IF (new_row - 'ended_at') IS DISTINCT FROM (old_row - 'ended_at') THEN
    RAISE EXCEPTION 'city_block_neighbors: only ended_at changes';
  END IF;
  IF old_row ->> 'ended_at' IS NOT NULL OR new_row ->> 'ended_at' IS NULL THEN
    RAISE EXCEPTION 'city_block_neighbors: ended_at goes from NULL to a value, once';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

DO $do$
DECLARE
  item text;
BEGIN
  IF to_regclass('public.city_blocks') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS city_blocks_no_delete ON city_blocks';
    EXECUTE 'CREATE TRIGGER city_blocks_no_delete BEFORE DELETE ON city_blocks
      FOR EACH ROW EXECUTE FUNCTION rota_no_delete()';
  END IF;
  IF to_regclass('public.city_block_neighbors') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS city_block_neighbors_guard ON city_block_neighbors';
    EXECUTE 'CREATE TRIGGER city_block_neighbors_guard BEFORE UPDATE OR DELETE ON city_block_neighbors
      FOR EACH ROW EXECUTE FUNCTION rota_city_block_neighbor_guard()';
  END IF;
  -- vector_cadences aceita DELETE: o PUT /cadences troca a lista inteira (§12;
  -- decisão do coordenador na Task 8). O TRUNCATE segue recusado. O DROP tira o
  -- trigger de bancos que já o tinham.
  IF to_regclass('public.vector_cadences') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS vector_cadences_no_delete ON vector_cadences';
  END IF;
  FOREACH item IN ARRAY ARRAY['household_vector_profiles', 'vector_cycles', 'vector_control_settings'] LOOP
    IF to_regclass('public.' || item) IS NOT NULL THEN
      EXECUTE format('DROP TRIGGER IF EXISTS %I ON %I', item || '_no_delete', item);
      EXECUTE format('CREATE TRIGGER %I BEFORE DELETE ON %I FOR EACH ROW EXECUTE FUNCTION rota_no_delete()',
                     item || '_no_delete', item);
    END IF;
  END LOOP;
  IF to_regclass('public.vector_parameter_versions') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS vector_parameter_versions_append_only ON vector_parameter_versions';
    EXECUTE 'CREATE TRIGGER vector_parameter_versions_append_only BEFORE UPDATE OR DELETE ON vector_parameter_versions
      FOR EACH ROW EXECUTE FUNCTION rota_append_only()';
  END IF;
  FOREACH item IN ARRAY ARRAY['city_blocks', 'city_block_neighbors', 'household_vector_profiles', 'vector_cadences',
                              'vector_cycles', 'vector_parameter_versions', 'vector_control_settings'] LOOP
    IF to_regclass('public.' || item) IS NOT NULL THEN
      EXECUTE format('DROP TRIGGER IF EXISTS %I ON %I', item || '_append_only_truncate', item);
      EXECUTE format('CREATE TRIGGER %I BEFORE TRUNCATE ON %I FOR EACH STATEMENT EXECUTE FUNCTION rota_append_only()',
                     item || '_append_only_truncate', item);
    END IF;
  END LOOP;
END
$do$;

-- Módulo 35a — inspeção (ADR 0054; plano, Task 3; contrato §1, §3, §4 e §9):
-- o boletim, os depósitos e as medidas são só acréscimo (a retirada da visita
-- não os muda: a visita retirada sai das leituras). O produto nunca some, e
-- unidade e carga ficam fixas depois do primeiro lote ou medida (o 409
-- product_in_use é do comando; aqui é o cinto). A amostra só recebe o
-- resultado: de NULL a valor sem nota; de valor a valor só com nota nova não
-- nula; nunca volta a NULL. A falta de estoque só recebe a conciliação, uma
-- vez. A re-cifra das notas passa antes de tudo. Nenhuma das seis aceita
-- DELETE nem TRUNCATE. As seis nascem juntas na 20261116900002 (com as colunas
-- lidas aqui); as funções só rodam com as tabelas já criadas.
CREATE OR REPLACE FUNCTION rota_vector_product_guard() RETURNS trigger AS $fn$
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'vector_products: DELETE refused';
  END IF;
  IF (NEW.unit, NEW.charge_size) IS DISTINCT FROM (OLD.unit, OLD.charge_size)
     AND (EXISTS (SELECT 1 FROM stock_lots WHERE vector_product_id = OLD.id)
          OR EXISTS (SELECT 1 FROM vector_inspection_measures WHERE vector_product_id = OLD.id)) THEN
    RAISE EXCEPTION 'vector_products: unit and charge_size are fixed once the product is in use';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION rota_vector_sample_guard() RETURNS trigger AS $fn$
DECLARE
  moving text[] := ARRAY['examined_larvae', 'aegypti_larvae', 'albopictus_larvae', 'result_at', 'result_by_user_id',
                         'result_note', 'updated_at', 'version'];
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'vector_samples: DELETE refused';
  END IF;
  IF current_setting('rota.reencrypting', true) = 'on'
     AND (to_jsonb(NEW) - 'result_note') = (to_jsonb(OLD) - 'result_note') THEN
    RETURN NEW;
  END IF;
  IF (to_jsonb(NEW) - moving) IS DISTINCT FROM (to_jsonb(OLD) - moving) THEN
    RAISE EXCEPTION 'vector_samples: only the result changes';
  END IF;
  IF OLD.result_at IS NULL THEN
    IF NEW.result_note IS NOT NULL THEN
      RAISE EXCEPTION 'vector_samples: the first result has no note';
    END IF;
  ELSIF NEW.result_at IS NULL THEN
    RAISE EXCEPTION 'vector_samples: the result is never cleared';
  ELSIF NEW.result_note IS NULL OR NEW.result_note IS NOT DISTINCT FROM OLD.result_note THEN
    RAISE EXCEPTION 'vector_samples: correcting a result needs a new note';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION rota_vector_stock_shortfall_guard() RETURNS trigger AS $fn$
DECLARE
  moving text[] := ARRAY['reconciled_at', 'reconciled_by_user_id', 'reconciliation_note', 'updated_at', 'version'];
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'vector_stock_shortfalls: DELETE refused';
  END IF;
  IF current_setting('rota.reencrypting', true) = 'on'
     AND (to_jsonb(NEW) - 'reconciliation_note') = (to_jsonb(OLD) - 'reconciliation_note') THEN
    RETURN NEW;
  END IF;
  IF OLD.reconciled_at IS NOT NULL THEN
    RAISE EXCEPTION 'vector_stock_shortfalls: reconciled once';
  END IF;
  IF (to_jsonb(NEW) - moving) IS DISTINCT FROM (to_jsonb(OLD) - moving) OR NEW.reconciled_at IS NULL THEN
    RAISE EXCEPTION 'vector_stock_shortfalls: an open shortfall only receives the reconciliation';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

DO $do$
DECLARE
  item text;
BEGIN
  IF to_regclass('public.vector_products') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS vector_products_guard ON vector_products';
    EXECUTE 'CREATE TRIGGER vector_products_guard BEFORE UPDATE OR DELETE ON vector_products
      FOR EACH ROW EXECUTE FUNCTION rota_vector_product_guard()';
  END IF;
  FOREACH item IN ARRAY ARRAY['vector_inspections', 'vector_inspection_deposits', 'vector_inspection_measures'] LOOP
    IF to_regclass('public.' || item) IS NOT NULL THEN
      EXECUTE format('DROP TRIGGER IF EXISTS %I ON %I', item || '_append_only', item);
      EXECUTE format('CREATE TRIGGER %I BEFORE UPDATE OR DELETE ON %I FOR EACH ROW EXECUTE FUNCTION rota_append_only()',
                     item || '_append_only', item);
    END IF;
  END LOOP;
  IF to_regclass('public.vector_samples') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS vector_samples_guard ON vector_samples';
    EXECUTE 'CREATE TRIGGER vector_samples_guard BEFORE UPDATE OR DELETE ON vector_samples
      FOR EACH ROW EXECUTE FUNCTION rota_vector_sample_guard()';
  END IF;
  IF to_regclass('public.vector_stock_shortfalls') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS vector_stock_shortfalls_guard ON vector_stock_shortfalls';
    EXECUTE 'CREATE TRIGGER vector_stock_shortfalls_guard BEFORE UPDATE OR DELETE ON vector_stock_shortfalls
      FOR EACH ROW EXECUTE FUNCTION rota_vector_stock_shortfall_guard()';
  END IF;
  FOREACH item IN ARRAY ARRAY['vector_products', 'vector_inspections', 'vector_inspection_deposits', 'vector_inspection_measures',
                              'vector_samples', 'vector_stock_shortfalls'] LOOP
    IF to_regclass('public.' || item) IS NOT NULL THEN
      EXECUTE format('DROP TRIGGER IF EXISTS %I ON %I', item || '_append_only_truncate', item);
      EXECUTE format('CREATE TRIGGER %I BEFORE TRUNCATE ON %I FOR EACH STATEMENT EXECUTE FUNCTION rota_append_only()',
                     item || '_append_only_truncate', item);
    END IF;
  END LOOP;
END
$do$;

-- Módulo 35a — vigilância (ADR 0054; plano, Task 4; contrato §1, §6, §7 e §8):
-- ovitrampas, tarefas, LIRAa e bloqueio de transmissão. Nenhuma das onze aceita
-- TRUNCATE, e só estratos e quarteirões de estrato aceitam DELETE, com o
-- levantamento em draft (sem cascata: os quarteirões saem antes do estrato). A
-- ovitrampa retirada ou perdida nunca volta a ativa nem perde a data de
-- retirada. A leitura só recebe a coleta (de NULL a valor, uma vez)
-- e a contagem (de NULL a valor sem nota; corrigida só com nota nova não nula;
-- nunca volta a NULL). A tarefa só fecha, uma vez: open → done | dismissed. O
-- levantamento só anda draft → drawn → closed; os estratos e os quarteirões dos
-- estratos só mudam (ou nascem) com o levantamento em draft, e o quarteirão do
-- estrato leva o levantamento do estrato (A-7); o status do levantamento é lido
-- FOR SHARE (o sorteio, que trava o levantamento, espera quem edita o rascunho).
-- O item do sorteio só muda status (pending → inspected | substituted e de volta
-- a pending, quando a visita é retirada) e substitute_of_id, e nada depois do
-- levantamento fechado. O bloqueio só anda proposed →
-- active | dismissed e active → closed; o ativo só se encerra. O caso só muda
-- de bloqueio (o número é fixo, Q8). A área do bloqueio é só acréscimo. A
-- re-cifra das notas passa antes de tudo. As onze nascem juntas na
-- 20261116900003 (com as colunas lidas aqui); as funções só rodam com as
-- tabelas já criadas.
CREATE OR REPLACE FUNCTION rota_ovitrap_reading_guard() RETURNS trigger AS $fn$
DECLARE
  moving text[] := ARRAY['collected_on', 'condition', 'egg_count', 'counted_at', 'counted_by_user_id', 'count_note',
                         'updated_at', 'version'];
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'ovitrap_readings: DELETE refused';
  END IF;
  IF current_setting('rota.reencrypting', true) = 'on'
     AND (to_jsonb(NEW) - 'count_note') = (to_jsonb(OLD) - 'count_note') THEN
    RETURN NEW;
  END IF;
  IF (to_jsonb(NEW) - moving) IS DISTINCT FROM (to_jsonb(OLD) - moving) THEN
    RAISE EXCEPTION 'ovitrap_readings: only the collection and the count change';
  END IF;
  IF OLD.collected_on IS NOT NULL
     AND (NEW.collected_on, NEW.condition) IS DISTINCT FROM (OLD.collected_on, OLD.condition) THEN
    RAISE EXCEPTION 'ovitrap_readings: a reading is collected once';
  END IF;
  IF (NEW.egg_count, NEW.counted_at, NEW.counted_by_user_id, NEW.count_note)
     IS NOT DISTINCT FROM (OLD.egg_count, OLD.counted_at, OLD.counted_by_user_id, OLD.count_note) THEN
    RETURN NEW;
  END IF;
  IF OLD.egg_count IS NULL THEN
    IF NEW.count_note IS NOT NULL THEN
      RAISE EXCEPTION 'ovitrap_readings: the first count has no note';
    END IF;
  ELSIF NEW.egg_count IS NULL THEN
    RAISE EXCEPTION 'ovitrap_readings: the count is never cleared';
  ELSIF NEW.count_note IS NULL OR NEW.count_note IS NOT DISTINCT FROM OLD.count_note THEN
    RAISE EXCEPTION 'ovitrap_readings: correcting a count needs a new note';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION rota_vector_task_guard() RETURNS trigger AS $fn$
DECLARE
  moving text[] := ARRAY['state', 'closed_by_user_id', 'closed_note', 'updated_at', 'version'];
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'vector_tasks: DELETE refused';
  END IF;
  IF current_setting('rota.reencrypting', true) = 'on'
     AND (to_jsonb(NEW) - 'closed_note') = (to_jsonb(OLD) - 'closed_note') THEN
    RETURN NEW;
  END IF;
  IF OLD.state <> 'open' THEN
    RAISE EXCEPTION 'vector_tasks: a task is closed once';
  END IF;
  IF (to_jsonb(NEW) - moving) IS DISTINCT FROM (to_jsonb(OLD) - moving) OR NEW.state = 'open' THEN
    RAISE EXCEPTION 'vector_tasks: an open task only goes to done or dismissed';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION rota_liraa_survey_guard() RETURNS trigger AS $fn$
DECLARE
  closing text[] := ARRAY['status', 'closed_at', 'updated_at', 'version'];
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'liraa_surveys: DELETE refused';
  END IF;
  IF NEW.status IS DISTINCT FROM OLD.status
     AND NOT ((OLD.status = 'draft' AND NEW.status = 'drawn') OR (OLD.status = 'drawn' AND NEW.status = 'closed')) THEN
    RAISE EXCEPTION 'liraa_surveys: status goes draft -> drawn -> closed';
  END IF;
  IF OLD.status = 'closed' THEN
    RAISE EXCEPTION 'liraa_surveys: a closed survey never changes';
  END IF;
  IF OLD.status = 'drawn' AND (to_jsonb(NEW) - closing) IS DISTINCT FROM (to_jsonb(OLD) - closing) THEN
    RAISE EXCEPTION 'liraa_surveys: a drawn survey only closes';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION rota_liraa_stratum_guard() RETURNS trigger AS $fn$
DECLARE
  survey_status text;
BEGIN
  IF TG_OP = 'DELETE' THEN
    SELECT status INTO survey_status FROM liraa_surveys WHERE id = OLD.liraa_survey_id FOR SHARE;
    IF survey_status IS DISTINCT FROM 'draft' THEN
      RAISE EXCEPTION 'liraa_strata: DELETE refused outside a draft survey';
    END IF;
    RETURN OLD;
  END IF;
  IF TG_OP = 'UPDATE' AND NEW.liraa_survey_id IS DISTINCT FROM OLD.liraa_survey_id THEN
    RAISE EXCEPTION 'liraa_strata: the survey is fixed';
  END IF;
  SELECT status INTO survey_status FROM liraa_surveys WHERE id = NEW.liraa_survey_id FOR SHARE;
  IF survey_status IS DISTINCT FROM 'draft' THEN
    RAISE EXCEPTION 'liraa_strata: strata change only while the survey is a draft';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION rota_liraa_stratum_block_guard() RETURNS trigger AS $fn$
DECLARE
  survey_status text;
BEGIN
  IF TG_OP = 'DELETE' THEN
    SELECT status INTO survey_status FROM liraa_surveys WHERE id = OLD.liraa_survey_id FOR SHARE;
    IF survey_status IS DISTINCT FROM 'draft' THEN
      RAISE EXCEPTION 'liraa_stratum_blocks: DELETE refused outside a draft survey';
    END IF;
    RETURN OLD;
  END IF;
  IF TG_OP = 'UPDATE' AND NEW.liraa_survey_id IS DISTINCT FROM OLD.liraa_survey_id THEN
    RAISE EXCEPTION 'liraa_stratum_blocks: the survey is fixed';
  END IF;
  IF NEW.liraa_survey_id IS DISTINCT FROM (SELECT liraa_survey_id FROM liraa_strata WHERE id = NEW.liraa_stratum_id) THEN
    RAISE EXCEPTION 'liraa_stratum_blocks: liraa_survey_id differs from the stratum';
  END IF;
  SELECT status INTO survey_status FROM liraa_surveys WHERE id = NEW.liraa_survey_id FOR SHARE;
  IF survey_status IS DISTINCT FROM 'draft' THEN
    RAISE EXCEPTION 'liraa_stratum_blocks: blocks change only while the survey is a draft';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION rota_liraa_draw_item_guard() RETURNS trigger AS $fn$
DECLARE
  moving text[] := ARRAY['status', 'substitute_of_id', 'updated_at', 'version'];
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'liraa_draw_items: DELETE refused';
  END IF;
  IF (SELECT v.status FROM liraa_strata s JOIN liraa_surveys v ON v.id = s.liraa_survey_id WHERE s.id = OLD.liraa_stratum_id) = 'closed' THEN
    RAISE EXCEPTION 'liraa_draw_items: a closed survey never changes';
  END IF;
  IF (to_jsonb(NEW) - moving) IS DISTINCT FROM (to_jsonb(OLD) - moving) THEN
    RAISE EXCEPTION 'liraa_draw_items: only status and substitute_of_id change';
  END IF;
  IF NEW.status IS DISTINCT FROM OLD.status
     AND NOT ((OLD.status = 'pending' AND NEW.status IN ('inspected', 'substituted'))
              OR (OLD.status IN ('inspected', 'substituted') AND NEW.status = 'pending')) THEN
    RAISE EXCEPTION 'liraa_draw_items: status goes pending -> inspected | substituted and back to pending';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION rota_ovitrap_guard() RETURNS trigger AS $fn$
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'ovitraps: DELETE refused';
  END IF;
  IF OLD.status IN ('removed', 'lost') AND NEW.status = 'active' THEN
    RAISE EXCEPTION 'ovitraps: a removed or lost ovitrap never becomes active again';
  END IF;
  IF OLD.removed_on IS NOT NULL AND NEW.removed_on IS NULL THEN
    RAISE EXCEPTION 'ovitraps: removed_on is never cleared';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION rota_transmission_block_guard() RETURNS trigger AS $fn$
DECLARE
  closing text[] := ARRAY['status', 'closed_at', 'updated_at', 'version'];
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'transmission_blocks: DELETE refused';
  END IF;
  IF current_setting('rota.reencrypting', true) = 'on'
     AND (to_jsonb(NEW) - 'dismissed_reason') = (to_jsonb(OLD) - 'dismissed_reason') THEN
    RETURN NEW;
  END IF;
  IF NEW.status IS DISTINCT FROM OLD.status
     AND NOT ((OLD.status = 'proposed' AND NEW.status IN ('active', 'dismissed')) OR (OLD.status = 'active' AND NEW.status = 'closed')) THEN
    RAISE EXCEPTION 'transmission_blocks: status goes proposed -> active | dismissed and active -> closed';
  END IF;
  IF OLD.status IN ('closed', 'dismissed') THEN
    RAISE EXCEPTION 'transmission_blocks: a closed or dismissed block never changes';
  END IF;
  IF OLD.status = 'active' AND (to_jsonb(NEW) - closing) IS DISTINCT FROM (to_jsonb(OLD) - closing) THEN
    RAISE EXCEPTION 'transmission_blocks: an active block only closes';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

-- Q26(2): o mover grava quem moveu (added_by job -> user, só no mesmo UPDATE
-- que troca o bloqueio); nada mais muda, e o número fica.
CREATE OR REPLACE FUNCTION rota_transmission_block_case_guard() RETURNS trigger AS $fn$
DECLARE
  moving text[] := ARRAY['transmission_block_id', 'added_by', 'updated_at', 'version'];
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'transmission_block_cases: DELETE refused';
  END IF;
  IF (to_jsonb(NEW) - moving) IS DISTINCT FROM (to_jsonb(OLD) - moving) THEN
    RAISE EXCEPTION 'transmission_block_cases: a case only moves to another block';
  END IF;
  IF (to_jsonb(NEW) ->> 'added_by') IS DISTINCT FROM (to_jsonb(OLD) ->> 'added_by')
     AND NOT ((to_jsonb(OLD) ->> 'added_by') = 'job' AND (to_jsonb(NEW) ->> 'added_by') = 'user'
              AND NEW.transmission_block_id IS DISTINCT FROM OLD.transmission_block_id) THEN
    RAISE EXCEPTION 'transmission_block_cases: added_by only goes job -> user in a move';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

DO $do$
DECLARE
  item text;
BEGIN
  IF to_regclass('public.ovitraps') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS ovitraps_guard ON ovitraps';
    EXECUTE 'CREATE TRIGGER ovitraps_guard BEFORE UPDATE OR DELETE ON ovitraps
      FOR EACH ROW EXECUTE FUNCTION rota_ovitrap_guard()';
  END IF;
  IF to_regclass('public.ovitrap_readings') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS ovitrap_readings_guard ON ovitrap_readings';
    EXECUTE 'CREATE TRIGGER ovitrap_readings_guard BEFORE UPDATE OR DELETE ON ovitrap_readings
      FOR EACH ROW EXECUTE FUNCTION rota_ovitrap_reading_guard()';
  END IF;
  IF to_regclass('public.vector_tasks') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS vector_tasks_guard ON vector_tasks';
    EXECUTE 'CREATE TRIGGER vector_tasks_guard BEFORE UPDATE OR DELETE ON vector_tasks
      FOR EACH ROW EXECUTE FUNCTION rota_vector_task_guard()';
  END IF;
  IF to_regclass('public.liraa_surveys') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS liraa_surveys_guard ON liraa_surveys';
    EXECUTE 'CREATE TRIGGER liraa_surveys_guard BEFORE UPDATE OR DELETE ON liraa_surveys
      FOR EACH ROW EXECUTE FUNCTION rota_liraa_survey_guard()';
  END IF;
  IF to_regclass('public.liraa_strata') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS liraa_strata_guard ON liraa_strata';
    EXECUTE 'CREATE TRIGGER liraa_strata_guard BEFORE INSERT OR UPDATE OR DELETE ON liraa_strata
      FOR EACH ROW EXECUTE FUNCTION rota_liraa_stratum_guard()';
  END IF;
  IF to_regclass('public.liraa_stratum_blocks') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS liraa_stratum_blocks_guard ON liraa_stratum_blocks';
    EXECUTE 'CREATE TRIGGER liraa_stratum_blocks_guard BEFORE INSERT OR UPDATE OR DELETE ON liraa_stratum_blocks
      FOR EACH ROW EXECUTE FUNCTION rota_liraa_stratum_block_guard()';
  END IF;
  IF to_regclass('public.liraa_draw_items') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS liraa_draw_items_guard ON liraa_draw_items';
    EXECUTE 'CREATE TRIGGER liraa_draw_items_guard BEFORE UPDATE OR DELETE ON liraa_draw_items
      FOR EACH ROW EXECUTE FUNCTION rota_liraa_draw_item_guard()';
  END IF;
  IF to_regclass('public.transmission_blocks') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS transmission_blocks_guard ON transmission_blocks';
    EXECUTE 'CREATE TRIGGER transmission_blocks_guard BEFORE UPDATE OR DELETE ON transmission_blocks
      FOR EACH ROW EXECUTE FUNCTION rota_transmission_block_guard()';
  END IF;
  IF to_regclass('public.transmission_block_cases') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS transmission_block_cases_guard ON transmission_block_cases';
    EXECUTE 'CREATE TRIGGER transmission_block_cases_guard BEFORE UPDATE OR DELETE ON transmission_block_cases
      FOR EACH ROW EXECUTE FUNCTION rota_transmission_block_case_guard()';
  END IF;
  IF to_regclass('public.transmission_block_areas') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS transmission_block_areas_append_only ON transmission_block_areas';
    EXECUTE 'CREATE TRIGGER transmission_block_areas_append_only BEFORE UPDATE OR DELETE ON transmission_block_areas
      FOR EACH ROW EXECUTE FUNCTION rota_append_only()';
  END IF;
  IF to_regclass('public.transmission_block_cycles') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS transmission_block_cycles_no_delete ON transmission_block_cycles';
    EXECUTE 'CREATE TRIGGER transmission_block_cycles_no_delete BEFORE DELETE ON transmission_block_cycles
      FOR EACH ROW EXECUTE FUNCTION rota_no_delete()';
  END IF;
  FOREACH item IN ARRAY ARRAY['ovitraps', 'ovitrap_readings', 'vector_tasks', 'liraa_surveys', 'liraa_strata',
                              'liraa_stratum_blocks', 'liraa_draw_items', 'transmission_blocks', 'transmission_block_areas',
                              'transmission_block_cases', 'transmission_block_cycles'] LOOP
    IF to_regclass('public.' || item) IS NOT NULL THEN
      EXECUTE format('DROP TRIGGER IF EXISTS %I ON %I', item || '_append_only_truncate', item);
      EXECUTE format('CREATE TRIGGER %I BEFORE TRUNCATE ON %I FOR EACH STATEMENT EXECUTE FUNCTION rota_append_only()',
                     item || '_append_only_truncate', item);
    END IF;
  END LOOP;
END
$do$;

-- Módulo 35b — fundação (ADR 0054; plano, Task 2; contrato §1, §2 e §9): o
-- animal e os parâmetros. O animal nunca some (DELETE e TRUNCATE recusados); a
-- situação (Q31) vai de active a missing, transferred ou deceased; de missing
-- volta a active ou vai a deceased; transferred e deceased são finais (a linha
-- não muda mais); castrado nunca volta a não castrado. A re-cifra do
-- microchip (determinístico) passa antes de tudo. As versões dos parâmetros
-- são só acréscimo (a vigente é a maior). As colunas são lidas por
-- to_jsonb(NEW)/(OLD): este arquivo roda de novo em migrações antigas; a
-- função só roda com a tabela já criada (as duas nascem na 20261123900001).
CREATE OR REPLACE FUNCTION rota_animal_guard() RETURNS trigger AS $fn$
DECLARE
  old_row jsonb := to_jsonb(OLD);
  new_row jsonb := to_jsonb(NEW);
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'animals: DELETE refused';
  END IF;
  IF current_setting('rota.reencrypting', true) = 'on' AND (new_row - 'microchip') = (old_row - 'microchip') THEN
    RETURN NEW;
  END IF;
  IF (old_row ->> 'status') IN ('transferred', 'deceased') THEN
    RAISE EXCEPTION 'animals: % is final', old_row ->> 'status';
  END IF;
  IF (old_row ->> 'status') = 'missing' AND (new_row ->> 'status') NOT IN ('missing', 'active', 'deceased') THEN
    RAISE EXCEPTION 'animals: missing only goes back to active or to deceased';
  END IF;
  IF (old_row ->> 'neutered')::boolean AND NOT (new_row ->> 'neutered')::boolean THEN
    RAISE EXCEPTION 'animals: neutered never goes back to false';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

DO $do$
DECLARE
  item text;
BEGIN
  IF to_regclass('public.animals') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS animals_guard ON animals';
    EXECUTE 'CREATE TRIGGER animals_guard BEFORE UPDATE OR DELETE ON animals
      FOR EACH ROW EXECUTE FUNCTION rota_animal_guard()';
  END IF;
  IF to_regclass('public.zoonoses_parameter_versions') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS zoonoses_parameter_versions_append_only ON zoonoses_parameter_versions';
    EXECUTE 'CREATE TRIGGER zoonoses_parameter_versions_append_only BEFORE UPDATE OR DELETE ON zoonoses_parameter_versions
      FOR EACH ROW EXECUTE FUNCTION rota_append_only()';
  END IF;
  FOREACH item IN ARRAY ARRAY['animals', 'zoonoses_parameter_versions'] LOOP
    IF to_regclass('public.' || item) IS NOT NULL THEN
      EXECUTE format('DROP TRIGGER IF EXISTS %I ON %I', item || '_append_only_truncate', item);
      EXECUTE format('CREATE TRIGGER %I BEFORE TRUNCATE ON %I FOR EACH STATEMENT EXECUTE FUNCTION rota_append_only()',
                     item || '_append_only_truncate', item);
    END IF;
  END LOOP;
END
$do$;

-- Módulo 35b — vacinação (ADR 0054; plano, Task 3; contrato §1 e §3): a
-- campanha, a dose e a coleira nunca somem (DELETE e TRUNCATE recusados). A
-- etapa da campanha só anda planned → open → closed (sem voltar nem pular de
-- closed). A dose é imutável fora da anulação, de NULL a valor, uma vez
-- (molde do rota_immunization_guard), e do lote da baixa (stock_lot_id), de
-- NULL a valor, uma vez, e só na dose ainda não anulada: o comando grava a
-- dose, baixa o estoque e anota o lote do movimento; na falta o lote fica
-- NULL (contrato §1/§3). A re-cifra
-- da nota adversa e do motivo da anulação passa antes das outras regras. A coleira só muda na retirada
-- (removed_on e removal_reason, de NULL a valor, uma vez). As colunas são
-- lidas por to_jsonb: este arquivo roda de novo em migrações antigas, e a
-- função só roda com a tabela já criada (as três nascem na 20261123900002).
CREATE OR REPLACE FUNCTION rota_rabies_campaign_guard() RETURNS trigger AS $fn$
DECLARE
  old_stage text := to_jsonb(OLD) ->> 'stage';
  new_stage text := to_jsonb(NEW) ->> 'stage';
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'rabies_campaigns: DELETE refused';
  END IF;
  IF new_stage IS DISTINCT FROM old_stage
     AND NOT ((old_stage = 'planned' AND new_stage = 'open') OR (old_stage = 'open' AND new_stage = 'closed')) THEN
    RAISE EXCEPTION 'rabies_campaigns: the stage only goes planned → open → closed';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION rota_rabies_vaccination_guard() RETURNS trigger AS $fn$
DECLARE
  moving text[] := ARRAY['cancelled_at', 'cancel_reason', 'stock_lot_id'];
  encrypted text[] := ARRAY['adverse_note', 'cancel_reason'];
  old_lot text := to_jsonb(OLD) ->> 'stock_lot_id';
  new_lot text := to_jsonb(NEW) ->> 'stock_lot_id';
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'rabies_vaccinations: DELETE refused';
  END IF;
  IF current_setting('rota.reencrypting', true) = 'on' AND (to_jsonb(NEW) - encrypted) = (to_jsonb(OLD) - encrypted) THEN
    RETURN NEW;
  END IF;
  IF (to_jsonb(NEW) - moving) IS DISTINCT FROM (to_jsonb(OLD) - moving) THEN
    RAISE EXCEPTION 'rabies_vaccinations: only cancelled_at, cancel_reason and stock_lot_id change';
  END IF;
  IF new_lot IS DISTINCT FROM old_lot THEN
    IF old_lot IS NOT NULL OR new_lot IS NULL THEN
      RAISE EXCEPTION 'rabies_vaccinations: the stock lot is set once';
    END IF;
    IF (to_jsonb(OLD) ->> 'cancelled_at') IS NOT NULL THEN
      RAISE EXCEPTION 'rabies_vaccinations: a cancelled dose takes no stock lot';
    END IF;
  END IF;
  IF (to_jsonb(NEW) ->> 'cancelled_at', to_jsonb(NEW) ->> 'cancel_reason')
       IS DISTINCT FROM (to_jsonb(OLD) ->> 'cancelled_at', to_jsonb(OLD) ->> 'cancel_reason')
     AND ((to_jsonb(OLD) ->> 'cancelled_at') IS NOT NULL OR (to_jsonb(NEW) ->> 'cancelled_at') IS NULL) THEN
    RAISE EXCEPTION 'rabies_vaccinations: a dose is cancelled once';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION rota_collar_guard() RETURNS trigger AS $fn$
DECLARE
  moving text[] := ARRAY['removed_on', 'removal_reason'];
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'collars: DELETE refused';
  END IF;
  IF (to_jsonb(NEW) - moving) IS DISTINCT FROM (to_jsonb(OLD) - moving) THEN
    RAISE EXCEPTION 'collars: only removed_on and removal_reason change';
  END IF;
  IF (to_jsonb(OLD) ->> 'removed_on') IS NOT NULL OR (to_jsonb(NEW) ->> 'removed_on') IS NULL THEN
    RAISE EXCEPTION 'collars: a collar is removed once';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

DO $do$
DECLARE
  item text;
BEGIN
  IF to_regclass('public.rabies_campaigns') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS rabies_campaigns_guard ON rabies_campaigns';
    EXECUTE 'CREATE TRIGGER rabies_campaigns_guard BEFORE UPDATE OR DELETE ON rabies_campaigns
      FOR EACH ROW EXECUTE FUNCTION rota_rabies_campaign_guard()';
  END IF;
  IF to_regclass('public.rabies_vaccinations') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS rabies_vaccinations_guard ON rabies_vaccinations';
    EXECUTE 'CREATE TRIGGER rabies_vaccinations_guard BEFORE UPDATE OR DELETE ON rabies_vaccinations
      FOR EACH ROW EXECUTE FUNCTION rota_rabies_vaccination_guard()';
  END IF;
  IF to_regclass('public.collars') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS collars_guard ON collars';
    EXECUTE 'CREATE TRIGGER collars_guard BEFORE UPDATE OR DELETE ON collars
      FOR EACH ROW EXECUTE FUNCTION rota_collar_guard()';
  END IF;
  FOREACH item IN ARRAY ARRAY['rabies_campaigns', 'rabies_vaccinations', 'collars'] LOOP
    IF to_regclass('public.' || item) IS NOT NULL THEN
      EXECUTE format('DROP TRIGGER IF EXISTS %I ON %I', item || '_append_only_truncate', item);
      EXECUTE format('CREATE TRIGGER %I BEFORE TRUNCATE ON %I FOR EACH STATEMENT EXECUTE FUNCTION rota_append_only()',
                     item || '_append_only_truncate', item);
    END IF;
  END LOOP;
END
$do$;

-- Módulo 35b — cuidado (ADR 0054; plano, Task 4; contrato §1, §4–§7, Q16,
-- Q18): a demanda, a observação do agressor, o inquérito, o exame, o desfecho
-- do cão, a estada, a castração e a eutanásia nunca somem (DELETE e TRUNCATE
-- recusados). A eutanásia, a castração e o desfecho são só acréscimo
-- (rota_reencryption_only: UPDATE recusado, salvo a re-cifra da nota). A
-- demanda só anda para a frente (open → scheduled → inspected → closed). A
-- observação só vai de open a closed, uma vez (depois, só o animal_id
-- pode ser ligado, de NULL a valor, uma vez; nunca muda depois), e place só
-- muda enquanto open. O inquérito só anda
-- draft → open → closed. A estada só muda na saída (exit_kind, exited_on e
-- adopter_patient_id, de NULL a valor, uma vez). A re-cifra da nota da
-- inspeção e da observação passa antes das outras regras. As colunas são
-- lidas por to_jsonb: este arquivo roda de novo em migrações antigas, e a
-- função só roda com a tabela já criada (as oito nascem na 20261123900003).
CREATE OR REPLACE FUNCTION rota_zoonoses_demand_guard() RETURNS trigger AS $fn$
DECLARE
  old_row jsonb := to_jsonb(OLD);
  new_row jsonb := to_jsonb(NEW);
  states text[] := ARRAY['open', 'scheduled', 'inspected', 'closed'];
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'zoonoses_demands: DELETE refused';
  END IF;
  IF current_setting('rota.reencrypting', true) = 'on' AND (new_row - 'inspection_note') = (old_row - 'inspection_note') THEN
    RETURN NEW;
  END IF;
  IF array_position(states, new_row ->> 'state') < array_position(states, old_row ->> 'state') THEN
    RAISE EXCEPTION 'zoonoses_demands: the state never goes back';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION rota_bite_observation_guard() RETURNS trigger AS $fn$
DECLARE
  old_row jsonb := to_jsonb(OLD);
  new_row jsonb := to_jsonb(NEW);
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'bite_observations: DELETE refused';
  END IF;
  IF current_setting('rota.reencrypting', true) = 'on' AND (new_row - 'outcome_note') = (old_row - 'outcome_note') THEN
    RETURN NEW;
  END IF;
  IF (old_row ->> 'animal_id') IS NOT NULL AND (new_row ->> 'animal_id') IS DISTINCT FROM (old_row ->> 'animal_id') THEN
    RAISE EXCEPTION 'bite_observations: animal_id never changes once set';
  END IF;
  IF (old_row ->> 'state') = 'closed' THEN
    -- Contrato §5: o animal pode ser ligado a qualquer momento (de NULL a valor, uma vez); o resto fica congelado.
    IF (old_row ->> 'animal_id') IS NOT NULL OR (new_row ->> 'animal_id') IS NULL
       OR (new_row - ARRAY['animal_id', 'version', 'updated_at']) IS DISTINCT FROM (old_row - ARRAY['animal_id', 'version', 'updated_at']) THEN
      RAISE EXCEPTION 'bite_observations: a closed observation never changes';
    END IF;
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION rota_leish_survey_guard() RETURNS trigger AS $fn$
DECLARE
  old_stage text := to_jsonb(OLD) ->> 'stage';
  new_stage text := to_jsonb(NEW) ->> 'stage';
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'leish_surveys: DELETE refused';
  END IF;
  IF new_stage IS DISTINCT FROM old_stage
     AND NOT ((old_stage = 'draft' AND new_stage = 'open') OR (old_stage = 'open' AND new_stage = 'closed')) THEN
    RAISE EXCEPTION 'leish_surveys: the stage only goes draft → open → closed';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION rota_shelter_stay_guard() RETURNS trigger AS $fn$
DECLARE
  moving text[] := ARRAY['exit_kind', 'exited_on', 'adopter_patient_id', 'version', 'updated_at'];
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'shelter_stays: DELETE refused';
  END IF;
  IF (to_jsonb(NEW) - moving) IS DISTINCT FROM (to_jsonb(OLD) - moving) THEN
    RAISE EXCEPTION 'shelter_stays: only the exit changes';
  END IF;
  IF (to_jsonb(OLD) ->> 'exited_on') IS NOT NULL THEN
    RAISE EXCEPTION 'shelter_stays: a stay is closed once';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

DO $do$
DECLARE
  item text;
BEGIN
  IF to_regclass('public.zoonoses_demands') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS zoonoses_demands_guard ON zoonoses_demands';
    EXECUTE 'CREATE TRIGGER zoonoses_demands_guard BEFORE UPDATE OR DELETE ON zoonoses_demands
      FOR EACH ROW EXECUTE FUNCTION rota_zoonoses_demand_guard()';
  END IF;
  IF to_regclass('public.bite_observations') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS bite_observations_guard ON bite_observations';
    EXECUTE 'CREATE TRIGGER bite_observations_guard BEFORE UPDATE OR DELETE ON bite_observations
      FOR EACH ROW EXECUTE FUNCTION rota_bite_observation_guard()';
  END IF;
  IF to_regclass('public.leish_surveys') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS leish_surveys_guard ON leish_surveys';
    EXECUTE 'CREATE TRIGGER leish_surveys_guard BEFORE UPDATE OR DELETE ON leish_surveys
      FOR EACH ROW EXECUTE FUNCTION rota_leish_survey_guard()';
  END IF;
  IF to_regclass('public.shelter_stays') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS shelter_stays_guard ON shelter_stays';
    EXECUTE 'CREATE TRIGGER shelter_stays_guard BEFORE UPDATE OR DELETE ON shelter_stays
      FOR EACH ROW EXECUTE FUNCTION rota_shelter_stay_guard()';
  END IF;
  IF to_regclass('public.euthanasias') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS euthanasias_reencryption_only ON euthanasias';
    EXECUTE 'CREATE TRIGGER euthanasias_reencryption_only BEFORE UPDATE OR DELETE ON euthanasias
      FOR EACH ROW EXECUTE FUNCTION rota_reencryption_only(''reason_note'')';
  END IF;
  IF to_regclass('public.leish_dog_outcomes') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS leish_dog_outcomes_reencryption_only ON leish_dog_outcomes';
    EXECUTE 'CREATE TRIGGER leish_dog_outcomes_reencryption_only BEFORE UPDATE OR DELETE ON leish_dog_outcomes
      FOR EACH ROW EXECUTE FUNCTION rota_reencryption_only(''note'')';
  END IF;
  IF to_regclass('public.neuterings') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS neuterings_append_only ON neuterings';
    EXECUTE 'CREATE TRIGGER neuterings_append_only BEFORE UPDATE OR DELETE ON neuterings
      FOR EACH ROW EXECUTE FUNCTION rota_append_only()';
  END IF;
  FOREACH item IN ARRAY ARRAY['zoonoses_demands', 'bite_observations', 'leish_surveys', 'leish_tests', 'leish_dog_outcomes',
                              'shelter_stays', 'neuterings', 'euthanasias'] LOOP
    IF to_regclass('public.' || item) IS NOT NULL THEN
      EXECUTE format('DROP TRIGGER IF EXISTS %I ON %I', item || '_append_only_truncate', item);
      EXECUTE format('CREATE TRIGGER %I BEFORE TRUNCATE ON %I FOR EACH STATEMENT EXECUTE FUNCTION rota_append_only()',
                     item || '_append_only_truncate', item);
    END IF;
  END LOOP;
  IF to_regclass('public.leish_tests') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS leish_tests_no_delete ON leish_tests';
    EXECUTE 'CREATE TRIGGER leish_tests_no_delete BEFORE DELETE ON leish_tests
      FOR EACH ROW EXECUTE FUNCTION rota_append_only()';
  END IF;
END
$do$;

-- Módulo 35b — app de campo (ADR 0054; plano, Task 17; contrato §11, Q21): as
-- lápides `out_of_scope` do download (field_sync_tombstones), uma por
-- microárea afetada, com o relógio da gravação (clock_timestamp, como o
-- created_at que o Rails grava; o fluxo do FieldSync::Changes corta em
-- agora − 2 s). Generosas de propósito: o fluxo tira a lápide de quem
-- continua no escopo do aparelho (o animal active de domicílio do escopo; o
-- inquérito open com domicílio ativo do escopo nos quarteirões), então basta
-- gravar sempre que algo PODE ter saído:
--   - animal active com domicílio que deixa active ou muda de domicílio → a
--     microárea do domicílio de antes;
--   - domicílio que muda de microárea → os animais active dele e os
--     inquéritos open do quarteirão do perfil, na microárea de antes; que fica
--     inativo → os inquéritos, na microárea dele;
--   - perfil do imóvel que muda de quarteirão (ou some) → os inquéritos open
--     do quarteirão de antes, na microárea do domicílio;
--   - inquérito que deixa open → cada microárea com domicílio ativo com
--     perfil nos quarteirões dele.
-- Só ids: nunca dado do cidadão. Cada trigger só nasce com as tabelas criadas.
CREATE OR REPLACE FUNCTION rota_field_tombstone_animal() RETURNS trigger AS $fn$
BEGIN
  IF OLD.status = 'active' AND OLD.household_id IS NOT NULL
     AND (NEW.status <> 'active' OR NEW.household_id IS DISTINCT FROM OLD.household_id) THEN
    INSERT INTO field_sync_tombstones (entity_type, entity_id, micro_area_id, reason, created_at)
    SELECT 'animal', OLD.id, h.micro_area_id, 'out_of_scope', clock_timestamp() FROM households h WHERE h.id = OLD.household_id;
  END IF;
  RETURN NULL;
END;
$fn$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION rota_field_tombstone_household() RETURNS trigger AS $fn$
BEGIN
  IF NEW.micro_area_id IS DISTINCT FROM OLD.micro_area_id THEN
    INSERT INTO field_sync_tombstones (entity_type, entity_id, micro_area_id, reason, created_at)
    SELECT 'animal', a.id, OLD.micro_area_id, 'out_of_scope', clock_timestamp()
      FROM animals a WHERE a.household_id = OLD.id AND a.status = 'active';
  END IF;
  IF NEW.micro_area_id IS DISTINCT FROM OLD.micro_area_id OR (OLD.status = 'active' AND NEW.status <> 'active') THEN
    INSERT INTO field_sync_tombstones (entity_type, entity_id, micro_area_id, reason, created_at)
    SELECT 'leish_survey', s.id, OLD.micro_area_id, 'out_of_scope', clock_timestamp()
      FROM household_vector_profiles p JOIN leish_surveys s ON s.stage = 'open' AND p.city_block_id = ANY(s.city_block_ids)
     WHERE p.household_id = OLD.id;
  END IF;
  RETURN NULL;
END;
$fn$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION rota_field_tombstone_profile() RETURNS trigger AS $fn$
BEGIN
  IF OLD.city_block_id IS NOT NULL AND (TG_OP = 'DELETE' OR NEW.city_block_id IS DISTINCT FROM OLD.city_block_id) THEN
    INSERT INTO field_sync_tombstones (entity_type, entity_id, micro_area_id, reason, created_at)
    SELECT 'leish_survey', s.id, h.micro_area_id, 'out_of_scope', clock_timestamp()
      FROM households h JOIN leish_surveys s ON s.stage = 'open' AND OLD.city_block_id = ANY(s.city_block_ids)
     WHERE h.id = OLD.household_id;
  END IF;
  RETURN NULL;
END;
$fn$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION rota_field_tombstone_leish_survey() RETURNS trigger AS $fn$
BEGIN
  IF OLD.stage = 'open' AND NEW.stage <> 'open' THEN
    INSERT INTO field_sync_tombstones (entity_type, entity_id, micro_area_id, reason, created_at)
    SELECT 'leish_survey', NEW.id, areas.micro_area_id, 'out_of_scope', clock_timestamp()
      FROM (SELECT DISTINCT h.micro_area_id FROM household_vector_profiles p JOIN households h ON h.id = p.household_id
             WHERE p.city_block_id = ANY(NEW.city_block_ids) AND h.status = 'active') areas;
  END IF;
  RETURN NULL;
END;
$fn$ LANGUAGE plpgsql;

DO $do$
BEGIN
  IF to_regclass('public.animals') IS NOT NULL AND to_regclass('public.field_sync_tombstones') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS animals_field_tombstone ON animals';
    EXECUTE 'CREATE TRIGGER animals_field_tombstone AFTER UPDATE OF status, household_id ON animals
      FOR EACH ROW EXECUTE FUNCTION rota_field_tombstone_animal()';
  END IF;
  IF to_regclass('public.leish_surveys') IS NOT NULL AND to_regclass('public.household_vector_profiles') IS NOT NULL
     AND to_regclass('public.animals') IS NOT NULL AND to_regclass('public.field_sync_tombstones') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS households_field_tombstone ON households';
    EXECUTE 'CREATE TRIGGER households_field_tombstone AFTER UPDATE OF micro_area_id, status ON households
      FOR EACH ROW EXECUTE FUNCTION rota_field_tombstone_household()';
    EXECUTE 'DROP TRIGGER IF EXISTS household_vector_profiles_field_tombstone ON household_vector_profiles';
    EXECUTE 'CREATE TRIGGER household_vector_profiles_field_tombstone AFTER UPDATE OF city_block_id OR DELETE ON household_vector_profiles
      FOR EACH ROW EXECUTE FUNCTION rota_field_tombstone_profile()';
    EXECUTE 'DROP TRIGGER IF EXISTS leish_surveys_field_tombstone ON leish_surveys';
    EXECUTE 'CREATE TRIGGER leish_surveys_field_tombstone AFTER UPDATE OF stage ON leish_surveys
      FOR EACH ROW EXECUTE FUNCTION rota_field_tombstone_leish_survey()';
  END IF;
END
$do$;

-- Módulo 27b (BNAFAR; Q7, Q15, Q16): o lote deixa de ser só acréscimo. O
-- UPDATE sobe bnafar_version em 1 e só completa os dados BNAFAR (de NULL a
-- valor; ium de NULL a lista; manufacturer_international de false a true com o
-- CNPJ nulo, e então o nome do fabricante, de NULL a valor, no mesmo UPDATE),
-- mais a troca do preço unitário. O resto do lote nunca muda e o lote nunca
-- some. O TRUNCATE segue recusado (stock_lots_append_only_truncate). O bloco só
-- vale quando a coluna existe (o arquivo roda em migrações antigas).
CREATE OR REPLACE FUNCTION rota_stock_lot_bnafar_guard() RETURNS trigger AS $fn$
DECLARE
  bnafar_keys text[] := ARRAY['unit_price_cents', 'manufacturer_cnpj', 'manufacturer_international', 'manufacturer',
                              'anvisa_registration', 'health_program', 'ium', 'ampp_code', 'bnafar_version'];
  becomes_international boolean;
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION '% is append-only: DELETE refused', TG_TABLE_NAME;
  END IF;
  IF NEW.bnafar_version IS DISTINCT FROM OLD.bnafar_version + 1 THEN
    RAISE EXCEPTION '% is append-only: UPDATE refused (bnafar_version must rise by 1)', TG_TABLE_NAME;
  END IF;
  IF (to_jsonb(NEW) - bnafar_keys) IS DISTINCT FROM (to_jsonb(OLD) - bnafar_keys) THEN
    RAISE EXCEPTION '% is append-only: UPDATE refused (only the bnafar data may change)', TG_TABLE_NAME;
  END IF;
  becomes_international := NOT OLD.manufacturer_international AND NEW.manufacturer_international;
  IF NEW.manufacturer_international IS DISTINCT FROM OLD.manufacturer_international AND NOT becomes_international THEN
    RAISE EXCEPTION '% is append-only: UPDATE refused (manufacturer_international only goes false to true)', TG_TABLE_NAME;
  END IF;
  IF NEW.manufacturer IS DISTINCT FROM OLD.manufacturer AND NOT (OLD.manufacturer IS NULL AND becomes_international) THEN
    RAISE EXCEPTION '% is append-only: UPDATE refused (manufacturer only completes with the international)', TG_TABLE_NAME;
  END IF;
  IF (NEW.manufacturer_cnpj IS DISTINCT FROM OLD.manufacturer_cnpj AND OLD.manufacturer_cnpj IS NOT NULL)
     OR (NEW.anvisa_registration IS DISTINCT FROM OLD.anvisa_registration AND OLD.anvisa_registration IS NOT NULL)
     OR (NEW.health_program IS DISTINCT FROM OLD.health_program AND OLD.health_program IS NOT NULL)
     OR (NEW.ium IS DISTINCT FROM OLD.ium AND OLD.ium IS NOT NULL)
     OR (NEW.ampp_code IS DISTINCT FROM OLD.ampp_code AND OLD.ampp_code IS NOT NULL) THEN
    RAISE EXCEPTION '% is append-only: UPDATE refused (a filled bnafar column never changes)', TG_TABLE_NAME;
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

DO $do$
BEGIN
  IF to_regclass('public.stock_lots') IS NOT NULL
     AND EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'stock_lots' AND column_name = 'bnafar_version') THEN
    EXECUTE 'DROP TRIGGER IF EXISTS stock_lots_append_only ON stock_lots';
    EXECUTE 'DROP TRIGGER IF EXISTS stock_lots_bnafar_guard ON stock_lots';
    EXECUTE 'CREATE TRIGGER stock_lots_bnafar_guard BEFORE UPDATE OR DELETE ON stock_lots
      FOR EACH ROW EXECUTE FUNCTION rota_stock_lot_bnafar_guard()';
  END IF;
END
$do$;

-- Módulo 27b — saída externa (Q8, Q10, Q11): a saída nunca some. Só o tipo, o
-- destino e o motivo mudam, juntos ou não, e sempre com version + 1 (a correção
-- vale para a saída inteira); o resto (local, autor, dia) nunca muda. Sob a
-- marca da re-cifra (rota.reencrypting) o motivo é regravado sem mexer em mais
-- nada. Os itens só crescem. O desfazer da abertura marca `reverted_at` uma vez,
-- de NULL a valor; a abertura nunca some. TRUNCATE recusado nas três tabelas.
CREATE OR REPLACE FUNCTION rota_stock_external_exit_guard() RETURNS trigger AS $fn$
DECLARE
  moving text[] := ARRAY['exit_type', 'destination_kind', 'destination_code', 'reason', 'version'];
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'stock_external_exits: DELETE refused';
  END IF;
  IF current_setting('rota.reencrypting', true) = 'on'
     AND (to_jsonb(NEW) - 'reason') = (to_jsonb(OLD) - 'reason') THEN
    RETURN NEW;
  END IF;
  IF (to_jsonb(NEW) - moving) IS DISTINCT FROM (to_jsonb(OLD) - moving) THEN
    RAISE EXCEPTION 'stock_external_exits: only exit_type, destination and reason change';
  END IF;
  IF NEW.version IS DISTINCT FROM OLD.version + 1 THEN
    RAISE EXCEPTION 'stock_external_exits: UPDATE refused (version must rise by 1)';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION rota_stock_opening_guard() RETURNS trigger AS $fn$
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION '% is append-only: DELETE refused', TG_TABLE_NAME;
  END IF;
  IF (to_jsonb(NEW) - 'reverted_at') IS DISTINCT FROM (to_jsonb(OLD) - 'reverted_at') THEN
    RAISE EXCEPTION '% is append-only: UPDATE refused (only reverted_at changes)', TG_TABLE_NAME;
  END IF;
  IF OLD.reverted_at IS NOT NULL OR NEW.reverted_at IS NULL THEN
    RAISE EXCEPTION '% is append-only: UPDATE refused (an opening is reverted once)', TG_TABLE_NAME;
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

DO $do$
BEGIN
  IF to_regclass('public.stock_external_exits') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS stock_external_exits_guard ON stock_external_exits';
    EXECUTE 'CREATE TRIGGER stock_external_exits_guard BEFORE UPDATE OR DELETE ON stock_external_exits
      FOR EACH ROW EXECUTE FUNCTION rota_stock_external_exit_guard()';
    EXECUTE 'DROP TRIGGER IF EXISTS stock_external_exits_append_only_truncate ON stock_external_exits';
    EXECUTE 'CREATE TRIGGER stock_external_exits_append_only_truncate BEFORE TRUNCATE ON stock_external_exits
      FOR EACH STATEMENT EXECUTE FUNCTION rota_append_only()';
  END IF;
  IF to_regclass('public.stock_external_exit_items') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS stock_external_exit_items_append_only ON stock_external_exit_items';
    EXECUTE 'CREATE TRIGGER stock_external_exit_items_append_only BEFORE UPDATE OR DELETE ON stock_external_exit_items
      FOR EACH ROW EXECUTE FUNCTION rota_append_only()';
    EXECUTE 'DROP TRIGGER IF EXISTS stock_external_exit_items_append_only_truncate ON stock_external_exit_items';
    EXECUTE 'CREATE TRIGGER stock_external_exit_items_append_only_truncate BEFORE TRUNCATE ON stock_external_exit_items
      FOR EACH STATEMENT EXECUTE FUNCTION rota_append_only()';
  END IF;
  IF to_regclass('public.stock_openings') IS NOT NULL
     AND EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'stock_openings' AND column_name = 'reverted_at') THEN
    EXECUTE 'DROP TRIGGER IF EXISTS stock_openings_append_only ON stock_openings';
    EXECUTE 'DROP TRIGGER IF EXISTS stock_openings_guard ON stock_openings';
    EXECUTE 'CREATE TRIGGER stock_openings_guard BEFORE UPDATE OR DELETE ON stock_openings
      FOR EACH ROW EXECUTE FUNCTION rota_stock_opening_guard()';
  END IF;
END
$do$;

-- Módulo 27b — envio (contrato §3; Q8, Q14, Q25; R10, R11): nada some (DELETE
-- e TRUNCATE recusados nas cinco tabelas).
--   - bnafar_settings: o primeiro dia enviado (`started_on`) grava-se uma vez;
--   - bnafar_submissions: a identidade (dia, assunto, ambiente) nunca muda e a
--     situação só anda para a frente: building → queued | finished | lost;
--     queued, sending e processing entre si (a remessa agrega as partes `post`)
--     e daí a finished | failed | lost; finished | failed → lost; e
--     finished | failed → queued SÓ no reenvio, com uma parte `post` nova já
--     `queued` (R10: `put` e `delete` têm ciclo próprio e nunca reabrem a
--     remessa). `sent_at` grava-se uma vez; as tentativas nunca descem;
--   - bnafar_batches: queued → sending | failed; sending → queued | processing |
--     finished | failed; processing → finished | failed. O protocolo e o
--     `sent_at` gravam-se uma vez; a evidência só existe em remessa de
--     homologação (Q8);
--   - bnafar_records: a identidade nunca muda; pending → accepted | rejected e
--     rejected → pending só no reenvio, quando (e só então) o payload, a parte
--     e os códigos trocam juntos (R11). Fora disso o payload só vira NULL (ou é
--     re-cifrado sob rota.reencrypting), a parte grava-se uma vez, os códigos e
--     `rejected_items` só mudam com a situação; `bnafar_code`, `sent_at`,
--     `accepted_at` e a parte da exclusão gravam-se uma vez; `deleted_at` uma
--     vez, só em registro aceito;
--   - bnafar_movement_links: só acréscimo (o rastro de cada saída).
CREATE OR REPLACE FUNCTION rota_bnafar_setting_guard() RETURNS trigger AS $fn$
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'bnafar_settings: DELETE refused';
  END IF;
  IF NEW.id IS DISTINCT FROM OLD.id THEN
    RAISE EXCEPTION 'bnafar_settings: id never changes';
  END IF;
  IF OLD.started_on IS NOT NULL AND NEW.started_on IS DISTINCT FROM OLD.started_on THEN
    RAISE EXCEPTION 'bnafar_settings: started_on is recorded once';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION rota_bnafar_submission_guard() RETURNS trigger AS $fn$
DECLARE
  inflight text[] := ARRAY['queued', 'sending', 'processing'];
  closed text[] := ARRAY['finished', 'failed'];
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'bnafar_submissions: DELETE refused';
  END IF;
  IF NEW.id IS DISTINCT FROM OLD.id OR NEW.reference_on IS DISTINCT FROM OLD.reference_on
     OR NEW.subject IS DISTINCT FROM OLD.subject OR NEW.environment IS DISTINCT FROM OLD.environment
     OR NEW.created_at IS DISTINCT FROM OLD.created_at THEN
    RAISE EXCEPTION 'bnafar_submissions: the day, subject and environment never change';
  END IF;
  IF NEW.attempts < OLD.attempts THEN
    RAISE EXCEPTION 'bnafar_submissions: attempts never decrease';
  END IF;
  IF OLD.sent_at IS NOT NULL AND NEW.sent_at IS DISTINCT FROM OLD.sent_at THEN
    RAISE EXCEPTION 'bnafar_submissions: sent_at is recorded once';
  END IF;
  IF NEW.building_started_at IS DISTINCT FROM OLD.building_started_at AND OLD.status <> 'building' THEN
    RAISE EXCEPTION 'bnafar_submissions: building_started_at changes only while building';
  END IF;
  IF NEW.status IS DISTINCT FROM OLD.status AND NOT (
       (OLD.status = 'building' AND NEW.status IN ('queued', 'finished', 'lost'))
       OR (OLD.status = ANY (inflight) AND (NEW.status = ANY (inflight) OR NEW.status = ANY (closed) OR NEW.status = 'lost'))
       OR (OLD.status = ANY (closed) AND NEW.status = 'lost')
       OR (OLD.status = ANY (closed) AND NEW.status = 'queued'
           AND EXISTS (SELECT 1 FROM bnafar_batches b
                        WHERE b.bnafar_submission_id = NEW.id AND b.operation = 'post' AND b.status = 'queued'))
     ) THEN
    RAISE EXCEPTION 'bnafar_submissions: status % -> % refused (forward only; finished -> queued only with a new post batch)',
      OLD.status, NEW.status;
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION rota_bnafar_batch_guard() RETURNS trigger AS $fn$
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'bnafar_batches: DELETE refused';
  END IF;
  IF NEW.evidence IS NOT NULL
     AND (SELECT s.environment FROM bnafar_submissions s WHERE s.id = NEW.bnafar_submission_id) IS DISTINCT FROM 'homologation' THEN
    RAISE EXCEPTION 'bnafar_batches: evidence only in homologation';
  END IF;
  IF TG_OP = 'INSERT' THEN
    RETURN NEW;
  END IF;
  IF NEW.id IS DISTINCT FROM OLD.id OR NEW.bnafar_submission_id IS DISTINCT FROM OLD.bnafar_submission_id
     OR NEW.operation IS DISTINCT FROM OLD.operation OR NEW.created_at IS DISTINCT FROM OLD.created_at THEN
    RAISE EXCEPTION 'bnafar_batches: the submission and the operation never change';
  END IF;
  IF NEW.attempts < OLD.attempts THEN
    RAISE EXCEPTION 'bnafar_batches: attempts never decrease';
  END IF;
  IF OLD.protocol IS NOT NULL AND NEW.protocol IS DISTINCT FROM OLD.protocol THEN
    RAISE EXCEPTION 'bnafar_batches: protocol is recorded once';
  END IF;
  IF OLD.sent_at IS NOT NULL AND NEW.sent_at IS DISTINCT FROM OLD.sent_at THEN
    RAISE EXCEPTION 'bnafar_batches: sent_at is recorded once';
  END IF;
  IF NEW.status IS DISTINCT FROM OLD.status AND NOT (
       (OLD.status = 'queued' AND NEW.status IN ('sending', 'failed'))
       OR (OLD.status = 'sending' AND NEW.status IN ('queued', 'processing', 'finished', 'failed'))
       OR (OLD.status = 'processing' AND NEW.status IN ('finished', 'failed'))
     ) THEN
    RAISE EXCEPTION 'bnafar_batches: status % -> % refused (forward only)', OLD.status, NEW.status;
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION rota_bnafar_record_guard() RETURNS trigger AS $fn$
DECLARE
  retry boolean;
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'bnafar_records: DELETE refused';
  END IF;
  IF current_setting('rota.reencrypting', true) = 'on'
     AND (to_jsonb(NEW) - 'payload') = (to_jsonb(OLD) - 'payload') THEN
    RETURN NEW;
  END IF;
  IF NEW.id IS DISTINCT FROM OLD.id OR NEW.bnafar_submission_id IS DISTINCT FROM OLD.bnafar_submission_id
     OR NEW.origin_code IS DISTINCT FROM OLD.origin_code OR NEW.subject IS DISTINCT FROM OLD.subject
     OR NEW.stock_location_id IS DISTINCT FROM OLD.stock_location_id OR NEW.item_key IS DISTINCT FROM OLD.item_key
     OR NEW.replaces_record_id IS DISTINCT FROM OLD.replaces_record_id
     OR NEW.stock_external_exit_id IS DISTINCT FROM OLD.stock_external_exit_id
     OR NEW.created_at IS DISTINCT FROM OLD.created_at THEN
    RAISE EXCEPTION 'bnafar_records: the identity of a record never changes';
  END IF;
  retry := OLD.status = 'rejected' AND NEW.status = 'pending';
  IF NEW.status IS DISTINCT FROM OLD.status
     AND NOT ((OLD.status = 'pending' AND NEW.status IN ('accepted', 'rejected')) OR retry) THEN
    RAISE EXCEPTION 'bnafar_records: status % -> % refused (forward only; rejected -> pending only on retry)', OLD.status, NEW.status;
  END IF;
  IF NEW.payload IS DISTINCT FROM OLD.payload AND NEW.payload IS NOT NULL AND NOT retry THEN
    RAISE EXCEPTION 'bnafar_records: payload only becomes NULL (or changes on retry)';
  END IF;
  IF OLD.bnafar_batch_id IS NOT NULL AND NEW.bnafar_batch_id IS DISTINCT FROM OLD.bnafar_batch_id AND NOT retry THEN
    RAISE EXCEPTION 'bnafar_records: bnafar_batch_id is set once (changes only on retry)';
  END IF;
  IF (NEW.error_codes IS DISTINCT FROM OLD.error_codes OR NEW.rejected_items IS DISTINCT FROM OLD.rejected_items)
     AND NEW.status = OLD.status THEN
    RAISE EXCEPTION 'bnafar_records: error_codes and rejected_items change only with the status';
  END IF;
  IF OLD.bnafar_code IS NOT NULL AND NEW.bnafar_code IS DISTINCT FROM OLD.bnafar_code THEN
    RAISE EXCEPTION 'bnafar_records: a recorded bnafar_code never changes';
  END IF;
  IF (OLD.sent_at IS NOT NULL AND NEW.sent_at IS DISTINCT FROM OLD.sent_at)
     OR (OLD.accepted_at IS NOT NULL AND NEW.accepted_at IS DISTINCT FROM OLD.accepted_at)
     OR (OLD.deletion_batch_id IS NOT NULL AND NEW.deletion_batch_id IS DISTINCT FROM OLD.deletion_batch_id) THEN
    RAISE EXCEPTION 'bnafar_records: sent_at, accepted_at and deletion_batch_id are recorded once';
  END IF;
  IF NEW.deleted_at IS DISTINCT FROM OLD.deleted_at
     AND (OLD.deleted_at IS NOT NULL OR OLD.status <> 'accepted' OR NEW.status <> 'accepted') THEN
    RAISE EXCEPTION 'bnafar_records: deleted_at is recorded once, only on an accepted record';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

DO $do$
DECLARE
  item text;
BEGIN
  IF to_regclass('public.bnafar_settings') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS bnafar_settings_guard ON bnafar_settings';
    EXECUTE 'CREATE TRIGGER bnafar_settings_guard BEFORE UPDATE OR DELETE ON bnafar_settings
      FOR EACH ROW EXECUTE FUNCTION rota_bnafar_setting_guard()';
    EXECUTE 'DROP TRIGGER IF EXISTS bnafar_submissions_guard ON bnafar_submissions';
    EXECUTE 'CREATE TRIGGER bnafar_submissions_guard BEFORE UPDATE OR DELETE ON bnafar_submissions
      FOR EACH ROW EXECUTE FUNCTION rota_bnafar_submission_guard()';
    EXECUTE 'DROP TRIGGER IF EXISTS bnafar_batches_guard ON bnafar_batches';
    EXECUTE 'CREATE TRIGGER bnafar_batches_guard BEFORE INSERT OR UPDATE OR DELETE ON bnafar_batches
      FOR EACH ROW EXECUTE FUNCTION rota_bnafar_batch_guard()';
    EXECUTE 'DROP TRIGGER IF EXISTS bnafar_records_guard ON bnafar_records';
    EXECUTE 'CREATE TRIGGER bnafar_records_guard BEFORE UPDATE OR DELETE ON bnafar_records
      FOR EACH ROW EXECUTE FUNCTION rota_bnafar_record_guard()';
    EXECUTE 'DROP TRIGGER IF EXISTS bnafar_movement_links_append_only ON bnafar_movement_links';
    EXECUTE 'CREATE TRIGGER bnafar_movement_links_append_only BEFORE UPDATE OR DELETE ON bnafar_movement_links
      FOR EACH ROW EXECUTE FUNCTION rota_append_only()';
    FOREACH item IN ARRAY ARRAY['bnafar_settings', 'bnafar_submissions', 'bnafar_batches', 'bnafar_records', 'bnafar_movement_links'] LOOP
      EXECUTE format('DROP TRIGGER IF EXISTS %I ON %I', item || '_append_only_truncate', item);
      EXECUTE format('CREATE TRIGGER %I BEFORE TRUNCATE ON %I FOR EACH STATEMENT EXECUTE FUNCTION rota_append_only()',
                     item || '_append_only_truncate', item);
    END LOOP;
  END IF;
END
$do$;

-- Módulo 27b — importação (contrato §5; Q11, Q20; R23): a importação do saldo
-- inicial e as linhas lidas nunca somem (DELETE e TRUNCATE recusados).
--   - opening_imports: nasce `uploaded` na versão 1; anda uploaded → validated →
--     applied | discarded e applied → reverted, cada passo com version + 1 e
--     só as colunas do passo (as contagens e o relatório na conferência e na
--     aplicação; quem aplicou e quando na aplicação; `reverted_at` no
--     desfazer). O arquivo cifrado só vira NULL, no applied e no discarded, e
--     nunca volta; sob a marca da re-cifra (rota.reencrypting) é regravado sem
--     mexer em mais nada;
--   - opening_import_rows: as colunas lidas e o que foi resolvido não mudam; a
--     linha válida ganha a entrada (de NULL a valor, uma vez) ou vira erro, e
--     a de erro fica como está.
CREATE OR REPLACE FUNCTION rota_opening_import_guard() RETURNS trigger AS $fn$
DECLARE
  moving text[];
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'opening_imports: DELETE refused';
  END IF;
  IF TG_OP = 'INSERT' THEN
    IF NEW.status IS DISTINCT FROM 'uploaded' OR NEW.version IS DISTINCT FROM 1 THEN
      RAISE EXCEPTION 'opening_imports: an import is born uploaded, at version 1';
    END IF;
    RETURN NEW;
  END IF;
  IF current_setting('rota.reencrypting', true) = 'on'
     AND (to_jsonb(NEW) - 'file_data') = (to_jsonb(OLD) - 'file_data')
     AND OLD.file_data IS NOT NULL AND NEW.file_data IS NOT NULL THEN
    RETURN NEW;
  END IF;
  IF NEW.file_data IS DISTINCT FROM OLD.file_data
     AND (OLD.file_data IS NULL OR NEW.file_data IS NOT NULL OR NEW.status NOT IN ('applied', 'discarded')) THEN
    RAISE EXCEPTION 'opening_imports: file_data only becomes NULL (on applied or discarded) and never comes back';
  END IF;
  IF NEW.version IS DISTINCT FROM OLD.version + 1 THEN
    RAISE EXCEPTION 'opening_imports: UPDATE refused (version must rise by 1)';
  END IF;
  moving := CASE
    WHEN OLD.status = 'uploaded' AND NEW.status = 'validated' THEN ARRAY['rows_total', 'rows_valid', 'report']
    WHEN OLD.status = 'validated' AND NEW.status = 'applied' THEN ARRAY['file_data', 'rows_valid', 'report', 'applied_at', 'applied_by_user_id']
    WHEN OLD.status = 'validated' AND NEW.status = 'discarded' THEN ARRAY['file_data']
    WHEN OLD.status = 'applied' AND NEW.status = 'reverted' THEN ARRAY['reverted_at']
  END;
  IF moving IS NULL THEN
    RAISE EXCEPTION 'opening_imports: status % -> % refused', OLD.status, NEW.status;
  END IF;
  moving := moving || ARRAY['status', 'version', 'updated_at'];
  IF (to_jsonb(NEW) - moving) IS DISTINCT FROM (to_jsonb(OLD) - moving) THEN
    RAISE EXCEPTION 'opening_imports: only the columns of the % -> % step change', OLD.status, NEW.status;
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION rota_opening_import_row_guard() RETURNS trigger AS $fn$
DECLARE
  moving text[] := ARRAY['status', 'error_codes', 'stock_entry_id'];
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'opening_import_rows: DELETE refused';
  END IF;
  IF (to_jsonb(NEW) - moving) IS DISTINCT FROM (to_jsonb(OLD) - moving) THEN
    RAISE EXCEPTION 'opening_import_rows: only status, error_codes and stock_entry_id change';
  END IF;
  IF OLD.stock_entry_id IS NOT NULL AND NEW.stock_entry_id IS DISTINCT FROM OLD.stock_entry_id THEN
    RAISE EXCEPTION 'opening_import_rows: the entry is recorded once';
  END IF;
  IF OLD.status = 'error' AND (NEW.status IS DISTINCT FROM 'error' OR NEW.error_codes IS DISTINCT FROM OLD.error_codes) THEN
    RAISE EXCEPTION 'opening_import_rows: an error row stays as it is';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

DO $do$
DECLARE
  item text;
BEGIN
  IF to_regclass('public.opening_imports') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS opening_imports_guard ON opening_imports';
    EXECUTE 'CREATE TRIGGER opening_imports_guard BEFORE INSERT OR UPDATE OR DELETE ON opening_imports
      FOR EACH ROW EXECUTE FUNCTION rota_opening_import_guard()';
  END IF;
  IF to_regclass('public.opening_import_rows') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS opening_import_rows_guard ON opening_import_rows';
    EXECUTE 'CREATE TRIGGER opening_import_rows_guard BEFORE UPDATE OR DELETE ON opening_import_rows
      FOR EACH ROW EXECUTE FUNCTION rota_opening_import_row_guard()';
  END IF;
  FOREACH item IN ARRAY ARRAY['opening_imports', 'opening_import_rows'] LOOP
    IF to_regclass('public.' || item) IS NOT NULL THEN
      EXECUTE format('DROP TRIGGER IF EXISTS %I ON %I', item || '_append_only_truncate', item);
      EXECUTE format('CREATE TRIGGER %I BEFORE TRUNCATE ON %I FOR EACH STATEMENT EXECUTE FUNCTION rota_append_only()',
                     item || '_append_only_truncate', item);
    END IF;
  END LOOP;
END
$do$;

-- Módulo 26c (MIRA; contrato; Q6, Q16, Q17, Q25): o envio da regulação à
-- RNDS. Os ajustes, o estado por pedido e as remessas nunca somem (DELETE e
-- TRUNCATE recusados).
--   - regulation_rnds_settings: linha única (CHECK); muda à vontade do código;
--   - regulation_rnds_syncs: só o DELETE é recusado; a linha anda à vontade do
--     código (fila, claim, aceite, bloqueio), com os catálogos nos CHECKs;
--   - regulation_rnds_deliveries: a remessa é o registro do que foi enviado.
--     O payload só vira NULL, em qualquer remessa, aceita ou não (Q17: purga
--     por COALESCE(accepted_at, sent_at)), e sob a marca da re-cifra
--     (rota.reencrypting) é regravado sem mexer em mais nada. A resposta
--     (`accepted_at`, `rnds_id`, `http_status`, `error_codes`) grava-se uma
--     vez cada, e só enquanto não houve resposta HTTP (OLD.http_status NULL):
--     a resposta inteira vai num UPDATE, e a adoção pela reconciliação
--     (`accepted_at` + `rnds_id`, `http_status` segue NULL) passa. O
--     `unanswered_closed_at` (Q25: a reconciliação não achou o documento)
--     grava-se uma vez, só na remessa sem resposta e sem aceite. A remessa
--     adotada (aceite sem `http_status`) nunca ganha `http_status` nem
--     `error_codes` depois, e a fechada pela reconciliação nunca é adotada
--     (`accepted_at`/`rnds_id`). O resto
--     (pedido, tipo, situação, impressão digital, `sent_at`) nunca muda.
CREATE OR REPLACE FUNCTION rota_regulation_rnds_delivery_guard() RETURNS trigger AS $fn$
DECLARE
  moving text[] := ARRAY['payload', 'accepted_at', 'rnds_id', 'http_status', 'error_codes', 'unanswered_closed_at'];
BEGIN
  IF current_setting('rota.reencrypting', true) = 'on'
     AND (to_jsonb(NEW) - 'payload') = (to_jsonb(OLD) - 'payload')
     AND OLD.payload IS NOT NULL AND NEW.payload IS NOT NULL THEN
    RETURN NEW;
  END IF;
  IF (to_jsonb(NEW) - moving) IS DISTINCT FROM (to_jsonb(OLD) - moving) THEN
    RAISE EXCEPTION 'regulation_rnds_deliveries: only the payload (to NULL) and the response change';
  END IF;
  IF NEW.payload IS DISTINCT FROM OLD.payload AND NEW.payload IS NOT NULL THEN
    RAISE EXCEPTION 'regulation_rnds_deliveries: payload only becomes NULL';
  END IF;
  IF OLD.http_status IS NOT NULL
     AND (NEW.accepted_at IS DISTINCT FROM OLD.accepted_at OR NEW.rnds_id IS DISTINCT FROM OLD.rnds_id
          OR NEW.http_status IS DISTINCT FROM OLD.http_status OR NEW.error_codes IS DISTINCT FROM OLD.error_codes) THEN
    RAISE EXCEPTION 'regulation_rnds_deliveries: the response is recorded only while unanswered (http_status NULL)';
  END IF;
  IF (OLD.accepted_at IS NOT NULL AND NEW.accepted_at IS DISTINCT FROM OLD.accepted_at)
     OR (OLD.rnds_id IS NOT NULL AND NEW.rnds_id IS DISTINCT FROM OLD.rnds_id)
     OR (cardinality(OLD.error_codes) > 0 AND NEW.error_codes IS DISTINCT FROM OLD.error_codes) THEN
    RAISE EXCEPTION 'regulation_rnds_deliveries: accepted_at, rnds_id, http_status and error_codes are recorded once';
  END IF;
  IF NEW.unanswered_closed_at IS DISTINCT FROM OLD.unanswered_closed_at
     AND (OLD.unanswered_closed_at IS NOT NULL OR OLD.http_status IS NOT NULL OR OLD.accepted_at IS NOT NULL) THEN
    RAISE EXCEPTION 'regulation_rnds_deliveries: unanswered_closed_at is recorded once, only on an unanswered delivery';
  END IF;
  IF OLD.accepted_at IS NOT NULL
     AND (NEW.http_status IS DISTINCT FROM OLD.http_status OR NEW.error_codes IS DISTINCT FROM OLD.error_codes) THEN
    RAISE EXCEPTION 'regulation_rnds_deliveries: an accepted or adopted delivery records no later http_status or error_codes';
  END IF;
  IF OLD.unanswered_closed_at IS NOT NULL
     AND (NEW.accepted_at IS DISTINCT FROM OLD.accepted_at OR NEW.rnds_id IS DISTINCT FROM OLD.rnds_id) THEN
    RAISE EXCEPTION 'regulation_rnds_deliveries: a delivery closed by reconciliation is never adopted';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

DO $do$
DECLARE
  item text;
BEGIN
  IF to_regclass('public.regulation_rnds_deliveries') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS regulation_rnds_deliveries_guard ON regulation_rnds_deliveries';
    EXECUTE 'CREATE TRIGGER regulation_rnds_deliveries_guard BEFORE UPDATE ON regulation_rnds_deliveries
      FOR EACH ROW EXECUTE FUNCTION rota_regulation_rnds_delivery_guard()';
  END IF;
  FOREACH item IN ARRAY ARRAY['regulation_rnds_settings', 'regulation_rnds_syncs', 'regulation_rnds_deliveries'] LOOP
    IF to_regclass('public.' || item) IS NOT NULL THEN
      EXECUTE format('DROP TRIGGER IF EXISTS %I ON %I', item || '_no_delete', item);
      EXECUTE format('CREATE TRIGGER %I BEFORE DELETE ON %I FOR EACH ROW EXECUTE FUNCTION rota_no_delete()',
                     item || '_no_delete', item);
      EXECUTE format('DROP TRIGGER IF EXISTS %I ON %I', item || '_append_only_truncate', item);
      EXECUTE format('CREATE TRIGGER %I BEFORE TRUNCATE ON %I FOR EACH STATEMENT EXECUTE FUNCTION rota_append_only()',
                     item || '_append_only_truncate', item);
    END IF;
  END LOOP;
END
$do$;

-- Módulo 27 — insumos: programas (plano, Task 7; contrato §3 e §4; Q7, Q8;
-- pré-voo A16). As regras de cota são só de acréscimo (D8): a troca do
-- conjunto marca replaced_at (e quem trocou) nas antigas, de NULL a valor, uma
-- vez; nada mais muda e nada some. A inscrição nunca some; paciente, programa,
-- origem, consulta de abertura e quem abriu nunca mudam; encerrada, congela
-- (closed_in_consultation_id só de NULL a valor, no encerramento). A16: todo
-- UPDATE sobe `version` em exatamente 1 (concorrência otimista dos comandos:
-- consulta, farmácia, inativação, importação), salvo dois casos: o que muda só
-- last_withdrawal_at (com o updated_at do Rails), gravado pela retirada, e a
-- re-cifra (rota.reencrypting), que regrava só o cifrado (CID, perfil, motivo
-- da exceção, laudo externo). Os eventos da inscrição são só acréscimo.
-- TRUNCATE recusado nas três.
CREATE OR REPLACE FUNCTION rota_supply_quota_rule_guard() RETURNS trigger AS $fn$
DECLARE
  moving text[] := ARRAY['replaced_at', 'replaced_by_user_id'];
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'supply_quota_rules: DELETE refused';
  END IF;
  IF (to_jsonb(NEW) - moving) IS DISTINCT FROM (to_jsonb(OLD) - moving) THEN
    RAISE EXCEPTION 'supply_quota_rules: only replaced_at and replaced_by_user_id change';
  END IF;
  IF OLD.replaced_at IS NOT NULL OR NEW.replaced_at IS NULL THEN
    RAISE EXCEPTION 'supply_quota_rules: a rule is replaced once';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION rota_supply_quota_rule_set_guard() RETURNS trigger AS $fn$
BEGIN
  RAISE EXCEPTION 'supply_quota_rule_sets: % refused', TG_OP;
END;
$fn$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION rota_supply_enrollment_guard() RETURNS trigger AS $fn$
DECLARE
  sealed text[] := ARRAY['cid10', 'profile', 'override_reason', 'external_report'];
  withdrawal text[] := ARRAY['last_withdrawal_at', 'updated_at'];
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'supply_enrollments: DELETE refused';
  END IF;
  IF current_setting('rota.reencrypting', true) = 'on' AND (to_jsonb(NEW) - sealed) = (to_jsonb(OLD) - sealed) THEN
    RETURN NEW;
  END IF;
  IF ROW(NEW.id, NEW.patient_id, NEW.program, NEW.origin, NEW.opened_in_consultation_id, NEW.opened_by_user_id, NEW.created_at)
     IS DISTINCT FROM ROW(OLD.id, OLD.patient_id, OLD.program, OLD.origin, OLD.opened_in_consultation_id, OLD.opened_by_user_id, OLD.created_at) THEN
    RAISE EXCEPTION 'supply_enrollments: patient, program, origin, opening consultation and author never change';
  END IF;
  IF OLD.status = 'closed' THEN
    RAISE EXCEPTION 'supply_enrollments: a closed enrollment never changes';
  END IF;
  IF OLD.closed_in_consultation_id IS NOT NULL AND NEW.closed_in_consultation_id IS DISTINCT FROM OLD.closed_in_consultation_id THEN
    RAISE EXCEPTION 'supply_enrollments: closed_in_consultation_id only fills once';
  END IF;
  -- A16: só a retirada passa sem subir a versão; o resto sobe exatamente 1.
  IF (to_jsonb(NEW) - withdrawal) = (to_jsonb(OLD) - withdrawal) THEN
    RETURN NEW;
  END IF;
  IF NEW.version IS DISTINCT FROM OLD.version + 1 THEN
    RAISE EXCEPTION 'supply_enrollments: UPDATE refused (version must rise by 1)';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

DO $do$
DECLARE
  item text;
BEGIN
  IF to_regclass('public.supply_quota_rule_sets') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS supply_quota_rule_sets_no_delete ON supply_quota_rule_sets';
    EXECUTE 'CREATE TRIGGER supply_quota_rule_sets_no_delete BEFORE DELETE ON supply_quota_rule_sets
      FOR EACH ROW EXECUTE FUNCTION rota_supply_quota_rule_set_guard()';
    EXECUTE 'DROP TRIGGER IF EXISTS supply_quota_rule_sets_no_truncate ON supply_quota_rule_sets';
    EXECUTE 'CREATE TRIGGER supply_quota_rule_sets_no_truncate BEFORE TRUNCATE ON supply_quota_rule_sets
      FOR EACH STATEMENT EXECUTE FUNCTION rota_supply_quota_rule_set_guard()';
  END IF;
  IF to_regclass('public.supply_quota_rules') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS supply_quota_rules_guard ON supply_quota_rules';
    EXECUTE 'CREATE TRIGGER supply_quota_rules_guard BEFORE UPDATE OR DELETE ON supply_quota_rules
      FOR EACH ROW EXECUTE FUNCTION rota_supply_quota_rule_guard()';
  END IF;
  IF to_regclass('public.supply_enrollments') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS supply_enrollments_guard ON supply_enrollments';
    EXECUTE 'CREATE TRIGGER supply_enrollments_guard BEFORE UPDATE OR DELETE ON supply_enrollments
      FOR EACH ROW EXECUTE FUNCTION rota_supply_enrollment_guard()';
  END IF;
  IF to_regclass('public.supply_enrollment_events') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS supply_enrollment_events_append_only ON supply_enrollment_events';
    EXECUTE 'CREATE TRIGGER supply_enrollment_events_append_only BEFORE UPDATE OR DELETE ON supply_enrollment_events
      FOR EACH ROW EXECUTE FUNCTION rota_append_only()';
  END IF;
  FOREACH item IN ARRAY ARRAY['supply_quota_rules', 'supply_enrollments', 'supply_enrollment_events'] LOOP
    IF to_regclass('public.' || item) IS NOT NULL THEN
      EXECUTE format('DROP TRIGGER IF EXISTS %I ON %I', item || '_append_only_truncate', item);
      EXECUTE format('CREATE TRIGGER %I BEFORE TRUNCATE ON %I FOR EACH STATEMENT EXECUTE FUNCTION rota_append_only()',
                     item || '_append_only_truncate', item);
    END IF;
  END LOOP;
END
$do$;

-- Módulo 27 — comodato (plano, Task 14; contrato §5; D13; rulings N11): o
-- empréstimo de glicosímetro e leitor nunca some, e só sai de `active`, uma
-- vez, para `returned`, `replaced` ou `lost`, subindo `version` em exatamente
-- 1. No fim mudam só a situação, `returned_at` (o fim do empréstimo, nos três),
-- a unidade do ato que encerra (`closed_health_unit_id`, Q27: pode ser outra
-- que não a de origem), o empréstimo novo da troca e o boletim da perda;
-- aparelho, serial, paciente, unidade de origem, termo, data e autor nunca
-- mudam. A re-cifra (rota.reencrypting) regrava só o boletim, também no
-- empréstimo encerrado. O modelo do aparelho nunca some, e todo UPDATE dele
-- sobe `version` em 1 (concorrência otimista do DeviceModels::Save), salvo o
-- `updated_at` sozinho. TRUNCATE recusado nas duas.
CREATE OR REPLACE FUNCTION rota_device_loan_guard() RETURNS trigger AS $fn$
DECLARE
  sealed text[] := ARRAY['police_report_number'];
  ending text[] := ARRAY['status', 'returned_at', 'closed_health_unit_id', 'replaced_by_loan_id', 'police_report_number', 'version', 'updated_at'];
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'device_loans: DELETE refused';
  END IF;
  IF current_setting('rota.reencrypting', true) = 'on' AND (to_jsonb(NEW) - sealed) = (to_jsonb(OLD) - sealed) THEN
    RETURN NEW;
  END IF;
  IF (to_jsonb(NEW) - ending) IS DISTINCT FROM (to_jsonb(OLD) - ending) THEN
    RAISE EXCEPTION 'device_loans: only the end of the loan changes';
  END IF;
  IF to_jsonb(OLD) ->> 'status' <> 'active' OR to_jsonb(NEW) ->> 'status' NOT IN ('returned', 'replaced', 'lost') THEN
    RAISE EXCEPTION 'device_loans: a loan only goes from active to returned, replaced or lost';
  END IF;
  IF (to_jsonb(NEW) ->> 'version')::int IS DISTINCT FROM (to_jsonb(OLD) ->> 'version')::int + 1 THEN
    RAISE EXCEPTION 'device_loans: UPDATE refused (version must rise by 1)';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION rota_device_model_guard() RETURNS trigger AS $fn$
DECLARE
  touched text[] := ARRAY['updated_at'];
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'device_models: DELETE refused';
  END IF;
  IF (to_jsonb(NEW) - touched) = (to_jsonb(OLD) - touched) THEN
    RETURN NEW;
  END IF;
  IF (to_jsonb(NEW) -> 'id', to_jsonb(NEW) -> 'created_at') IS DISTINCT FROM (to_jsonb(OLD) -> 'id', to_jsonb(OLD) -> 'created_at') THEN
    RAISE EXCEPTION 'device_models: id and created_at never change';
  END IF;
  IF (to_jsonb(NEW) ->> 'version')::int IS DISTINCT FROM (to_jsonb(OLD) ->> 'version')::int + 1 THEN
    RAISE EXCEPTION 'device_models: UPDATE refused (version must rise by 1)';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

DO $do$
DECLARE
  item text;
BEGIN
  IF to_regclass('public.device_loans') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS device_loans_guard ON device_loans';
    EXECUTE 'CREATE TRIGGER device_loans_guard BEFORE UPDATE OR DELETE ON device_loans
      FOR EACH ROW EXECUTE FUNCTION rota_device_loan_guard()';
  END IF;
  IF to_regclass('public.device_models') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS device_models_guard ON device_models';
    EXECUTE 'CREATE TRIGGER device_models_guard BEFORE UPDATE OR DELETE ON device_models
      FOR EACH ROW EXECUTE FUNCTION rota_device_model_guard()';
  END IF;
  FOREACH item IN ARRAY ARRAY['device_loans', 'device_models'] LOOP
    IF to_regclass('public.' || item) IS NOT NULL THEN
      EXECUTE format('DROP TRIGGER IF EXISTS %I ON %I', item || '_append_only_truncate', item);
      EXECUTE format('CREATE TRIGGER %I BEFORE TRUNCATE ON %I FOR EACH STATEMENT EXECUTE FUNCTION rota_append_only()',
                     item || '_append_only_truncate', item);
    END IF;
  END LOOP;
END
$do$;

-- Módulo 27 — importação dos pacientes (plano, Task 16; contrato §3; D14,
-- Q12): a importação dos pacientes atuais dos programas e as linhas
-- conferidas nunca somem (TRUNCATE sempre recusado; DELETE recusado, salvo o
-- das linhas da importação descartada sem linha aplicada: a retenção de 7
-- dias, Q30, SupplyEnrollmentImports::ExpireJob).
--   - supply_enrollment_imports: nasce `uploaded` na versão 1; anda uploaded
--     → validated → applied | discarded (só para a frente, sem desfazer), cada
--     passo com version + 1 e só as colunas do passo (as contagens e o
--     relatório na conferência e na aplicação; quem aplicou e quando na
--     aplicação). O arquivo cifrado só vira NULL, no applied e no discarded,
--     e nunca volta; sob a marca da re-cifra (rota.reencrypting) é regravado
--     sem mexer em mais nada;
--   - supply_enrollment_import_rows: só a situação, os códigos e a inscrição
--     mudam; a linha válida vira erro ou aplicada (com a inscrição, de NULL a
--     valor, uma vez); a de erro e a aplicada ficam como estão.
CREATE OR REPLACE FUNCTION rota_supply_enrollment_import_guard() RETURNS trigger AS $fn$
DECLARE
  moving text[];
  old_status text := to_jsonb(OLD) ->> 'status';
  new_status text := to_jsonb(NEW) ->> 'status';
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'supply_enrollment_imports: DELETE refused';
  END IF;
  IF TG_OP = 'INSERT' THEN
    IF to_jsonb(NEW) ->> 'status' IS DISTINCT FROM 'uploaded' OR (to_jsonb(NEW) ->> 'version')::int IS DISTINCT FROM 1 THEN
      RAISE EXCEPTION 'supply_enrollment_imports: an import is born uploaded, at version 1';
    END IF;
    RETURN NEW;
  END IF;
  IF current_setting('rota.reencrypting', true) = 'on'
     AND (to_jsonb(NEW) - 'file_data') = (to_jsonb(OLD) - 'file_data')
     AND to_jsonb(OLD) ->> 'file_data' IS NOT NULL AND to_jsonb(NEW) ->> 'file_data' IS NOT NULL THEN
    RETURN NEW;
  END IF;
  IF (to_jsonb(NEW) -> 'file_data') IS DISTINCT FROM (to_jsonb(OLD) -> 'file_data')
     AND (to_jsonb(OLD) ->> 'file_data' IS NULL OR to_jsonb(NEW) ->> 'file_data' IS NOT NULL OR new_status NOT IN ('applied', 'discarded')) THEN
    RAISE EXCEPTION 'supply_enrollment_imports: file_data only becomes NULL (on applied or discarded) and never comes back';
  END IF;
  IF (to_jsonb(NEW) ->> 'version')::int IS DISTINCT FROM (to_jsonb(OLD) ->> 'version')::int + 1 THEN
    RAISE EXCEPTION 'supply_enrollment_imports: UPDATE refused (version must rise by 1)';
  END IF;
  moving := CASE
    WHEN old_status = 'uploaded' AND new_status = 'validated' THEN ARRAY['rows_total', 'rows_valid', 'report']
    WHEN old_status = 'validated' AND new_status = 'applied' THEN ARRAY['file_data', 'rows_valid', 'report', 'applied_at', 'applied_by_user_id']
    WHEN old_status = 'validated' AND new_status = 'discarded' THEN ARRAY['file_data']
  END;
  IF moving IS NULL THEN
    RAISE EXCEPTION 'supply_enrollment_imports: status % -> % refused', old_status, new_status;
  END IF;
  moving := moving || ARRAY['status', 'version', 'updated_at'];
  IF (to_jsonb(NEW) - moving) IS DISTINCT FROM (to_jsonb(OLD) - moving) THEN
    RAISE EXCEPTION 'supply_enrollment_imports: only the columns of the % -> % step change', old_status, new_status;
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION rota_supply_enrollment_import_row_guard() RETURNS trigger AS $fn$
DECLARE
  moving text[] := ARRAY['status', 'error_codes', 'supply_enrollment_id'];
BEGIN
  IF TG_OP = 'DELETE' THEN
    -- Q30: só as linhas da importação descartada, e sem nenhuma aplicada.
    IF EXISTS (SELECT 1 FROM supply_enrollment_imports i
                WHERE i.id = OLD.supply_enrollment_import_id AND i.status = 'discarded')
       AND NOT EXISTS (SELECT 1 FROM supply_enrollment_import_rows r
                        WHERE r.supply_enrollment_import_id = OLD.supply_enrollment_import_id AND r.status = 'applied') THEN
      RETURN OLD;
    END IF;
    RAISE EXCEPTION 'supply_enrollment_import_rows: DELETE refused (only rows of a discarded import without applied rows)';
  END IF;
  IF (to_jsonb(NEW) - moving) IS DISTINCT FROM (to_jsonb(OLD) - moving) THEN
    RAISE EXCEPTION 'supply_enrollment_import_rows: only status, error_codes and supply_enrollment_id change';
  END IF;
  IF to_jsonb(OLD) ->> 'status' <> 'valid' THEN
    RAISE EXCEPTION 'supply_enrollment_import_rows: an error or applied row stays as it is';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

DO $do$
DECLARE
  item text;
BEGIN
  IF to_regclass('public.supply_enrollment_imports') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS supply_enrollment_imports_guard ON supply_enrollment_imports';
    EXECUTE 'CREATE TRIGGER supply_enrollment_imports_guard BEFORE INSERT OR UPDATE OR DELETE ON supply_enrollment_imports
      FOR EACH ROW EXECUTE FUNCTION rota_supply_enrollment_import_guard()';
  END IF;
  IF to_regclass('public.supply_enrollment_import_rows') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS supply_enrollment_import_rows_guard ON supply_enrollment_import_rows';
    EXECUTE 'CREATE TRIGGER supply_enrollment_import_rows_guard BEFORE UPDATE OR DELETE ON supply_enrollment_import_rows
      FOR EACH ROW EXECUTE FUNCTION rota_supply_enrollment_import_row_guard()';
  END IF;
  FOREACH item IN ARRAY ARRAY['supply_enrollment_imports', 'supply_enrollment_import_rows'] LOOP
    IF to_regclass('public.' || item) IS NOT NULL THEN
      EXECUTE format('DROP TRIGGER IF EXISTS %I ON %I', item || '_append_only_truncate', item);
      EXECUTE format('CREATE TRIGGER %I BEFORE TRUNCATE ON %I FOR EACH STATEMENT EXECUTE FUNCTION rota_append_only()',
                     item || '_append_only_truncate', item);
    END IF;
  END LOOP;
END
$do$;

-- Módulo 26b (regulação por laudo: APAC, OCI e AIH; plano do api, Task 3;
-- contrato §3–§8; Q8–Q10, Q16, Q17; pré-voo B2, B6). TRUNCATE recusado em
-- todas as tabelas do bloco. DELETE recusado em todas, salvo:
--   - regulation_laudos: o descarte do rascunho apaga o laudo com o pedido
--     (Q16, Task 5: as FKs ficam sem cascade e o delete é explícito);
--   - regulation_requested_procedures: o descarte do rascunho e o
--     complemento que tira um solicitado da lista apagam a linha, MENOS a
--     realizada (onda final, item 1; migração 20261201900003): com
--     performed_at, o DELETE é recusado, e o UPDATE nunca limpa o
--     performed_at (a marca e a trilha do realizado ficam).
-- As colunas novas de tabelas antigas são lidas por to_jsonb (N-n5: o arquivo
-- roda em migrações anteriores a elas).
--   - regulation_authorizations (Q17, B2): a guarda do 26a é redefinida aqui.
--     Nunca some; o que muda, e só assim:
--       1. released_at/release_reason, uma vez, como no 26a;
--       2. number de nulo para valor, com stage de awaiting_review para
--          issued, no mesmo UPDATE (a revisão emite, Task 9);
--       3. stage de awaiting_review para review_denied, sem número (Task 9);
--       4. valid_until_competence de nulo para valor, só na AIH
--          (Validity.close_aih!, Task 10);
--       5. sob rota.reencrypting, só skip_reason e ceiling_override_reason.
--     As regras 2–4 são à prova de NULL (COALESCE(…, false)): estágio nulo
--     (autorização numerada sem número nem estágio, como a do ppi) não é
--     origem de nenhuma transição.
--     O resto (fpo_line_id e reserved_cents inclusive: retrato da reserva
--     inicial, fixo desde o INSERT; a reserva viva mora em fpo_reservations)
--     nunca muda;
--   - authorization_number_ranges: o UPDATE só sobe next_number e troca active;
--   - fpo_lines: a edição é do código (version); só o DELETE é recusado;
--   - fpo_reservations: só released_at ou moved_to_reservation_id, uma vez
--     (liberada ou movida, a reserva não muda mais);
--   - regulation_apac_settings: linha única (CHECK); muda à vontade do código;
--   - fpo_imports: nasce validated na versão 1; validated → applied (com
--     relatório, quem aplicou e quando) | discarded, com version + 1;
--   - apac_exports e oci_queue_exports (B6): só acréscimo; o arquivo cifrado
--     é regravado sob a marca da re-cifra (molde do billing_exports);
--   - apac_export_links (Q52, migração 20261201900002): o que cada versão da
--     remessa APAC contou; só acréscimo (UPDATE, DELETE e TRUNCATE recusados).
CREATE OR REPLACE FUNCTION rota_regulation_authorization_guard() RETURNS trigger AS $fn$
DECLARE
  moving text[] := ARRAY['released_at', 'release_reason', 'number', 'stage', 'valid_until_competence'];
  reencrypted text[] := ARRAY['skip_reason', 'ceiling_override_reason'];
  old_row jsonb;
  new_row jsonb;
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'regulation_authorizations: DELETE refused';
  END IF;
  old_row := to_jsonb(OLD);
  new_row := to_jsonb(NEW);
  IF current_setting('rota.reencrypting', true) = 'on' AND (new_row - reencrypted) = (old_row - reencrypted) THEN
    RETURN NEW;
  END IF;
  IF (new_row - moving) IS DISTINCT FROM (old_row - moving) THEN
    RAISE EXCEPTION 'regulation_authorizations: only released_at and release_reason change (number, stage and valid_until_competence as the review and the AIH allow)';
  END IF;
  IF OLD.released_at IS NOT NULL
     AND (NEW.released_at, NEW.release_reason) IS DISTINCT FROM (OLD.released_at, OLD.release_reason) THEN
    RAISE EXCEPTION 'regulation_authorizations: already released';
  END IF;
  IF (new_row -> 'number') IS DISTINCT FROM (old_row -> 'number')
     AND NOT COALESCE(old_row ->> 'number' IS NULL AND new_row ->> 'number' IS NOT NULL
                      AND old_row ->> 'stage' = 'awaiting_review' AND new_row ->> 'stage' = 'issued', false) THEN
    RAISE EXCEPTION 'regulation_authorizations: number only goes from NULL to a value, with stage awaiting_review -> issued';
  END IF;
  IF (new_row -> 'stage') IS DISTINCT FROM (old_row -> 'stage')
     AND NOT COALESCE(old_row ->> 'stage' = 'awaiting_review'
                      AND ((new_row ->> 'stage' = 'issued' AND old_row ->> 'number' IS NULL AND new_row ->> 'number' IS NOT NULL)
                           OR (new_row ->> 'stage' = 'review_denied' AND new_row ->> 'number' IS NULL)), false) THEN
    RAISE EXCEPTION 'regulation_authorizations: stage only goes awaiting_review -> issued (with the number) or -> review_denied';
  END IF;
  IF (new_row -> 'valid_until_competence') IS DISTINCT FROM (old_row -> 'valid_until_competence')
     AND NOT COALESCE(old_row ->> 'valid_until_competence' IS NULL AND new_row ->> 'valid_until_competence' IS NOT NULL
                      AND old_row ->> 'authorization_kind' = 'aih', false) THEN
    RAISE EXCEPTION 'regulation_authorizations: valid_until_competence only goes from NULL to a value, on an aih authorization';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

-- O solicitado realizado (performed_at gravado) não some nem perde a marca.
CREATE OR REPLACE FUNCTION rota_regulation_requested_procedure_guard() RETURNS trigger AS $fn$
BEGIN
  IF TG_OP = 'DELETE' THEN
    IF to_jsonb(OLD) ->> 'performed_at' IS NOT NULL THEN
      RAISE EXCEPTION 'regulation_requested_procedures: DELETE refused (performed)';
    END IF;
    RETURN OLD;
  END IF;
  IF to_jsonb(OLD) ->> 'performed_at' IS NOT NULL AND to_jsonb(NEW) ->> 'performed_at' IS NULL THEN
    RAISE EXCEPTION 'regulation_requested_procedures: performed_at is never cleared';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION rota_authorization_number_range_guard() RETURNS trigger AS $fn$
DECLARE
  moving text[] := ARRAY['next_number', 'active', 'updated_at'];
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'authorization_number_ranges: DELETE refused';
  END IF;
  IF (to_jsonb(NEW) - moving) IS DISTINCT FROM (to_jsonb(OLD) - moving) THEN
    RAISE EXCEPTION 'authorization_number_ranges: only next_number and active change';
  END IF;
  IF NEW.next_number < OLD.next_number THEN
    RAISE EXCEPTION 'authorization_number_ranges: next_number never goes back';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION rota_fpo_reservation_guard() RETURNS trigger AS $fn$
DECLARE
  moving text[] := ARRAY['released_at', 'moved_to_reservation_id'];
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'fpo_reservations: DELETE refused';
  END IF;
  IF (to_jsonb(NEW) - moving) IS DISTINCT FROM (to_jsonb(OLD) - moving) THEN
    RAISE EXCEPTION 'fpo_reservations: only released_at or moved_to_reservation_id change';
  END IF;
  IF OLD.released_at IS NOT NULL OR OLD.moved_to_reservation_id IS NOT NULL THEN
    RAISE EXCEPTION 'fpo_reservations: a reservation is released or moved once';
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION rota_fpo_import_guard() RETURNS trigger AS $fn$
DECLARE
  moving text[];
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'fpo_imports: DELETE refused';
  END IF;
  IF TG_OP = 'INSERT' THEN
    IF NEW.status IS DISTINCT FROM 'validated' OR NEW.version IS DISTINCT FROM 1 THEN
      RAISE EXCEPTION 'fpo_imports: an import is born validated, at version 1';
    END IF;
    RETURN NEW;
  END IF;
  IF NEW.version IS DISTINCT FROM OLD.version + 1 THEN
    RAISE EXCEPTION 'fpo_imports: UPDATE refused (version must rise by 1)';
  END IF;
  moving := CASE
    WHEN OLD.status = 'validated' AND NEW.status = 'applied' THEN ARRAY['report', 'applied_at', 'applied_by_user_id']
    WHEN OLD.status = 'validated' AND NEW.status = 'discarded' THEN ARRAY[]::text[]
  END;
  IF moving IS NULL THEN
    RAISE EXCEPTION 'fpo_imports: status % -> % refused', OLD.status, NEW.status;
  END IF;
  moving := moving || ARRAY['status', 'version', 'updated_at'];
  IF (to_jsonb(NEW) - moving) IS DISTINCT FROM (to_jsonb(OLD) - moving) THEN
    RAISE EXCEPTION 'fpo_imports: only the columns of the % -> % step change', OLD.status, NEW.status;
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

DO $do$
DECLARE
  item text;
BEGIN
  IF to_regclass('public.regulation_requested_procedures') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS regulation_requested_procedures_performed_guard ON regulation_requested_procedures';
    EXECUTE 'CREATE TRIGGER regulation_requested_procedures_performed_guard BEFORE UPDATE OR DELETE ON regulation_requested_procedures
      FOR EACH ROW EXECUTE FUNCTION rota_regulation_requested_procedure_guard()';
  END IF;
  IF to_regclass('public.authorization_number_ranges') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS authorization_number_ranges_guard ON authorization_number_ranges';
    EXECUTE 'CREATE TRIGGER authorization_number_ranges_guard BEFORE UPDATE OR DELETE ON authorization_number_ranges
      FOR EACH ROW EXECUTE FUNCTION rota_authorization_number_range_guard()';
  END IF;
  IF to_regclass('public.fpo_reservations') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS fpo_reservations_guard ON fpo_reservations';
    EXECUTE 'CREATE TRIGGER fpo_reservations_guard BEFORE UPDATE OR DELETE ON fpo_reservations
      FOR EACH ROW EXECUTE FUNCTION rota_fpo_reservation_guard()';
  END IF;
  IF to_regclass('public.fpo_imports') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS fpo_imports_guard ON fpo_imports';
    EXECUTE 'CREATE TRIGGER fpo_imports_guard BEFORE INSERT OR UPDATE OR DELETE ON fpo_imports
      FOR EACH ROW EXECUTE FUNCTION rota_fpo_import_guard()';
  END IF;
  FOREACH item IN ARRAY ARRAY['fpo_lines', 'regulation_apac_settings'] LOOP
    IF to_regclass('public.' || item) IS NOT NULL THEN
      EXECUTE format('DROP TRIGGER IF EXISTS %I ON %I', item || '_no_delete', item);
      EXECUTE format('CREATE TRIGGER %I BEFORE DELETE ON %I FOR EACH ROW EXECUTE FUNCTION rota_no_delete()',
                     item || '_no_delete', item);
    END IF;
  END LOOP;
  FOREACH item IN ARRAY ARRAY['apac_exports', 'oci_queue_exports'] LOOP
    IF to_regclass('public.' || item) IS NOT NULL THEN
      EXECUTE format('DROP TRIGGER IF EXISTS %I ON %I', item || '_reencryption_only', item);
      EXECUTE format('CREATE TRIGGER %I BEFORE UPDATE OR DELETE ON %I FOR EACH ROW EXECUTE FUNCTION rota_reencryption_only(''file'')',
                     item || '_reencryption_only', item);
    END IF;
  END LOOP;
  IF to_regclass('public.apac_export_links') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS apac_export_links_append_only ON apac_export_links';
    EXECUTE 'CREATE TRIGGER apac_export_links_append_only BEFORE UPDATE OR DELETE ON apac_export_links
      FOR EACH ROW EXECUTE FUNCTION rota_append_only()';
  END IF;
  FOREACH item IN ARRAY ARRAY['regulation_laudos', 'regulation_requested_procedures', 'authorization_number_ranges', 'fpo_lines',
                              'fpo_reservations', 'regulation_apac_settings', 'fpo_imports', 'apac_exports', 'oci_queue_exports',
                              'apac_export_links'] LOOP
    IF to_regclass('public.' || item) IS NOT NULL THEN
      EXECUTE format('DROP TRIGGER IF EXISTS %I ON %I', item || '_append_only_truncate', item);
      EXECUTE format('CREATE TRIGGER %I BEFORE TRUNCATE ON %I FOR EACH STATEMENT EXECUTE FUNCTION rota_append_only()',
                     item || '_append_only_truncate', item);
    END IF;
  END LOOP;
END
$do$;
