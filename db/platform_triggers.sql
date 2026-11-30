-- Triggers do banco de PLATAFORMA. Fonte ÚNICA, no mesmo desenho de
-- db/city_triggers.sql: o dump em Ruby (db/platform_schema.rb) não representa
-- trigger, então um banco construído a partir dele nasce SEM esta proteção.
-- Quem constrói assim é mais gente do que parece: `db:migrate` num banco vazio
-- carrega o schema e marca todas as migrações como aplicadas, sem executar
-- nenhuma — foi assim que a CI rodou a suíte pela primeira vez com o trigger
-- ausente, e é assim que uma plataforma recém-provisionada nasceria.
--
-- Por isso lib/tasks/platform.rake (platform:triggers) executa este arquivo, e
-- bin/migrate o chama depois do db:migrate. Idempotente: pode rodar quantas
-- vezes for preciso.
--
-- O conteúdo é o estado CORRENTE do trigger. Histórico: 20260917000002/3
-- protegiam só maintenance.%; 20260927300002 (F-07.11, fechamento do módulo
-- 07) estendeu a imutabilidade a toda a trilha de plataforma. Mudança futura
-- no trigger muda ESTE arquivo, e a migração que a aplica executa este
-- arquivo — nunca duas cópias do corpo.
--
-- O que isto defende: bug de aplicação, update_all/delete_all, um psql aberto
-- com o papel da aplicação. O que NÃO defende: o dono das tabelas, que sempre
-- pode DROP TRIGGER — como já diz o cabeçalho de db/city_triggers.sql.

-- Toda a trilha de plataforma é imutável (ADR-0014/0020; F-07.11): só
-- published_at pode mudar (é o outbox, ADR-0004). DELETE: auditoria de
-- manutenção nunca; o resto só além da retenção de 12 meses — o TTL de uma
-- purga futura, imposto pelo banco (mesmo desenho de domain_events em
-- db/city_triggers.sql). occurred_at é timestamp sem fuso gravado em UTC.
CREATE OR REPLACE FUNCTION platform_events_immutable() RETURNS trigger AS $fn$
BEGIN
  IF TG_OP = 'DELETE' THEN
    IF OLD.name LIKE 'maintenance.%' THEN
      RAISE EXCEPTION 'maintenance audit events are immutable: DELETE refused (%)', OLD.name;
    END IF;
    IF OLD.occurred_at >= (now() AT TIME ZONE 'UTC') - interval '12 months' THEN
      RAISE EXCEPTION 'platform events are immutable: DELETE refused inside retention (12 months) (%)', OLD.name;
    END IF;
    RETURN OLD;
  END IF;

  IF NEW.id IS DISTINCT FROM OLD.id
     OR NEW.name IS DISTINCT FROM OLD.name
     OR NEW.payload IS DISTINCT FROM OLD.payload
     OR NEW.occurred_at IS DISTINCT FROM OLD.occurred_at
     OR NEW.created_at IS DISTINCT FROM OLD.created_at THEN
    RAISE EXCEPTION 'platform events are immutable: only published_at may change (%)', OLD.name;
  END IF;

  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

-- DROP + CREATE em vez de CREATE OR REPLACE TRIGGER: o REPLACE só existe do
-- PostgreSQL 14 para cima, e este arquivo precisa valer em qualquer banco que
-- a aplicação aceite. O trigger antigo (só maintenance.%) sai junto.
DROP TRIGGER IF EXISTS platform_events_maintenance_immutable ON platform_events;
DROP FUNCTION IF EXISTS platform_events_maintenance_immutable();
DROP TRIGGER IF EXISTS platform_events_immutable ON platform_events;

CREATE TRIGGER platform_events_immutable
  BEFORE UPDATE OR DELETE ON platform_events
  FOR EACH ROW
  EXECUTE FUNCTION platform_events_immutable();

-- Fuso da cidade (api#27): definido no provisionamento e não muda (decisão do
-- usuário, api#36). Trocar o fuso deslocaria prazos, faltas e o "hoje" da
-- cidade, e os fatos diários já gravados ficariam no fuso antigo.
CREATE OR REPLACE FUNCTION cities_time_zone_immutable() RETURNS trigger AS $fn$
BEGIN
  IF NEW.time_zone IS DISTINCT FROM OLD.time_zone THEN
    RAISE EXCEPTION 'cities.time_zone is set once at provisioning: UPDATE refused (%)', OLD.slug;
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS cities_time_zone_immutable ON cities;

CREATE TRIGGER cities_time_zone_immutable
  BEFORE UPDATE ON cities
  FOR EACH ROW
  EXECUTE FUNCTION cities_time_zone_immutable();

-- Terminologias (ADR 0028; spec 2026-10-05 §4): release ativa nunca muda,
-- release com falha nunca fica ativa, nada ativo ou substituído se apaga. Só
-- status (pelas transições abaixo), activated_at (na ativação) e updated_at
-- mudam.
CREATE OR REPLACE FUNCTION terminology_release_guard() RETURNS trigger AS $fn$
BEGIN
  IF TG_OP = 'DELETE' THEN
    IF OLD.status IN ('active', 'superseded') THEN
      RAISE EXCEPTION 'terminology release % % is immutable: DELETE refused', OLD.kind, OLD.version;
    END IF;
    RETURN OLD;
  END IF;

  IF NEW.id IS DISTINCT FROM OLD.id OR NEW.kind IS DISTINCT FROM OLD.kind
     OR NEW.version IS DISTINCT FROM OLD.version OR NEW.source_sha256 IS DISTINCT FROM OLD.source_sha256
     OR NEW.imported_by IS DISTINCT FROM OLD.imported_by OR NEW.imported_at IS DISTINCT FROM OLD.imported_at
     OR NEW.created_at IS DISTINCT FROM OLD.created_at
     OR (OLD.status <> 'importing' AND NEW.activated_at IS DISTINCT FROM OLD.activated_at) THEN
    RAISE EXCEPTION 'terminology release % % is immutable: only status may change', OLD.kind, OLD.version;
  END IF;

  IF NEW.status IS DISTINCT FROM OLD.status AND NOT (
       (OLD.status = 'importing' AND NEW.status IN ('active', 'failed'))
       OR (OLD.status = 'active' AND NEW.status = 'superseded')) THEN
    RAISE EXCEPTION 'terminology release % %: transition % -> % refused', OLD.kind, OLD.version, OLD.status, NEW.status;
  END IF;

  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

-- O arquivo inteiro roda também em bancos ainda sem estas tabelas (migrações
-- antigas que o executam, platform:triggers): o trigger só é instalado onde a
-- tabela existe.
DO $$
BEGIN
  IF to_regclass('public.terminology_releases') IS NOT NULL THEN
    DROP TRIGGER IF EXISTS terminology_releases_guard ON terminology_releases;
    CREATE TRIGGER terminology_releases_guard
      BEFORE UPDATE OR DELETE ON terminology_releases
      FOR EACH ROW EXECUTE FUNCTION terminology_release_guard();
  END IF;
END $$;

-- Códigos: entram só numa release em importação; não mudam nem saem de
-- release ativa ou substituída.
CREATE OR REPLACE FUNCTION terminology_codes_guard() RETURNS trigger AS $fn$
DECLARE
  release_status text;
  old_release_status text;
BEGIN
  SELECT status INTO release_status FROM terminology_releases
   WHERE id = CASE WHEN TG_OP = 'DELETE' THEN OLD.release_id ELSE NEW.release_id END;

  IF TG_OP = 'INSERT' THEN
    IF release_status IS DISTINCT FROM 'importing' THEN
      RAISE EXCEPTION '% accepts rows only for a release being imported', TG_TABLE_NAME;
    END IF;
    RETURN NEW;
  END IF;

  -- UPDATE também confere a release de ORIGEM: mover a linha (release_id) para uma
  -- release em importação a tiraria de uma ativa sem que NEW a denunciasse.
  IF TG_OP = 'UPDATE' AND OLD.release_id IS DISTINCT FROM NEW.release_id THEN
    SELECT status INTO old_release_status FROM terminology_releases WHERE id = OLD.release_id;
    IF old_release_status IN ('active', 'superseded') THEN
      RAISE EXCEPTION '% rows of an active or superseded release are immutable: moving out of it refused', TG_TABLE_NAME;
    END IF;
  END IF;

  IF release_status IN ('active', 'superseded') THEN
    RAISE EXCEPTION '% rows of an active or superseded release are immutable: % refused', TG_TABLE_NAME, TG_OP;
  END IF;

  IF TG_OP = 'DELETE' THEN
    RETURN OLD;
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

DO $$
DECLARE
  t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['cid10_codes', 'ciap2_codes', 'sigtap_procedures', 'sigtap_procedure_cbos',
                           'sigtap_procedure_cids', 'sigtap_procedure_instruments',
                           'sigtap_procedure_attributes', 'sigtap_financings', 'sigtap_attributes',
                           'sigtap_procedure_compatibilities', 'sigtap_procedure_habilitations'] LOOP
    CONTINUE WHEN to_regclass('public.' || t) IS NULL;
    EXECUTE format('DROP TRIGGER IF EXISTS %I ON %I', t || '_guard', t);
    EXECUTE format('CREATE TRIGGER %I BEFORE INSERT OR UPDATE OR DELETE ON %I FOR EACH ROW ' ||
                   'EXECUTE FUNCTION terminology_codes_guard()', t || '_guard', t);
  END LOOP;
END $$;

-- Catálogo de medicamentos (ADR 0033; spec §3): item nunca é apagado (receitas,
-- REMUME e protocolos das cidades guardam o id); release ativa ou substituída
-- nunca volta, release com falha nunca ativa; as substâncias das listas Anvisa
-- só nascem numa release em importação e nunca mudam.
CREATE OR REPLACE FUNCTION medication_catalog_items_no_delete() RETURNS trigger AS $fn$
BEGIN
  RAISE EXCEPTION 'medication_catalog_items are never deleted';
END;
$fn$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION medication_release_guard() RETURNS trigger AS $fn$
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION '% release is never deleted', TG_TABLE_NAME;
  END IF;
  IF OLD.status IS DISTINCT FROM NEW.status AND NOT (
       (OLD.status = 'importing' AND NEW.status IN ('active', 'failed'))
    OR (OLD.status = 'active' AND NEW.status = 'superseded')) THEN
    RAISE EXCEPTION '% release: % -> % refused', TG_TABLE_NAME, OLD.status, NEW.status;
  END IF;
  RETURN NEW;
END;
$fn$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION anvisa_list_substances_guard() RETURNS trigger AS $fn$
BEGIN
  IF TG_OP = 'INSERT' AND EXISTS (SELECT 1 FROM anvisa_list_releases r WHERE r.id = NEW.release_id AND r.status = 'importing') THEN
    RETURN NEW;
  END IF;
  RAISE EXCEPTION 'anvisa_list_substances accept rows only for a release being imported, and never change';
END;
$fn$ LANGUAGE plpgsql;

DO $$
BEGIN
  IF to_regclass('public.medication_catalog_items') IS NOT NULL THEN
    DROP TRIGGER IF EXISTS medication_catalog_items_no_delete ON medication_catalog_items;
    CREATE TRIGGER medication_catalog_items_no_delete BEFORE DELETE ON medication_catalog_items
      FOR EACH ROW EXECUTE FUNCTION medication_catalog_items_no_delete();
    DROP TRIGGER IF EXISTS medication_catalog_releases_guard ON medication_catalog_releases;
    CREATE TRIGGER medication_catalog_releases_guard BEFORE UPDATE OR DELETE ON medication_catalog_releases
      FOR EACH ROW EXECUTE FUNCTION medication_release_guard();
    DROP TRIGGER IF EXISTS anvisa_list_releases_guard ON anvisa_list_releases;
    CREATE TRIGGER anvisa_list_releases_guard BEFORE UPDATE OR DELETE ON anvisa_list_releases
      FOR EACH ROW EXECUTE FUNCTION medication_release_guard();
    DROP TRIGGER IF EXISTS anvisa_list_substances_guard ON anvisa_list_substances;
    CREATE TRIGGER anvisa_list_substances_guard BEFORE INSERT OR UPDATE OR DELETE ON anvisa_list_substances
      FOR EACH ROW EXECUTE FUNCTION anvisa_list_substances_guard();
  END IF;
END $$;

-- care_line_templates (ADR 0040; plano 2026-10-22 Desvio 12): versão nova é
-- linha nova; nenhuma versão muda nem some.
CREATE OR REPLACE FUNCTION rota_care_line_templates_immutable() RETURNS trigger AS $fn$
BEGIN
  RAISE EXCEPTION 'care_line_templates: immutable (% refused)', TG_OP;
END;
$fn$ LANGUAGE plpgsql;

DO $do$
BEGIN
  IF to_regclass('public.care_line_templates') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS care_line_templates_immutable ON care_line_templates';
    EXECUTE 'CREATE TRIGGER care_line_templates_immutable BEFORE UPDATE OR DELETE ON care_line_templates
      FOR EACH ROW EXECUTE FUNCTION rota_care_line_templates_immutable()';
  END IF;
END
$do$;

-- notifiable_disease_versions / notifiable_diseases (módulo 25; ADR 0043): a
-- lista é versionada; versão nova é linha nova, nenhuma versão muda nem some.
CREATE OR REPLACE FUNCTION rota_notifiable_diseases_immutable() RETURNS trigger AS $fn$
BEGIN
  RAISE EXCEPTION '%: immutable (% refused)', TG_TABLE_NAME, TG_OP;
END;
$fn$ LANGUAGE plpgsql;

DO $do$
BEGIN
  IF to_regclass('public.notifiable_disease_versions') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS notifiable_disease_versions_immutable ON notifiable_disease_versions';
    EXECUTE 'CREATE TRIGGER notifiable_disease_versions_immutable BEFORE UPDATE OR DELETE ON notifiable_disease_versions
      FOR EACH ROW EXECUTE FUNCTION rota_notifiable_diseases_immutable()';
  END IF;
  IF to_regclass('public.notifiable_diseases') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS notifiable_diseases_immutable ON notifiable_diseases';
    EXECUTE 'CREATE TRIGGER notifiable_diseases_immutable BEFORE UPDATE OR DELETE ON notifiable_diseases
      FOR EACH ROW EXECUTE FUNCTION rota_notifiable_diseases_immutable()';
  END IF;
END
$do$;

-- obm_presentations (módulo 27b; contrato Q12): a apresentação do OBM nunca é
-- apagada; a que sai do arquivo fica `active = false`.
CREATE OR REPLACE FUNCTION obm_presentations_no_delete() RETURNS trigger AS $fn$
BEGIN
  RAISE EXCEPTION 'obm_presentations are never deleted';
END;
$fn$ LANGUAGE plpgsql;

DO $do$
BEGIN
  IF to_regclass('public.obm_presentations') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS obm_presentations_no_delete ON obm_presentations';
    EXECUTE 'CREATE TRIGGER obm_presentations_no_delete BEFORE DELETE ON obm_presentations
      FOR EACH ROW EXECUTE FUNCTION obm_presentations_no_delete()';
  END IF;
END
$do$;

-- Catálogo de materiais (módulo 27 — insumos; Task 2, D1/A3): item nunca é
-- apagado (estoque, dispensação e inscrição das cidades guardam o código);
-- release no mesmo molde do catálogo de medicamentos (medication_release_guard:
-- ativa ou substituída nunca volta, com falha nunca ativa, nunca apagada).
CREATE OR REPLACE FUNCTION supply_catalog_items_no_delete() RETURNS trigger AS $fn$
BEGIN
  RAISE EXCEPTION 'supply_catalog_items are never deleted';
END;
$fn$ LANGUAGE plpgsql;

DO $do$
BEGIN
  IF to_regclass('public.supply_catalog_items') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS supply_catalog_items_no_delete ON supply_catalog_items';
    EXECUTE 'CREATE TRIGGER supply_catalog_items_no_delete BEFORE DELETE ON supply_catalog_items
      FOR EACH ROW EXECUTE FUNCTION supply_catalog_items_no_delete()';
    EXECUTE 'DROP TRIGGER IF EXISTS supply_catalog_releases_guard ON supply_catalog_releases';
    EXECUTE 'CREATE TRIGGER supply_catalog_releases_guard BEFORE UPDATE OR DELETE ON supply_catalog_releases
      FOR EACH ROW EXECUTE FUNCTION medication_release_guard()';
  END IF;
END
$do$;
