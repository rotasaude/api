require "active_support/core_ext/integer/time"

Rails.application.configure do
  # O processo do bin/city_workers não recarrega código (M1, nota
  # 2026-11-30-jobs-e-workers-evolucao): um reload roda de novo o `connects_to`
  # de SolidQueue::Record e zera CityWorkers::Context, o fork da cidade volta
  # para o banco de plataforma e morre no heartbeat. Como em staging e
  # produção, código novo no worker só entra com restart (docker restart
  # worker-dev). O servidor web segue recarregando.
  config.enable_reloading = ENV["CITY_WORKERS_PROCESS"] != "1"
  config.eager_load = false
  config.consider_all_requests_local = true

  config.cache_store = :solid_cache_store

  config.active_record.migration_error = :page_load
  config.active_record.verbose_query_logs = true

  config.action_mailer.raise_delivery_errors = false
  config.action_mailer.delivery_method = :test

  config.active_support.deprecation = :log

  # false (não o default do Rails para dev): Plano 5 aposentou o banco
  # compartilhado — `primary` aponta para o banco vazio
  # rota_saude_no_city_selected e `platform` é o único config que ainda migra
  # neste processo (fila de cada cidade migra por CityConnection, fora de
  # db:migrate). Sem o flag, `platform` se auto-regeneraria a cada
  # db:migrate/db:prepare; com ele, depois de uma migration em
  # db/platform_migrate/, rode `bin/rails db:schema:dump:platform` e commite
  # o resultado manualmente. Ver README.md.
  config.active_record.dump_schema_after_migration = false

  # Liberar hostnames internos do docker-compose para o Host Authorization.
  # O dashboard (Vite) proxa para "http://api:3000" — sem isso o Rails
  # responde 403 "Blocked hosts: api:3000".
  config.hosts << "api"
  config.hosts << "api:3000"

  config.x.otp_sender = :log

  # Campanhas (ADR 0024): o SMS vai para o log do api, com telefone mascarado.
  config.x.sms_gateway = :log
  # CADSUS (ADR 0028): simulado, sem rede. Ausente (staging, production) → PDQv3.
  config.x.cadsus_backend = :simulated

  # Active Storage (identidade da cidade): MinIO fora de test.
  config.active_storage.service = :minio
end
