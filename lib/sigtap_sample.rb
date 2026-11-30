# lib/sigtap_sample.rb
require "fileutils"

# Recorte da Tabela Unificada SIGTAP (ADR 0028; spec 2026-10-05 §4, §9, §10):
# códigos reais de procedimentos da APS, no formato do ZIP oficial — cada
# arquivo de largura fixa com o seu `<arquivo>_layout.txt` (Coluna, Tamanho,
# Inicio, Fim, Tipo). Idade em meses (9999 = sem limite). Os atributos do
# recorte (CBOs, CIDs, idades) servem para teste e para a semente de dev; a
# verdade é a competência importada do DATASUS.
# Módulo 22: códigos e atributos de faturamento de dev (instrumento, CBO, CID) —
# a verdade é a competência importada do DATASUS.
# Módulo 26b: faturamento da SIGTAP (financiamento, rubrica, SH/SP, compatibilidades,
# habilitações e o catálogo de atributos), com os valores reais da 202611 nos códigos do 26b.
module SigtapSample
  LAYOUTS = {
    "tb_procedimento" => [ [ "CO_PROCEDIMENTO", 10, "VARCHAR2" ], [ "NO_PROCEDIMENTO", 250, "VARCHAR2" ],
                           [ "TP_COMPLEXIDADE", 1, "VARCHAR2" ], [ "TP_SEXO", 1, "VARCHAR2" ],
                           [ "QT_MAXIMA_EXECUCAO", 4, "NUMBER" ], [ "QT_DIAS_PERMANENCIA", 4, "NUMBER" ],
                           [ "QT_PONTOS", 4, "NUMBER" ], [ "VL_IDADE_MINIMA", 4, "NUMBER" ],
                           [ "VL_IDADE_MAXIMA", 4, "NUMBER" ], [ "VL_SH", 12, "NUMBER" ], [ "VL_SA", 12, "NUMBER" ],
                           [ "VL_SP", 12, "NUMBER" ], [ "CO_FINANCIAMENTO", 2, "VARCHAR2" ], [ "CO_RUBRICA", 6, "VARCHAR2" ],
                           [ "DT_COMPETENCIA", 6, "VARCHAR2" ] ],
    "rl_procedimento_ocupacao" => [ [ "CO_PROCEDIMENTO", 10, "VARCHAR2" ], [ "CO_OCUPACAO", 6, "VARCHAR2" ],
                                    [ "DT_COMPETENCIA", 6, "VARCHAR2" ] ],
    "rl_procedimento_cid" => [ [ "CO_PROCEDIMENTO", 10, "VARCHAR2" ], [ "CO_CID", 4, "VARCHAR2" ],
                               [ "ST_PRINCIPAL", 1, "VARCHAR2" ], [ "DT_COMPETENCIA", 6, "VARCHAR2" ] ],
    "rl_procedimento_registro" => [ [ "CO_PROCEDIMENTO", 10, "VARCHAR2" ], [ "CO_REGISTRO", 2, "VARCHAR2" ],
                                    [ "DT_COMPETENCIA", 6, "VARCHAR2" ] ],
    "tb_registro" => [ [ "CO_REGISTRO", 2, "VARCHAR2" ], [ "NO_REGISTRO", 50, "VARCHAR2" ],
                       [ "DT_COMPETENCIA", 6, "VARCHAR2" ] ],
    # Módulo 31: atributos complementares (CO_DETALHE, 3 dígitos) e o seu catálogo.
    "rl_procedimento_detalhe" => [ [ "CO_PROCEDIMENTO", 10, "VARCHAR2" ], [ "CO_DETALHE", 3, "VARCHAR2" ],
                                   [ "DT_COMPETENCIA", 6, "VARCHAR2" ] ],
    "tb_detalhe" => [ [ "CO_DETALHE", 3, "VARCHAR2" ], [ "NO_DETALHE", 100, "VARCHAR2" ],
                      [ "DT_COMPETENCIA", 6, "VARCHAR2" ] ],
    # Módulo 26b: financiamento, compatibilidades (os dois registros) e habilitações (layouts do ZIP 202611).
    "tb_financiamento" => [ [ "CO_FINANCIAMENTO", 2, "VARCHAR2" ], [ "NO_FINANCIAMENTO", 100, "VARCHAR2" ],
                            [ "DT_COMPETENCIA", 6, "VARCHAR2" ] ],
    "rl_procedimento_compativel" => [ [ "CO_PROCEDIMENTO_PRINCIPAL", 10, "VARCHAR2" ], [ "CO_REGISTRO_PRINCIPAL", 2, "VARCHAR2" ],
                                      [ "CO_PROCEDIMENTO_COMPATIVEL", 10, "VARCHAR2" ], [ "CO_REGISTRO_COMPATIVEL", 2, "VARCHAR2" ],
                                      [ "TP_COMPATIBILIDADE", 1, "VARCHAR2" ], [ "QT_PERMITIDA", 4, "NUMBER" ],
                                      [ "DT_COMPETENCIA", 6, "VARCHAR2" ] ],
    "rl_procedimento_habilitacao" => [ [ "CO_PROCEDIMENTO", 10, "VARCHAR2" ], [ "CO_HABILITACAO", 4, "VARCHAR2" ],
                                       [ "NU_GRUPO_HABILITACAO", 4, "VARCHAR2" ], [ "DT_COMPETENCIA", 6, "VARCHAR2" ] ]
  }.freeze

  # Módulo 26b (A-n2): o que o recorte "antigo" (write_to com billing: false) não leva — os arquivos e as
  # colunas de tb_procedimento que o leitor do 26b lê como opcionais.
  BILLING_FILES = %w[tb_financiamento rl_procedimento_compativel rl_procedimento_habilitacao tb_detalhe].freeze
  BILLING_COLUMNS = %w[CO_FINANCIAMENTO CO_RUBRICA].freeze

  # código, nome, complexidade, sexo, idade mínima, idade máxima (meses)
  PROCEDURES = [
    [ "0301010064", "CONSULTA MEDICA EM ATENCAO PRIMARIA", "1", "I", 0, 9999 ],
    [ "0301010030", "CONSULTA DE PROFISSIONAIS DE NIVEL SUPERIOR NA ATENCAO PRIMARIA (EXCETO MEDICO)", "1", "I", 0, 9999 ],
    [ "0201020033", "COLETA DE MATERIAL P/ EXAME CITOPATOLOGICO DE COLO UTERINO", "1", "F", 120, 1560 ],
    [ "0301100039", "AFERICAO DE PRESSAO ARTERIAL", "1", "I", 0, 9999 ],
    [ "0301040079", "ESCUTA INICIAL / ORIENTACAO (ACOLHIMENTO A DEMANDA ESPONTANEA)", "1", "I", 0, 9999 ],
    [ "0202020380", "HEMOGRAMA COMPLETO", "2", "I", 0, 9999 ],
    [ "0202010503", "DOSAGEM DE HEMOGLOBINA GLICOSILADA", "2", "I", 0, 9999 ],
    [ "0202030300", "PESQUISA DE ANTICORPOS ANTI-HIV-1 + HIV-2 (ELISA)", "2", "I", 0, 9999 ],
    [ "0203020030", "EXAME ANATOMO-PATOLOGICO PARA CONGELAMENTO / PARAFINA POR PECA CIRURGICA OU POR BIOPSIA (EXCETO COLO UTERINO E MAMA)", "2", "I", 0, 9999 ],
    [ "0202010473", "DOSAGEM DE GLICOSE", "2", "I", 0, 9999 ],
    [ "0202010317", "DOSAGEM DE CREATININA", "2", "I", 0, 9999 ],
    [ "0202010295", "DOSAGEM DE COLESTEROL TOTAL", "2", "I", 0, 9999 ],
    [ "0202010279", "DOSAGEM DE COLESTEROL HDL", "2", "I", 0, 9999 ],
    [ "0202010287", "DOSAGEM DE COLESTEROL LDL", "2", "I", 0, 9999 ],
    [ "0202010678", "DOSAGEM DE TRIGLICERIDEOS", "2", "I", 0, 9999 ],
    [ "0202010694", "DOSAGEM DE UREIA", "2", "I", 0, 9999 ],
    [ "0202010643", "DOSAGEM DE TRANSAMINASE GLUTAMICO-OXALACETICA (TGO)", "2", "I", 0, 9999 ],
    [ "0202010651", "DOSAGEM DE TRANSAMINASE GLUTAMICO-PIRUVICA (TGP)", "2", "I", 0, 9999 ],
    [ "0202060250", "DOSAGEM DE HORMONIO TIREOESTIMULANTE (TSH)", "2", "I", 0, 9999 ],
    [ "0202060381", "DOSAGEM DE TIROXINA LIVRE (T4 LIVRE)", "2", "I", 0, 9999 ],
    [ "0202060217", "DOSAGEM DE GONADOTROFINA CORIONICA HUMANA (HCG, BETA HCG)", "2", "I", 0, 9999 ],
    [ "0202050017", "ANALISE DE CARACTERES FISICOS, ELEMENTOS E SEDIMENTO DA URINA", "2", "I", 0, 9999 ],
    [ "0202040127", "PESQUISA DE OVOS E CISTOS DE PARASITAS", "2", "I", 0, 9999 ],
    # Módulo 22 (ADR 0039): procedimentos da atenção especializada da UPA.
    [ "0301060029", "ATENDIMENTO DE URGENCIA C/ OBSERVACAO ATE 24 HORAS EM ATENCAO ESPECIALIZADA", "2", "I", 0, 9999 ],
    [ "0301060096", "ATENDIMENTO MEDICO EM UNIDADE DE PRONTO ATENDIMENTO", "2", "I", 0, 9999 ],
    [ "0301100012", "ADMINISTRACAO DE MEDICAMENTOS NA ATENCAO ESPECIALIZADA.", "2", "I", 0, 9999 ],
    [ "0301060118", "ACOLHIMENTO COM CLASSIFICACAO DE RISCO", "2", "I", 0, 9999 ],
    [ "0214010015", "GLICEMIA CAPILAR", "2", "I", 0, 9999 ],
    # Módulo 26a (ADR 0044): procedimentos reguláveis da semente de dev
    # (instrumentos conferidos em vendor/regulation/2026-10-28).
    [ "0301010072", "CONSULTA MEDICA EM ATENCAO ESPECIALIZADA", "2", "I", 0, 9999 ],
    [ "0209010037", "ESOFAGOGASTRODUODENOSCOPIA", "2", "I", 0, 9999 ],
    [ "0401010074", "EXERESE DE TUMOR DE PELE E ANEXOS / CISTO SEBACEO / LIPOMA", "2", "I", 0, 9999 ],
    # Módulo 28 (ADR 0046): procedimentos odontológicos da semente de dev (OralHealthCrew).
    [ "0101020066", "APLICACAO DE SELANTE (POR DENTE)", "1", "I", 0, 9999 ],
    [ "0307010031", "RESTAURACAO DE DENTE PERMANENTE ANTERIOR COM RESINA COMPOSTA", "1", "I", 0, 9999 ],
    [ "0307010120", "RESTAURACAO DE DENTE PERMANENTE POSTERIOR COM RESINA COMPOSTA", "1", "I", 0, 9999 ],
    [ "0307020045", "TRATAMENTO ENDODONTICO DE DENTE PERMANENTE BIRRADICULAR", "2", "I", 0, 9999 ],
    [ "0307020053", "TRATAMENTO ENDODONTICO DE DENTE PERMANENTE COM TRES OU MAIS RAIZES", "2", "I", 0, 9999 ],
    [ "0307020061", "TRATAMENTO ENDODONTICO DE DENTE PERMANENTE UNIRRADICULAR", "2", "I", 0, 9999 ],
    [ "0307030032", "RASPAGEM CORONO-RADICULAR (POR SEXTANTE)", "2", "I", 0, 9999 ],
    [ "0414020154", "GENGIVECTOMIA (POR SEXTANTE)", "2", "I", 0, 9999 ],
    [ "0414020162", "GENGIVOPLASTIA (POR SEXTANTE)", "2", "I", 0, 9999 ],
    [ "0414020375", "TRATAMENTO CIRURGICO PERIODONTAL (POR SEXTANTE)", "2", "I", 0, 9999 ],
    [ "0701070137", "PROTESE TOTAL MAXILAR", "2", "I", 0, 9999 ],
    # Módulo 31 (ADR 0049): procedimentos do CAPS da semente de dev (PSYCHOSOCIAL_CODES).
    [ "0301080208", "ATENDIMENTO INDIVIDUAL DE PACIENTE EM CENTRO DE ATENCAO PSICOSSOCIAL", "2", "I", 0, 9999 ],
    [ "0301080216", "ATENDIMENTO EM GRUPO DE PACIENTES EM CENTRO DE ATENCAO PSICOSSOCIAL", "2", "I", 0, 9999 ],
    [ "0301080224", "ATENDIMENTO FAMILIAR EM CENTRO DE ATENCAO PSICOSSOCIAL", "2", "I", 0, 9999 ],
    [ "0301080240", "ATENDIMENTO DOMICILIAR PARA PACIENTES DE CENTRO DE ATENCAO PSICOSSOCIAL E/OU FAMILIARES", "2", "I", 0, 9999 ],
    [ "0301080283", "PRATICAS EXPRESSIVAS E COMUNICATIVAS EM CENTRO DE ATENCAO PSICOSSOCIAL", "2", "I", 0, 9999 ],
    [ "0301080291", "ATENCAO AS SITUACOES DE CRISE EM CENTRO DE ATENCAO PSICOSSOCIAL", "2", "I", 0, 9999 ],
    [ "0301080348", "ACOES DE REABILITACAO PSICOSSOCIAL", "2", "I", 0, 9999 ],
    [ "0301080194", "ACOLHIMENTO DIURNO DE PACIENTE EM CENTRO DE ATENCAO PSICOSSOCIAL", "2", "I", 0, 9999 ],
    [ "0301080020", "ACOLHIMENTO NOTURNO DE PACIENTES COM TRANSTORNOS MENTAIS EM CENTRO DE ATENCAO PSICOSSOCIAL", "2", "I", 0, 9999 ],
    [ "0301080232", "ACOLHIMENTO INICIAL POR CENTRO DE ATENCAO PSICOSSOCIAL", "2", "I", 0, 9999 ],
    [ "0301080259", "ACOES DE ARTICULACAO DE REDES INTRA E INTERSETORIAIS", "2", "I", 0, 9999 ],
    [ "0301080267", "FORTALECIMENTO DO PROTAGONISMO DE USUARIOS DE CENTRO DE ATENCAO PSICOSSOCIAL E SEUS FAMILIARES", "2", "I", 0, 9999 ],
    [ "0301080305", "MATRICIAMENTO DE EQUIPES DA ATENCAO BASICA", "2", "I", 0, 9999 ],
    [ "0301080313", "ACOES DE REDUCAO DE DANOS", "2", "I", 0, 9999 ],
    [ "0301080321", "ACOMPANHAMENTO DE SERVICO RESIDENCIAL TERAPEUTICO POR CENTRO DE ATENCAO PSICOSSOCIAL", "2", "I", 0, 9999 ],
    [ "0301080399", "MATRICIAMENTO DE EQUIPES DOS PONTOS DE ATENCAO DA URGENCIA E EMERGENCIA E DOS SERVICOS HOSPITALARES DE REFERENCIA", "2", "I", 0, 9999 ],
    # Módulo 27 (insumos): as quatro bolsas de estomia do ostomy_sigtap.yml (SuppliesCrew). Os NOMES e o teto
    # (QT_MAXIMA) são FICTÍCIOS de dev: o gate da Q14 confere os valores reais da competência no go-live.
    [ "0701050047", "BOLSA DE COLOSTOMIA/ILEOSTOMIA 2 PECAS DRENAVEL (NOME E TETO FICTICIOS DE DEV)", "2", "I", 0, 9999 ],
    [ "0701050012", "BOLSA DE COLOSTOMIA FECHADA (NOME E TETO FICTICIOS DE DEV)", "2", "I", 0, 9999 ],
    [ "0701050020", "BOLSA DE COLOSTOMIA/ILEOSTOMIA DRENAVEL (NOME E TETO FICTICIOS DE DEV)", "2", "I", 0, 9999 ],
    [ "0701060026", "BOLSA DE UROSTOMIA DRENAVEL (NOME E TETO FICTICIOS DE DEV)", "2", "I", 0, 9999 ],
    # Módulo 26b (pré-voo, par 1 → 4, 5, 8, 17): só APAC, só AIH, AIH + APAC, a OCI de câncer de mama e os
    # secundários dela (com 0301010072, acima). Códigos, nomes, complexidade, instrumentos, financiamento,
    # rubrica, valores, atributos, compatibilidades e habilitações da SIGTAP 202611 (vendor/regulation/2026-11-30);
    # idades sem limite, como o resto do recorte.
    [ "0305010107", "HEMODIALISE (MAXIMO 3 SESSOES POR SEMANA)", "3", "I", 0, 9999 ],
    [ "0407030026", "COLECISTECTOMIA", "2", "I", 0, 9999 ],
    [ "0409050083", "POSTECTOMIA", "2", "I", 0, 9999 ],
    [ "0901010014", "OCI AVALIACAO DIAGNOSTICA INICIAL DE CANCER DE MAMA", "2", "I", 0, 9999 ],
    [ "0204030030", "MAMOGRAFIA", "2", "I", 0, 9999 ],
    [ "0205020097", "ULTRASSONOGRAFIA MAMARIA BILATERAL", "2", "I", 0, 9999 ],
    [ "0301010307", "TELECONSULTA MEDICA NA ATENCAO ESPECIALIZADA", "2", "I", 0, 9999 ],
    # Módulo 26b, Task 5 (Q20): a OCI de saúde bucal e dois secundários reais dela na 202611 — a consulta de nível
    # superior (exceto médico) e uma radiografia. A 0301010072 NÃO é secundária dela.
    [ "0907010016", "OCI - ATENCAO EM SAUDE BUCAL NA ATENCAO ESPECIALIZADA PARA MULHERES EM SITUACAO DE VIOLENCIA", "2", "I", 0, 9999 ],
    [ "0204010039", "RADIOGRAFIA BILATERAL DE ORBITAS (PA + OBLIQUAS + HIRTZ)", "2", "I", 0, 9999 ],
    [ "0301010048", "CONSULTA DE PROFISSIONAIS DE NIVEL SUPERIOR NA ATENCAO ESPECIALIZADA (EXCETO MEDICO)", "2", "I", 0, 9999 ]
  ].freeze

  # Módulo 26b: os códigos do 26b no recorte (apac_city! e RegulationApacCrew).
  APAC_CODES = %w[0305010107 0407030026 0409050083 0901010014 0204030030 0205020097 0301010307 0301010072
                  0907010016 0204010039 0301010048].freeze

  # Módulo 27: as bolsas de estomia do recorte (BPA-I "02"; teto fictício de 30 por competência).
  OSTOMY_CODES = %w[0701050047 0701050012 0701050020 0701060026].freeze

  # Módulo 31 (ADR 0049): os procedimentos do CAPS do recorte (PsychosocialCrew); a conferência com o
  # SIGTAP oficial (códigos, máximos, atributos) é gate de go-live.
  PSYCHOSOCIAL_CODES = %w[0301080208 0301080216 0301080224 0301080240 0301080283 0301080291 0301080348 0301080194
                          0301080020 0301080232 0301080259 0301080267 0301080305 0301080313 0301080321 0301080399].freeze

  # QT_MAXIMA_EXECUCAO e QT_DIAS_PERMANENCIA: ausente = 9999 e 0 no arquivo (o leitor lê ambos como sem limite).
  MAX_QUANTITIES = { "0301080208" => 31, "0301080216" => 31, "0301080224" => 31, "0301080240" => 31,
                     "0301080020" => 1, "0301080232" => 1 }.merge(OSTOMY_CODES.to_h { |code| [ code, 30 ] }).freeze
  STAY_DAYS = { "0301080020" => 14 }.freeze

  # Atributos complementares (CO_DETALHE; tb_detalhe): 036 = exige número de autorização (só para o teste).
  # Módulo 26b: os atributos reais (202611) dos códigos do 26b — 051/052 (5º dígito), 054 (validade fixa) e 058 (CPF).
  ATTRIBUTES = { "0301080291" => %w[036],
                 "0305010107" => %w[014 022 058], "0407030026" => %w[001 004 049 051],
                 "0409050083" => %w[001 004 049 052 059], "0901010014" => %w[053 054 058 059 060 061],
                 "0204030030" => %w[025 040 053 058 060], "0205020097" => %w[053 058 060 065],
                 "0301010307" => %w[053 058 060], "0301010072" => %w[012 053 058 060] }.freeze
  ATTRIBUTE_NAMES = { "036" => "EXIGE NUMERO DE AUTORIZACAO",
                      "001" => "INCLUI VALOR DA ANESTESIA", "004" => "ADMITE PERMANENCIA A MAIOR",
                      "012" => "EXIGE IDADE NO BPA (CONSOLIDADO)", "014" => "ADMITE APAC DE CONTINUIDADE",
                      "022" => "EXIGE REGISTRO NA APAC DE DADOS COMPLEMENTARES", "025" => "REGISTRO NO SISMAMA",
                      "040" => "REGISTRO NO SISCAN", "049" => "PERMITE INFORMACAO DE EQUIPE CIRURGICA",
                      "051" => "PROGRAMA MAIS ACESSO A ESPECIALISTAS - COMPONENTE CIRURGIAS HOSPITALARES",
                      "052" => "PROGRAMA MAIS ACESSO A ESPECIALISTAS - COMPONENTE CIRURGIAS AMBULATORIAIS",
                      "053" => "PROGRAMA MAIS ACESSO A ESPECIALISTAS (PMAE)",
                      "054" => "APAC COM VALIDADE FIXA DE 2 COMPETENCIAS", "058" => "OBRIGATORIO CPF",
                      "059" => "COMPONENTE COMPLEMENTAR - MODALIDADE 2", "060" => "COMPONENTE COMPLEMENTAR - MODALIDADE 3",
                      "061" => "EXIGE PROCEDIMENTO DE MAMOGRAFIA OU ULTRASSONOGRAFIA MAMARIA BILATERAL",
                      "065" => "APOIO DIAGNOSTICO E TERAPEUTICO POR IMAGEM" }.freeze

  # Módulo 26b: tb_financiamento da 202611 (nomes em maiúsculas sem acento só no recorte; no real, caixa mista, N-n1).
  FINANCINGS = { "01" => "ATENCAO BASICA (PAB)", "02" => "ASSISTENCIA FARMACEUTICA",
                 "04" => "FUNDO DE ACOES ESTRATEGICAS E COMPENSACOES (FAEC)", "05" => "INCENTIVO - MAC",
                 "06" => "MEDIA E ALTA COMPLEXIDADE (MAC)", "07" => "VIGILANCIA EM SAUDE", "08" => "GESTAO DO SUS" }.freeze
  # CO_FINANCIAMENTO real dos códigos do recorte (202611); o resto é 06 (MAC), como na tabela real.
  PROCEDURE_FINANCINGS = %w[0301010064 0301010030 0201020033 0301100039 0301040079 0214010015 0101020066 0307010031
                            0307010120].to_h { |code| [ code, "01" ] }
                                       .merge("0305010107" => "04", "0901010014" => "04", "0907010016" => "04").freeze
  # CO_RUBRICA (programa FAEC, A-n3): só os procedimentos FAEC têm.
  RUBRICS = { "0305010107" => "040017", "0901010014" => "040086", "0907010016" => "040086" }.freeze
  # VL_SA, VL_SH e VL_SP reais (centavos) dos códigos novos do 26b; os demais seguem AMOUNTS (só SA).
  BILLING_AMOUNTS = { "0305010107" => [ 25_157, 0, 0 ], "0407030026" => [ 0, 64_033, 35_601 ],
                      "0409050083" => [ 21_912, 9_772, 12_140 ], "0901010014" => [ 22_245, 0, 0 ],
                      "0204030030" => [ 2_250, 0, 0 ], "0205020097" => [ 2_420, 2_420, 0 ],
                      "0301010307" => [ 1_000, 0, 0 ], "0907010016" => [ 40_000, 0, 0 ], "0204010039" => [ 838, 0, 0 ],
                      "0301010048" => [ 630, 0, 0 ] }.freeze
  # rl_procedimento_compativel real (OCIs e uma APAC): principal, registro, secundário, registro, tipo, quantidade permitida.
  COMPATIBILITIES = [ [ "0901010014", "06", "0204030030", "07", "1", 2 ], [ "0901010014", "06", "0205020097", "07", "1", 1 ],
                      [ "0901010014", "06", "0301010072", "07", "1", 2 ], [ "0901010014", "06", "0301010307", "07", "1", 2 ],
                      [ "0907010016", "06", "0204010039", "07", "1", 1 ], [ "0907010016", "06", "0301010048", "07", "1", 2 ],
                      # Módulo 26b, Task 5 (Q32): um secundário real da APAC só-APAC (hemodiálise → hemoglobina glicada).
                      [ "0305010107", "06", "0202010503", "07", "1", 1 ] ].freeze
  # rl_procedimento_habilitacao real (202611: todos com NU_GRUPO_HABILITACAO em branco).
  HABILITATIONS = { "0305010107" => %w[1504], "0407030026" => %w[3802 3805 3806], "0409050083" => %w[3802 3803 3805 3806],
                    "0901010014" => %w[3801 3802 3803 3804 3805 3806], "0205020097" => %w[3801 3805 3806] }.freeze

  # Desvio 14: VL_SA de dev, em centavos (aproximação da tabela vigente).
  AMOUNTS = { "0202020380" => 411, "0202010473" => 185, "0202010503" => 786, "0202010295" => 185, "0202010279" => 351,
              "0202010287" => 351, "0202010678" => 351, "0202010317" => 185, "0202010694" => 185, "0202010643" => 201,
              "0202010651" => 201, "0202060250" => 896, "0202060381" => 1160, "0202060217" => 785, "0202050017" => 370,
              "0202040127" => 165 }.freeze

  LAB_CBOS = %w[221205 223415].freeze
  # Módulo 31: psiquiatra, psicólogo, enfermeiro, terapeuta ocupacional, assistente social e técnico de enfermagem.
  PSYCHOSOCIAL_CBOS = %w[225133 225125 251510 223505 251605 223905 322205].freeze

  CBOS = {
    "0301010064" => %w[225125 225142 225130 225170],
    "0301010030" => %w[223505 251510],
    "0201020033" => %w[223505 225125],
    "0301100039" => %w[223505 322205 225125],
    "0301040079" => %w[223505 322205 225125],
    # Módulo 22: UPA e exames do laboratório municipal.
    "0301060029" => %w[225125 225124 225142],
    "0301060096" => %w[225125 225124 225142],
    "0301100012" => %w[223505 322205 225125],
    "0301060118" => %w[223505 225125],
    "0214010015" => %w[223505 322205]
  }.merge(AMOUNTS.keys.to_h { |code| [ code, LAB_CBOS ] })
   .merge(PSYCHOSOCIAL_CODES.to_h { |code| [ code, PSYCHOSOCIAL_CBOS ] }).freeze

  # Módulo 28: os procedimentos odontológicos do recorte (OralHealthCrew); BPA (01/02).
  ORAL_HEALTH_CODES = %w[0101020066 0307010031 0307010120 0307020045 0307020053 0307020061 0307030032 0414020154
                         0414020162 0414020375 0701070137].freeze

  CIDS = { "0201020033" => [ %w[Z014 S] ], "0301060029" => [ %w[I10 S], %w[E119 S], %w[J069 S] ] }.freeze

  # Módulo 31: RAAS (09) nas ações do CAPS; BPA-C (01) nas de território; o acolhimento inicial também em BPA-I (02).
  PSYCHOSOCIAL_INSTRUMENTS = PSYCHOSOCIAL_CODES.to_h do |code|
    [ code, case code
            when "0301080232" then %w[02 09]
            when "0301080259", "0301080267", "0301080305", "0301080313", "0301080321", "0301080399" then %w[01]
            else %w[09]
            end ]
  end.freeze

  INSTRUMENTS = {
    "0301010064" => %w[02], "0301010030" => %w[02], "0201020033" => %w[01 02], "0301100039" => %w[01],
    "0301040079" => %w[01],
    # Módulo 22: BPA-I na consulta/urgência; BPA-C no consolidado e nos exames.
    "0301060029" => %w[02], "0301060096" => %w[02], "0301100012" => %w[01], "0301060118" => %w[01], "0214010015" => %w[01],
    "0203020030" => %w[02],
    # Módulo 26a: BPA (01/02) e, na EGD, AIH especial e APAC (G11: a APAC principal não exclui).
    "0301010072" => %w[01 02 07], "0209010037" => %w[02 04 06 07], "0401010074" => %w[01 02],
    # Módulo 26b: só APAC (06), só AIH (03), AIH + APAC, a OCI (06) e os secundários dela (07).
    "0305010107" => %w[06], "0407030026" => %w[03], "0409050083" => %w[03 06], "0901010014" => %w[06],
    "0204030030" => %w[02 07], "0205020097" => %w[02 04 06 07], "0301010307" => %w[02 07],
    # Módulo 26b, Task 5: a OCI de saúde bucal (06) e os secundários dela (BPA, AIH secundário e APAC secundário).
    "0907010016" => %w[06], "0204010039" => %w[01 02 05 07], "0301010048" => %w[01 02 05 07]
  }.merge(AMOUNTS.keys.to_h { |code| [ code, %w[01] ] })
   .merge(ORAL_HEALTH_CODES.to_h { |code| [ code, %w[01 02] ] })
   .merge(PSYCHOSOCIAL_INSTRUMENTS).merge(OSTOMY_CODES.to_h { |code| [ code, %w[02] ] }).freeze

  REGISTRIES = { "01" => "BPA (CONSOLIDADO)", "02" => "BPA (INDIVIDUALIZADO)", "03" => "AIH (PROC. PRINCIPAL)",
                 "04" => "AIH (PROC. ESPECIAL)", "05" => "AIH (PROC. SECUNDARIO)",
                 "06" => "APAC (PROC. PRINCIPAL)", "07" => "APAC (PROC. SECUNDARIO)",
                 "09" => "RAAS (PSICOSSOCIAL)" }.freeze

  # Módulo 26a: os procedimentos reguláveis do recorte (RegulationCrew).
  REGULATION_CODES = %w[0301010072 0209010037 0401010074].freeze

  module_function

  # billing: false (A-n2) escreve o recorte de antes do 26b — sem BILLING_FILES nem BILLING_COLUMNS.
  def write_to(dir, competence:, billing: true)
    dir = Pathname(dir)
    FileUtils.mkdir_p(dir)
    LAYOUTS.each do |file, columns|
      next if !billing && BILLING_FILES.include?(file)

      rows = rows_for(file, competence)
      unless billing
        keep = columns.each_index.reject { |i| BILLING_COLUMNS.include?(columns[i].first) }
        columns = columns.values_at(*keep)
        rows = rows.map { |values| values.values_at(*keep) }
      end
      dir.join("#{file}_layout.txt").write(layout_lines(columns).join("\r\n") + "\r\n")
      data = rows.map { |values| fixed(columns, values) }
      dir.join("#{file}.txt").binwrite((data.join("\r\n") + "\r\n").encode("ISO-8859-1"))
    end
    dir
  end

  def layout_lines(columns)
    start = 1
    [ "Coluna,Tamanho,Inicio,Fim,Tipo" ] + columns.map do |name, size, type|
      line = "#{name},#{size},#{start},#{start + size - 1},#{type}"
      start += size
      line
    end
  end

  def fixed(columns, values)
    columns.zip(values).map { |(_, size, type), v| type == "NUMBER" ? v.to_s.rjust(size, "0") : v.to_s.ljust(size) }.join
  end

  def rows_for(file, competence)
    case file
    when "tb_procedimento"
      PROCEDURES.map do |code, name, cx, sex, min, max|
        sa, sh, sp = BILLING_AMOUNTS.fetch(code) { [ AMOUNTS.fetch(code, 0), 0, 0 ] }
        [ code, name, cx, sex, MAX_QUANTITIES.fetch(code, 9999), STAY_DAYS.fetch(code, 0), 0, min, max, sh, sa, sp,
          PROCEDURE_FINANCINGS.fetch(code, "06"), RUBRICS.fetch(code, ""), competence ]
      end
    when "rl_procedimento_ocupacao" then CBOS.flat_map { |code, cbos| cbos.map { |cbo| [ code, cbo, competence ] } }
    when "rl_procedimento_cid" then CIDS.flat_map { |code, cids| cids.map { |cid, principal| [ code, cid, principal, competence ] } }
    when "rl_procedimento_registro" then INSTRUMENTS.flat_map { |code, regs| regs.map { |reg| [ code, reg, competence ] } }
    when "tb_registro" then REGISTRIES.map { |code, name| [ code, name, competence ] }
    when "rl_procedimento_detalhe" then ATTRIBUTES.flat_map { |code, list| list.map { |attribute| [ code, attribute, competence ] } }
    when "tb_detalhe" then ATTRIBUTE_NAMES.map { |attribute, name| [ attribute, name, competence ] }
    when "tb_financiamento" then FINANCINGS.map { |code, name| [ code, name, competence ] }
    when "rl_procedimento_compativel" then COMPATIBILITIES.map { |row| row + [ competence ] }
    when "rl_procedimento_habilitacao" then HABILITATIONS.flat_map { |code, list| list.map { |hab| [ code, hab, "", competence ] } }
    end
  end
end
