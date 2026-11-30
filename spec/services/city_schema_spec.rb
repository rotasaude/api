require "rails_helper"

# Schema dos bancos de cidade (spec banco-por-cidade §4, Plano 4). Os exemplos que
# migram usam um banco descartável DE VERDADE: DDL dentro da transação de fixture
# seria desfeito e invisível às outras conexões.
RSpec.describe CitySchema do
  self.use_transactional_tests = false

  let(:scratch) { ScratchDatabases.new_name }

  after { ScratchDatabases.drop!(scratch) }

  def versions_on_disk
    Dir[Rails.root.join("db/city_migrate/*.rb").to_s].map { |f| File.basename(f).to_i }.sort
  end

  def recorded_versions(database)
    ScratchDatabases.superuser(database) { |c| c.exec("SELECT version FROM schema_migrations ORDER BY 1").column_values(0).map(&:to_i) }
  end

  it "keeps sslmode from the city URL query in the ad-hoc config" do
    expect(described_class.db_config_for("postgres://u:p@h:5432/d?sslmode=require").configuration_hash[:sslmode])
      .to eq("require")
  end

  it "expects the highest version in db/city_migrate" do
    expect(described_class.expected_version).to eq(versions_on_disk.max)
  end

  it "migrates an empty database from zero to the expected version, and the second run is a no-op" do
    ScratchDatabases.create!(scratch)
    url = ScratchDatabases.url(scratch)

    expect(described_class.migrate!(url)).to eq(described_class.expected_version)
    expect(described_class.migrate!(url)).to eq(described_class.expected_version)
    expect(described_class.current_version(url)).to eq(described_class.expected_version)
    expect(recorded_versions(scratch)).to eq(versions_on_disk)
  end

  it "gives ActiveRecord::Base back its own database after migrating a city" do
    ScratchDatabases.create!(scratch)
    original = ActiveRecord::Base.connection_db_config.database

    described_class.migrate!(ScratchDatabases.url(scratch))

    expect(ActiveRecord::Base.connection_db_config.database).to eq(original)
  end

  # O dump db/city_schema.rb (city:test_databases, city:dev_up) e as migrations
  # (provisionamento, rollout) precisam produzir o MESMO schema.
  # rota_saude_test_city_b é carregado pelo dump.
  it "produces from the migrations exactly the schema of db/city_schema.rb" do
    ScratchDatabases.create!(scratch)
    described_class.migrate!(ScratchDatabases.url(scratch))

    expect(schema_fingerprint(scratch)).to eq(schema_fingerprint(TEST_CITY_B_DATABASE))
  end

  # rota_saude_test_city_b é carregado do dump (db/city_schema.rb, que não
  # representa trigger) — a proteção só existe ali porque city:test_databases
  # roda db/city_triggers.sql depois de carregar o dump (load_city_schema).
  it "loads the append-only triggers into a database restored from the dump" do
    names = schema_fingerprint(TEST_CITY_B_DATABASE)[:triggers].map { |(_table, tgname, _def)| tgname }

    expect(names).to include("protocol_contributions_append_only", "protocol_signatures_append_only",
                             "protocol_activations_append_only", "report_snapshots_immutable",
                             "consents_guard", "protocol_definitions_guard",
                             "consent_terms_append_only", "memberships_guard", "users_no_delete",
                             "attendances_born_waiting")
  end

  # Módulo 21c (ADR 0038): o dump não representa trigger; um banco de cidade novo
  # (dump + city_triggers.sql) tem de nascer com todos os do 21c.
  it "loads the 21c lab quality triggers into a database restored from the dump" do
    names = schema_fingerprint(TEST_CITY_B_DATABASE)[:triggers].map { |(_table, tgname, _def)| tgname }
    append_only = %w[lab_qc_lot_barcodes lab_qc_targets lab_qc_values lab_qc_rules lab_eqa_rounds lab_eqa_annual_reports
                     lab_supply_lots lab_supply_movements].map { |t| "#{t}_append_only" }
    no_delete = %w[lab_instruments lab_qc_materials lab_supplies].map { |t| "#{t}_no_delete" }
    truncate = %w[lab_instruments lab_qc_materials lab_qc_lots lab_qc_lot_barcodes lab_qc_targets lab_qc_runs lab_qc_values lab_qc_rules
                  lab_qc_blocks lab_qc_exceptions lab_qc_review_items lab_eqa_rounds lab_eqa_annual_reports lab_supplies lab_supply_lots
                  lab_supply_movements lab_supply_in_use].map { |t| "#{t}_append_only_truncate" }

    expect(names).to include("lab_qc_runs_guard", "lab_qc_lots_guard", "lab_qc_blocks_guard", "lab_qc_review_items_guard",
                             "lab_supply_in_use_guard", "lab_supply_movements_balance", "lab_qc_exceptions_reencryption_only",
                             *append_only, *no_delete, *truncate)
  end

  # Módulo 22 (ADR 0039): o dump não representa trigger; um banco de cidade novo
  # (dump + city_triggers.sql) tem de nascer com as guardas do faturamento.
  it "loads the 22 billing triggers into a database restored from the dump" do
    names = schema_fingerprint(TEST_CITY_B_DATABASE)[:triggers].map { |(_table, tgname, _def)| tgname }
    truncate = %w[performed_procedures billing_periods billing_exports].map { |t| "#{t}_append_only_truncate" }

    expect(names).to include("performed_procedures_guard", "billing_periods_guard", "billing_exports_reencryption_only", *truncate)
  end

  # Módulo 24a (ADR 0042; revisão final, I4): o dump não representa trigger;
  # um banco de cidade novo (dump + city_triggers.sql) tem de nascer com as
  # guardas do cadastro territorial, as duas re-cifras das versões, o
  # no-delete de domicílio e família e o truncate das seis tabelas.
  it "loads the 24a territory registry triggers into a database restored from the dump" do
    names = schema_fingerprint(TEST_CITY_B_DATABASE)[:triggers].map { |(_table, tgname, _def)| tgname }
    tables = %w[micro_areas households household_versions families individual_registrations individual_registration_versions]

    expect(names).to include("individual_registrations_guard", "micro_areas_guard", "families_guard",
                             "household_versions_reencryption_only", "individual_registration_versions_reencryption_only",
                             "households_no_delete", "families_no_delete", *tables.map { |t| "#{t}_append_only_truncate" })
  end

  # Módulo 27a (ADR 0045): o dump não representa trigger; um banco de cidade
  # novo (dump + city_triggers.sql) tem de nascer com a guarda de saldo, as
  # re-cifras, as guardas de transferência, ajuste e vínculo, os só-acréscimo,
  # os no-delete e o truncate das 15 tabelas (o lote troca o só-acréscimo pela
  # guarda do 27b).
  it "loads the 27a pharmacy triggers into a database restored from the dump" do
    names = schema_fingerprint(TEST_CITY_B_DATABASE)[:triggers].map { |(_table, tgname, _def)| tgname }
    tables = %w[stock_locations stock_location_staff pharmacy_settings stock_minimums stock_lots stock_entries stock_openings stock_transfers
                stock_transfer_items stock_adjustments external_prescriptions external_prescription_items dispensations dispensation_items
                stock_movements]

    expect(names).to include("stock_movements_balance", "stock_movements_reencryption_only", "dispensations_reencryption_only",
                             "external_prescriptions_reencryption_only", "external_prescription_items_reencryption_only",
                             "stock_transfers_guard", "stock_transfer_items_guard", "stock_adjustments_guard", "stock_location_staff_guard",
                             "dispensation_items_lot_item",
                             # Módulo 27 insumos (A10): o item dispensado passou à re-cifra do motivo da exceção.
                             "dispensation_items_reencryption_only",
                             *%w[stock_entries].map { |t| "#{t}_append_only" },
                             *%w[stock_locations stock_minimums pharmacy_settings].map { |t| "#{t}_no_delete" },
                             *tables.map { |t| "#{t}_append_only_truncate" })
  end

  # Módulo 27b (Task 9): a abertura troca o só-acréscimo pela guarda do desfazer; a saída
  # externa tem guarda, itens só de acréscimo e truncate recusado.
  it "loads the 27b external exit and opening guards into a database restored from the dump" do
    names = schema_fingerprint(TEST_CITY_B_DATABASE)[:triggers].map { |(_table, tgname, _def)| tgname }

    expect(names).to include("stock_openings_guard", "stock_openings_append_only_truncate", "stock_external_exits_guard",
                             "stock_external_exits_append_only_truncate", "stock_external_exit_items_append_only",
                             "stock_external_exit_items_append_only_truncate")
    expect(names).not_to include("stock_openings_append_only")
  end

  # Módulo 27b (Task 10): o envio. Guardas de ajustes, remessa, parte e registro; o
  # link só de acréscimo; truncate recusado nas cinco tabelas.
  it "loads the 27b submission triggers into a database restored from the dump" do
    names = schema_fingerprint(TEST_CITY_B_DATABASE)[:triggers].map { |(_table, tgname, _def)| tgname }
    tables = %w[bnafar_settings bnafar_submissions bnafar_batches bnafar_records bnafar_movement_links]

    expect(names).to include("bnafar_settings_guard", "bnafar_submissions_guard", "bnafar_batches_guard", "bnafar_records_guard",
                             "bnafar_movement_links_append_only", *tables.map { |t| "#{t}_append_only_truncate" })
  end

  # Módulo 27b (Task 14): a importação do saldo inicial e as linhas lidas têm
  # guarda (situação, versão, arquivo) e truncate recusado.
  it "loads the 27b opening import triggers into a database restored from the dump" do
    names = schema_fingerprint(TEST_CITY_B_DATABASE)[:triggers].map { |(_table, tgname, _def)| tgname }

    expect(names).to include("opening_imports_guard", "opening_import_rows_guard", "opening_imports_append_only_truncate",
                             "opening_import_rows_append_only_truncate")
  end

  # Módulo 26c (Task 5; Q17; Task 12, Q25): os ajustes, o estado por pedido e
  # as remessas nunca somem; a remessa tem guarda (payload só a NULL,
  # resposta uma vez e só sem resposta HTTP); truncate recusado nas três.
  it "loads the 26c triggers into a database restored from the dump" do
    names = schema_fingerprint(TEST_CITY_B_DATABASE)[:triggers].map { |(_table, tgname, _def)| tgname }
    tables = %w[regulation_rnds_settings regulation_rnds_syncs regulation_rnds_deliveries]

    expect(names).to include("regulation_rnds_deliveries_guard", *tables.map { |t| "#{t}_no_delete" },
                             *tables.map { |t| "#{t}_append_only_truncate" })
  end

  # Módulo 26b (Task 3; Q17, pré-voo B2, B6, A-c10): as guardas das faixas,
  # das reservas e da importação da FPO, o no-delete da FPO e dos ajustes, a
  # re-cifra das remessas e o truncate das nove tabelas; a guarda da
  # autorização redefinida (número, estágio, validade da AIH, motivo do teto) e
  # a do pedido com o tipo da autorização.
  it "loads the 26b triggers into a database restored from the dump" do
    names = schema_fingerprint(TEST_CITY_B_DATABASE)[:triggers].map { |(_table, tgname, _def)| tgname }
    tables = %w[regulation_laudos regulation_requested_procedures authorization_number_ranges fpo_lines fpo_reservations
                regulation_apac_settings fpo_imports apac_exports oci_queue_exports]

    expect(names).to include("authorization_number_ranges_guard", "fpo_reservations_guard", "fpo_imports_guard", "fpo_lines_no_delete",
                             "regulation_apac_settings_no_delete", "apac_exports_reencryption_only", "oci_queue_exports_reencryption_only",
                             "regulation_authorizations_guard", *tables.map { |t| "#{t}_append_only_truncate" })
    sources = ScratchDatabases.superuser(TEST_CITY_B_DATABASE) do |c|
      c.exec("SELECT proname, prosrc FROM pg_proc WHERE proname IN ('rota_regulation_authorization_guard', 'rota_regulation_request_guard')")
       .values.to_h
    end
    expect(sources.fetch("rota_regulation_authorization_guard")).to include("ceiling_override_reason", "valid_until_competence")
    expect(sources.fetch("rota_regulation_request_guard")).to include("authorization_kind")
  end

  # Módulo 27b (Task 3): o lote deixa o só-acréscimo pela guarda do BNAFAR; o
  # truncate segue recusado.
  it "loads the 27b stock lot guard into a database restored from the dump" do
    names = schema_fingerprint(TEST_CITY_B_DATABASE)[:triggers].map { |(_table, tgname, _def)| tgname }

    expect(names).to include("stock_lots_bnafar_guard", "stock_lots_append_only_truncate")
    expect(names).not_to include("stock_lots_append_only")
  end

  # Módulo 27 insumos (Task 3; pré-voo A5): o guarda de saldo de um banco
  # restaurado do dump também confere a quarta chave copiada do lote.
  it "loads the 27 supplies stock key into the balance guard of a database restored from the dump" do
    source = ScratchDatabases.superuser(TEST_CITY_B_DATABASE) do |c|
      c.exec("SELECT prosrc FROM pg_proc WHERE proname = 'rota_stock_balance_guard'").getvalue(0, 0)
    end

    expect(source).to include("supply_catalog_item_id differs from the lot")
    expect(schema_fingerprint(TEST_CITY_B_DATABASE)[:triggers].map { |(_table, tgname, _def)| tgname }).to include("stock_movements_balance")
  end

  # Módulo 27 insumos (Task 7; pré-voo A5, A10, A16): as guardas das regras
  # de cota e da inscrição, o só-acréscimo dos eventos, o truncate recusado
  # nas três; o item dispensado troca o só-acréscimo pela re-cifra do motivo
  # da exceção, e o guarda do item confere o material do lote.
  it "loads the 27 supply programs triggers into a database restored from the dump" do
    names = schema_fingerprint(TEST_CITY_B_DATABASE)[:triggers].map { |(_table, tgname, _def)| tgname }
    tables = %w[supply_quota_rules supply_enrollments supply_enrollment_events]

    expect(names).to include("supply_quota_rules_guard", "supply_enrollments_guard", "supply_enrollment_events_append_only",
                             "dispensation_items_reencryption_only", "dispensations_reencryption_only",
                             *tables.map { |t| "#{t}_append_only_truncate" })
    expect(names).not_to include("dispensation_items_append_only")
    source = ScratchDatabases.superuser(TEST_CITY_B_DATABASE) do |c|
      c.exec("SELECT prosrc FROM pg_proc WHERE proname = 'rota_dispensation_item_insert_guard'").getvalue(0, 0)
    end
    expect(source).to include("supply_catalog_item_id differs from the lot")
  end

  # Módulo 28 (ADR 0046): o dump não representa trigger; um banco de cidade
  # novo (dump + city_triggers.sql) tem de nascer com as guardas dos itens
  # odontológicos da consulta, os só-acréscimo, a re-cifra da etapa da
  # prótese, as guardas de plano, item, endodontia e prótese, o no-delete do
  # perfil do CEO e o truncate das 13 tabelas.
  it "loads the 28 oral health triggers into a database restored from the dump" do
    names = schema_fingerprint(TEST_CITY_B_DATABASE)[:triggers].map { |(_table, tgname, _def)| tgname }
    items = %w[dental_procedures dental_chart_events periodontal_screenings periodontal_charts endodontic_sessions periodontal_sites]
    tables = %w[ceo_profiles dental_auxiliary_procedures dental_procedures dental_chart_events dental_treatment_plans
                dental_treatment_plan_items periodontal_screenings periodontal_charts periodontal_sites endodontic_treatments
                endodontic_sessions dental_prosthesis_orders dental_prosthesis_stages]

    expect(names).to include("dental_treatment_plans_guard", "dental_treatment_plan_items_guard", "endodontic_treatments_guard",
                             "dental_prosthesis_orders_guard", "dental_prosthesis_stages_reencryption_only", "ceo_profiles_no_delete",
                             *items.map { |t| "#{t}_items_guard" },
                             *items.map { |t| "#{t}_append_only" },
                             *tables.map { |t| "#{t}_append_only_truncate" })
  end

  # Módulo 29 (ADR 0047): o dump não representa trigger; um banco de cidade
  # novo (dump + city_triggers.sql) tem de nascer com as guardas da dose, do
  # frasco, da excursão, do bloqueio de lote e do vínculo da sala, os só-acréscimo da leitura e da
  # conferência, os no-delete e o truncate das 12 tabelas.
  it "loads the 29 vaccination room triggers into a database restored from the dump" do
    names = schema_fingerprint(TEST_CITY_B_DATABASE)[:triggers].map { |(_table, tgname, _def)| tgname }
    tables = %w[vaccination_settings vaccine_rooms vaccine_room_staff immunizations rnds_outbox vial_openings stock_lot_blocks
                cold_chain_equipments cold_chain_readings cold_chain_excursions vaccination_record_checks vaccination_statuses]

    expect(names).to include("immunizations_guard", "vial_openings_guard", "cold_chain_excursions_guard", "vaccine_room_staff_guard",
                             "stock_lot_blocks_guard",
                             *%w[cold_chain_readings vaccination_record_checks].map { |t| "#{t}_append_only" },
                             *%w[vaccine_rooms cold_chain_equipments rnds_outbox vaccination_settings].map { |t| "#{t}_no_delete" },
                             *tables.map { |t| "#{t}_append_only_truncate" })
  end

  # Módulo 30 (ADR 0048): o dump não representa trigger; um banco de cidade
  # novo (dump + city_triggers.sql) tem de nascer com as guardas do passageiro,
  # da parada e do aviso, as re-cifras, os só-acréscimo, os no-delete e o
  # truncate das 18 tabelas.
  it "loads the 30 sanitary transport triggers into a database restored from the dump" do
    names = schema_fingerprint(TEST_CITY_B_DATABASE)[:triggers].map { |(_table, tgname, _def)| tgname }
    tables = %w[transport_settings transport_vehicles transport_drivers transport_destinations transport_series transport_trips
                transport_trip_stops transport_trip_passengers transport_trip_logs transport_attendance_corrections
                transport_pending_items transport_trip_notices tfd_cases tfd_case_events tfd_legs tfd_allowances tfd_payments
                tfd_accountability]

    expect(names).to include("transport_trip_passengers_guard", "transport_trip_stops_guard", "transport_trip_notices_guard",
                             *%w[transport_attendance_corrections tfd_case_events tfd_accountability].map { |t| "#{t}_reencryption_only" },
                             *%w[transport_trip_logs tfd_allowances tfd_payments].map { |t| "#{t}_append_only" },
                             *%w[transport_settings transport_vehicles transport_drivers transport_destinations transport_series
                                 transport_trips tfd_cases tfd_legs].map { |t| "#{t}_no_delete" },
                             *tables.map { |t| "#{t}_append_only_truncate" })
  end

  # Módulo 33 (ADR 0051): o dump não representa trigger nem sequência; um banco
  # de cidade novo (dump + city_triggers.sql) tem de nascer com as guardas da
  # ouvidoria, as re-cifras, o só-acréscimo da satisfação, os no-delete (com o
  # dos setores), o truncate das 14 tabelas e a sequência do protocolo.
  it "loads the 33 ombudsman triggers and the protocol sequence into a database restored from the dump" do
    names = schema_fingerprint(TEST_CITY_B_DATABASE)[:triggers].map { |(_table, tgname, _def)| tgname }
    tables = %w[departments ombudsman_responders ombudsman_subjects ombudsman_settings ombudsman_manifestations ombudsman_events
                ombudsman_forwardings ombudsman_identity_accesses ombudsman_attachments ombudsman_reopen_requests
                ombudsman_satisfaction_responses ombudsman_notices ombudsman_annual_reports ombudsman_daily_runs]

    expect(names).to include(*%w[manifestations subjects forwardings attachments reopen_requests notices annual_reports]
                                .map { |t| "ombudsman_#{t}_guard" },
                             "ombudsman_events_reencryption_only", "ombudsman_identity_accesses_reencryption_only",
                             "ombudsman_satisfaction_responses_append_only",
                             *%w[departments ombudsman_responders ombudsman_subjects ombudsman_settings ombudsman_daily_runs]
                                .map { |t| "#{t}_no_delete" },
                             *tables.map { |t| "#{t}_append_only_truncate" })
    sequence = ScratchDatabases.superuser(TEST_CITY_B_DATABASE) { |c| c.exec("SELECT to_regclass('public.ombudsman_protocol_seq')").getvalue(0, 0) }
    expect(sequence).to eq("ombudsman_protocol_seq")
  end

  # Módulo 35a (ADR 0054; plano, Tasks 2–4): o dump não representa trigger;
  # um banco de cidade novo (dump + city_triggers.sql) tem de nascer com as
  # guardas do território (par de vizinhos, só-acréscimo dos parâmetros), da
  # inspeção (produto, amostra, falta de estoque, só-acréscimo do boletim) e da
  # vigilância (leitura, tarefa, LIRAa, bloqueio, caso), os no-delete (menos o
  # da cadência) e o truncate das 24 tabelas do módulo.
  it "loads the 35a triggers into a database restored from the dump" do
    names = schema_fingerprint(TEST_CITY_B_DATABASE)[:triggers].map { |(_table, tgname, _def)| tgname }
    tables = %w[city_blocks city_block_neighbors household_vector_profiles vector_cadences vector_cycles
                vector_parameter_versions vector_control_settings
                vector_products vector_inspections vector_inspection_deposits vector_inspection_measures vector_samples
                vector_stock_shortfalls
                ovitraps ovitrap_readings vector_tasks liraa_surveys liraa_strata liraa_stratum_blocks liraa_draw_items
                transmission_blocks transmission_block_areas transmission_block_cases transmission_block_cycles]

    expect(tables.size).to eq(24)
    expect(names).to include(*%w[city_block_neighbors vector_products vector_samples vector_stock_shortfalls
                                 ovitraps ovitrap_readings vector_tasks liraa_surveys liraa_strata liraa_stratum_blocks
                                 liraa_draw_items transmission_blocks transmission_block_cases].map { |t| "#{t}_guard" },
                             *%w[vector_parameter_versions vector_inspections vector_inspection_deposits vector_inspection_measures
                                 transmission_block_areas].map { |t| "#{t}_append_only" },
                             *%w[city_blocks household_vector_profiles vector_cycles vector_control_settings
                                 transmission_block_cycles].map { |t| "#{t}_no_delete" },
                             *tables.map { |t| "#{t}_append_only_truncate" })
    # A cadência aceita DELETE (o PUT /cadences troca a lista inteira; Task 8).
    expect(names).not_to include("vector_cadences_no_delete")
  end

  # Módulo 23 (revisão final, I1): o db/city_triggers.sql do HEAD recria a
  # guarda dos pedidos do módulo 17 lendo origin_care_line_enrollment_id, que
  # só nasce na 900003. Se a 900002 executasse o arquivo e a 900003 falhasse
  # depois do commit dela, todo UPDATE de pedido quebraria. Uma marca posta na
  # guarda antes da 900002 sobrevive a ela; a 900003 instala o arquivo inteiro.
  it "installs db/city_triggers.sql in the care lines rollout only at 900003, never at 900002" do
    ScratchDatabases.create!(scratch)
    url = ScratchDatabases.url(scratch)
    migrate_to = ->(version) { described_class.send(:with_city_connection, url) { |c| c.pool.migration_context.migrate(version) } }
    guard_source = -> { ScratchDatabases.superuser(scratch) { |c| c.exec("SELECT prosrc FROM pg_proc WHERE proname = 'rota_appointment_request_guard'").getvalue(0, 0) } }
    care_triggers = lambda do
      ScratchDatabases.superuser(scratch) do |c|
        c.exec("SELECT tgname FROM pg_trigger WHERE tgname LIKE 'care_line_enrollments_%' AND NOT tgisinternal").column_values(0)
      end
    end

    migrate_to.call(versions_on_disk.select { |v| v < 20_261_022_900_002 }.max)
    ScratchDatabases.superuser(scratch) do |c|
      c.exec("CREATE OR REPLACE FUNCTION rota_appointment_request_guard() RETURNS trigger AS $fn$ BEGIN /* i1-marker */ RETURN COALESCE(NEW, OLD); END; $fn$ LANGUAGE plpgsql")
    end

    migrate_to.call(20_261_022_900_002)
    expect(guard_source.call).to include("i1-marker")
    expect(care_triggers.call).to be_empty

    migrate_to.call(20_261_022_900_003)
    expect(guard_source.call).not_to include("i1-marker")
    expect(guard_source.call).to include("origin_care_line_enrollment_id")
    expect(care_triggers.call).to include("care_line_enrollments_guard")
  end

  it "backfills versions below the highest recorded one and never records a higher one" do
    ScratchDatabases.create!(scratch)
    url = ScratchDatabases.url(scratch)
    described_class.migrate!(url)
    lowest, highest = versions_on_disk.first, versions_on_disk.last

    ScratchDatabases.superuser(scratch) { |c| c.exec("DELETE FROM schema_migrations WHERE version <> '#{highest}'") }
    expect(described_class.backfill_versions!(url)).to eq(highest)
    expect(recorded_versions(scratch)).to eq(versions_on_disk)

    ScratchDatabases.superuser(scratch) { |c| c.exec("DELETE FROM schema_migrations WHERE version <> '#{lowest}'") }
    expect(described_class.backfill_versions!(url)).to eq(lowest)
    expect(recorded_versions(scratch)).to eq([ lowest ])
  end

  it "redacts the credentials of any database URL in a message" do
    text = "falhou em postgres://rota_city_x:s3gr3d0@db:5432/rota_saude_city_x e postgresql://u:p@h/d"

    expect(described_class.redact(text)).to eq("falhou em postgres://***@db:5432/rota_saude_city_x e postgresql://***@h/d")
  end

  describe ".behind?" do
    it "is true when the catalog records a lower version, or none, and false when it is current" do
      expected = described_class.expected_version

      expect(described_class.behind?(City.new(schema_version: (expected - 1).to_s))).to be(true)
      expect(described_class.behind?(City.new(schema_version: nil))).to be(true)
      expect(described_class.behind?(City.new(schema_version: expected.to_s))).to be(false)
    end
  end

  def schema_fingerprint(database)
    ignored = "('probes', 'schema_migrations', 'ar_internal_metadata')"
    ScratchDatabases.superuser(database) do |conn|
      {
        columns: conn.exec(<<~SQL).values,
          SELECT table_name, column_name, data_type, is_nullable, column_default
          FROM information_schema.columns
          WHERE table_schema = 'public' AND table_name NOT IN #{ignored}
          ORDER BY 1, 2
        SQL
        indexes: conn.exec(<<~SQL).values,
          SELECT tablename, indexname, indexdef FROM pg_indexes
          WHERE schemaname = 'public' AND tablename NOT IN #{ignored}
          ORDER BY 1, 2
        SQL
        constraints: conn.exec(<<~SQL).values,
          SELECT rel.relname, con.conname, pg_get_constraintdef(con.oid)
          FROM pg_constraint con
          JOIN pg_class rel ON rel.oid = con.conrelid
          JOIN pg_namespace ns ON ns.oid = rel.relnamespace
          WHERE ns.nspname = 'public' AND rel.relname NOT IN #{ignored}
          ORDER BY 1, 2
        SQL
        triggers: conn.exec(<<~SQL).values
          SELECT c.relname, t.tgname, pg_get_triggerdef(t.oid)
          FROM pg_trigger t
          JOIN pg_class c ON c.oid = t.tgrelid
          JOIN pg_namespace n ON n.oid = c.relnamespace
          WHERE n.nspname = 'public' AND NOT t.tgisinternal AND c.relname NOT IN #{ignored}
          ORDER BY 1, 2
        SQL
      }
    end
  end
end
