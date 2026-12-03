-- =============================================================================
-- UniATENEU - Avaliação Subjetiva 2: Particionamento no PostgreSQL
-- Disciplina: Banco de Dados
-- Aluno: Luan Rocha
-- Ambiente alvo: PostgreSQL 15+ (executado e validado no PostgreSQL 15.8)
-- =============================================================================
-- Script autocontido para criação, carga de 600.000 registros, conferência,
-- comparação de particionamento horizontal (RANGE, LIST, HASH) e
-- particionamento vertical (atributos principais x atributos de detalhe).
--
-- Observação metodológica:
--   * Não foram criados índices (nem chaves primárias) nas quatro tabelas da
--     comparação horizontal (Partes 2 e 3). Em tabelas particionadas no
--     PostgreSQL, qualquer PRIMARY KEY precisa incluir a chave de partição
--     (ex.: (id_matricula, id_aluno)), o que criaria um índice composto nas
--     partições ausente na tabela base e distorceria os planos da Parte 3.
--     Manter as 4 tabelas horizontais sem índices garante comparação simétrica
--     via Seq Scan / Parallel Seq Scan. Já na Parte 4 (particionamento
--     vertical), ambas as tabelas recebem PK/FK em id_matricula para o JOIN 1:1.
--   * Filtros livres adotados (em razão de não haver lista individualizada):
--       - Consulta por período (RANGE): ano_letivo = 2024, id_curso = 42, situacao = 'ATIVA'
--       - Consulta por campus  (LIST):  campus_id = 3, situacao = 'TRANCADA'
--       - Consulta por aluno   (HASH):  id_aluno = 1066
--       - Consulta sem chave:           situacao = 'CANCELADA'
--       - Particionamento vertical:     ano_letivo = 2024, campus_id = 2, situacao = 'ATIVA'
-- =============================================================================

-- Limpeza prévia para permitir reexecução limpa do script
DROP TABLE IF EXISTS matriculas_vertical_detalhe CASCADE;
DROP TABLE IF EXISTS matriculas_vertical_principal CASCADE;
DROP TABLE IF EXISTS matriculas_hash CASCADE;
DROP TABLE IF EXISTS matriculas_list CASCADE;
DROP TABLE IF EXISTS matriculas_range CASCADE;
DROP TABLE IF EXISTS matriculas_base CASCADE;

-- =============================================================================
-- PARTE 2 — PREPARAÇÃO DOS DADOS
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 2.1 Tabela sem particionamento (baseline)
-- -----------------------------------------------------------------------------
CREATE TABLE matriculas_base (
    -- Atributos principais
    id_matricula              BIGINT         NOT NULL,
    ano_letivo                SMALLINT       NOT NULL,
    data_matricula            DATE           NOT NULL,
    campus_id                 SMALLINT       NOT NULL,
    id_aluno                  INT            NOT NULL,
    id_curso                  SMALLINT       NOT NULL,
    situacao                  VARCHAR(20)    NOT NULL,
    valor_mensalidade         NUMERIC(10, 2) NOT NULL,
    -- Atributos de detalhe
    observacao                TEXT,
    carga_horaria_aproveitada SMALLINT       NOT NULL,
    bolsa_percentual          NUMERIC(5, 2)  NOT NULL,
    documentos                TEXT
);

-- -----------------------------------------------------------------------------
-- 2.2 Estruturas de particionamento horizontal (RANGE, LIST, HASH)
-- -----------------------------------------------------------------------------

-- (1) Particionamento por RANGE usando ano_letivo (2020 a 2025)
CREATE TABLE matriculas_range (
    id_matricula              BIGINT         NOT NULL,
    ano_letivo                SMALLINT       NOT NULL,
    data_matricula            DATE           NOT NULL,
    campus_id                 SMALLINT       NOT NULL,
    id_aluno                  INT            NOT NULL,
    id_curso                  SMALLINT       NOT NULL,
    situacao                  VARCHAR(20)    NOT NULL,
    valor_mensalidade         NUMERIC(10, 2) NOT NULL,
    observacao                TEXT,
    carga_horaria_aproveitada SMALLINT       NOT NULL,
    bolsa_percentual          NUMERIC(5, 2)  NOT NULL,
    documentos                TEXT
) PARTITION BY RANGE (ano_letivo);

CREATE TABLE matriculas_range_2020 PARTITION OF matriculas_range FOR VALUES FROM (2020) TO (2021);
CREATE TABLE matriculas_range_2021 PARTITION OF matriculas_range FOR VALUES FROM (2021) TO (2022);
CREATE TABLE matriculas_range_2022 PARTITION OF matriculas_range FOR VALUES FROM (2022) TO (2023);
CREATE TABLE matriculas_range_2023 PARTITION OF matriculas_range FOR VALUES FROM (2023) TO (2024);
CREATE TABLE matriculas_range_2024 PARTITION OF matriculas_range FOR VALUES FROM (2024) TO (2025);
CREATE TABLE matriculas_range_2025 PARTITION OF matriculas_range FOR VALUES FROM (2025) TO (2026);

-- (2) Particionamento por LIST usando campus_id (4 campi)
CREATE TABLE matriculas_list (
    id_matricula              BIGINT         NOT NULL,
    ano_letivo                SMALLINT       NOT NULL,
    data_matricula            DATE           NOT NULL,
    campus_id                 SMALLINT       NOT NULL,
    id_aluno                  INT            NOT NULL,
    id_curso                  SMALLINT       NOT NULL,
    situacao                  VARCHAR(20)    NOT NULL,
    valor_mensalidade         NUMERIC(10, 2) NOT NULL,
    observacao                TEXT,
    carga_horaria_aproveitada SMALLINT       NOT NULL,
    bolsa_percentual          NUMERIC(5, 2)  NOT NULL,
    documentos                TEXT
) PARTITION BY LIST (campus_id);

CREATE TABLE matriculas_list_campus_1 PARTITION OF matriculas_list FOR VALUES IN (1);
CREATE TABLE matriculas_list_campus_2 PARTITION OF matriculas_list FOR VALUES IN (2);
CREATE TABLE matriculas_list_campus_3 PARTITION OF matriculas_list FOR VALUES IN (3);
CREATE TABLE matriculas_list_campus_4 PARTITION OF matriculas_list FOR VALUES IN (4);

-- (3) Particionamento por HASH usando id_aluno (8 partições)
CREATE TABLE matriculas_hash (
    id_matricula              BIGINT         NOT NULL,
    ano_letivo                SMALLINT       NOT NULL,
    data_matricula            DATE           NOT NULL,
    campus_id                 SMALLINT       NOT NULL,
    id_aluno                  INT            NOT NULL,
    id_curso                  SMALLINT       NOT NULL,
    situacao                  VARCHAR(20)    NOT NULL,
    valor_mensalidade         NUMERIC(10, 2) NOT NULL,
    observacao                TEXT,
    carga_horaria_aproveitada SMALLINT       NOT NULL,
    bolsa_percentual          NUMERIC(5, 2)  NOT NULL,
    documentos                TEXT
) PARTITION BY HASH (id_aluno);

CREATE TABLE matriculas_hash_p0 PARTITION OF matriculas_hash FOR VALUES WITH (MODULUS 8, REMAINDER 0);
CREATE TABLE matriculas_hash_p1 PARTITION OF matriculas_hash FOR VALUES WITH (MODULUS 8, REMAINDER 1);
CREATE TABLE matriculas_hash_p2 PARTITION OF matriculas_hash FOR VALUES WITH (MODULUS 8, REMAINDER 2);
CREATE TABLE matriculas_hash_p3 PARTITION OF matriculas_hash FOR VALUES WITH (MODULUS 8, REMAINDER 3);
CREATE TABLE matriculas_hash_p4 PARTITION OF matriculas_hash FOR VALUES WITH (MODULUS 8, REMAINDER 4);
CREATE TABLE matriculas_hash_p5 PARTITION OF matriculas_hash FOR VALUES WITH (MODULUS 8, REMAINDER 5);
CREATE TABLE matriculas_hash_p6 PARTITION OF matriculas_hash FOR VALUES WITH (MODULUS 8, REMAINDER 6);
CREATE TABLE matriculas_hash_p7 PARTITION OF matriculas_hash FOR VALUES WITH (MODULUS 8, REMAINDER 7);

-- -----------------------------------------------------------------------------
-- 2.3 Carga determinística e realista de 600.000 registros na tabela base
-- -----------------------------------------------------------------------------
-- Características dos dados gerados:
--   * 600.000 matrículas (>= 500.000 exigidos)
--   * Anos letivos de 2020 a 2025 com crescimento realista (~12% a ~20% ao ano)
--   * 4 campi com distribuição realista não uniforme (~38%, ~27%, ~20%, ~15%)
--   * 120 cursos distintos (>= 100 exigidos)
--   * 150.000 alunos distintos (~4 matrículas por aluno em média)
--   * 5 situações correlacionadas ao ano letivo (anos recentes têm muito mais
--     matrículas ATIVA; anos antigos têm predominância de CONCLUIDA/CANCELADA)
--   * Atributos de detalhe variados (observacao ~180 B e documentos ~230 B),
--     mantendo a tupla inline (~500-600 B, abaixo do limite TOAST ~2 KB)
-- -----------------------------------------------------------------------------
INSERT INTO matriculas_base (
    id_matricula,
    ano_letivo,
    data_matricula,
    campus_id,
    id_aluno,
    id_curso,
    situacao,
    valor_mensalidade,
    observacao,
    carga_horaria_aproveitada,
    bolsa_percentual,
    documentos
)
WITH dados_semente AS (
    SELECT
        gs AS id_matricula,
        CASE
            WHEN (gs % 100) < 12 THEN 2020
            WHEN (gs % 100) < 26 THEN 2021
            WHEN (gs % 100) < 42 THEN 2022
            WHEN (gs % 100) < 60 THEN 2023
            WHEN (gs % 100) < 80 THEN 2024
            ELSE 2025
        END AS ano_calc,
        CASE
            WHEN (abs(hashtext('campus-' || gs::text)) % 100) < 38 THEN 1
            WHEN (abs(hashtext('campus-' || gs::text)) % 100) < 65 THEN 2
            WHEN (abs(hashtext('campus-' || gs::text)) % 100) < 85 THEN 3
            ELSE 4
        END AS campus_calc,
        (1 + (abs(hashtext('aluno-' || gs::text)) % 150000))::INT AS aluno_calc,
        (1 + (abs(hashtext('curso-' || gs::text)) % 120))::SMALLINT AS curso_calc,
        (abs(hashtext('sit-' || gs::text)) % 100) AS sit_pct,
        (abs(hashtext('det-' || gs::text)) % 1000) AS det_seed
    FROM generate_series(1, 600000) AS gs
)
SELECT
    id_matricula,
    ano_calc::SMALLINT AS ano_letivo,
    make_date(
        ano_calc,
        CASE WHEN (id_matricula % 2) = 0 THEN 1 + (det_seed % 2) ELSE 7 + (det_seed % 2) END,
        1 + (det_seed % 28)
    ) AS data_matricula,
    campus_calc::SMALLINT AS campus_id,
    aluno_calc AS id_aluno,
    curso_calc AS id_curso,
    CASE
        WHEN ano_calc IN (2020, 2021) THEN
            CASE
                WHEN sit_pct < 58 THEN 'CONCLUIDA'
                WHEN sit_pct < 78 THEN 'CANCELADA'
                WHEN sit_pct < 89 THEN 'TRANSFERIDA'
                WHEN sit_pct < 96 THEN 'TRANCADA'
                ELSE 'ATIVA'
            END
        WHEN ano_calc IN (2022, 2023) THEN
            CASE
                WHEN sit_pct < 38 THEN 'CONCLUIDA'
                WHEN sit_pct < 64 THEN 'ATIVA'
                WHEN sit_pct < 79 THEN 'TRANCADA'
                WHEN sit_pct < 91 THEN 'CANCELADA'
                ELSE 'TRANSFERIDA'
            END
        ELSE -- 2024 e 2025
            CASE
                WHEN sit_pct < 72 THEN 'ATIVA'
                WHEN sit_pct < 83 THEN 'TRANCADA'
                WHEN sit_pct < 91 THEN 'CANCELADA'
                WHEN sit_pct < 96 THEN 'TRANSFERIDA'
                ELSE 'CONCLUIDA'
            END
    END AS situacao,
    ROUND((480.00 + (curso_calc * 11.50) + ((ano_calc - 2020) * 45.00) + ((det_seed % 5) * 15.00))::NUMERIC, 2) AS valor_mensalidade,
    'Registro academico referente a matricula ' || id_matricula ||
    ' do campus ' || campus_calc || ' no ano letivo ' || ano_calc ||
    '. Acompanhamento secretaria lote ' || LPAD((det_seed % 999)::TEXT, 3, '0') ||
    ': conferencia financeira e academica realizada conforme edital vigente.' AS observacao,
    ((det_seed % 40) * 15)::SMALLINT AS carga_horaria_aproveitada,
    (ARRAY[0.00, 10.00, 25.00, 50.00, 75.00, 100.00])[1 + (det_seed % 6)] AS bolsa_percentual,
    'RG=OK;CPF=OK;HISTORICO=' ||
    CASE WHEN (det_seed % 4) = 0 THEN 'PENDENTE_AUTENTICACAO' ELSE 'VALIDADO' END ||
    ';CERTIFICADO_EM=VALIDADO;COMPROVANTE_RESIDENCIA=' ||
    CASE WHEN (det_seed % 5) = 0 THEN 'ATUALIZAR' ELSE 'OK' END ||
    ';CONTRATO_ASSINADO=DOC-' || ano_calc || '-' || LPAD(id_matricula::TEXT, 7, '0') ||
    ';PROTOCOLO=ATN-' || (10000 + (det_seed % 90000)) AS documentos
FROM dados_semente;

-- -----------------------------------------------------------------------------
-- 2.4 Cópia dos mesmos 600.000 registros para as 3 estruturas particionadas
-- -----------------------------------------------------------------------------
INSERT INTO matriculas_range SELECT * FROM matriculas_base;
INSERT INTO matriculas_list  SELECT * FROM matriculas_base;
INSERT INTO matriculas_hash  SELECT * FROM matriculas_base;

-- Atualização de estatísticas e mapas de visibilidade
VACUUM ANALYZE matriculas_base;
VACUUM ANALYZE matriculas_range;
VACUUM ANALYZE matriculas_list;
VACUUM ANALYZE matriculas_hash;

-- -----------------------------------------------------------------------------
-- 2.5 Consultas de conferência (totais, domínio e distribuição por partição)
-- -----------------------------------------------------------------------------

-- Conferência de quantidade total de linhas nas quatro tabelas
SELECT 'matriculas_base'  AS tabela, COUNT(*) AS total_registros FROM matriculas_base
UNION ALL
SELECT 'matriculas_range' AS tabela, COUNT(*) AS total_registros FROM matriculas_range
UNION ALL
SELECT 'matriculas_list'  AS tabela, COUNT(*) AS total_registros FROM matriculas_list
UNION ALL
SELECT 'matriculas_hash'  AS tabela, COUNT(*) AS total_registros FROM matriculas_hash;

-- Conferência de cobertura dos domínios (anos, campi, cursos e situações)
SELECT
    COUNT(DISTINCT ano_letivo) AS qtd_anos_letivos,
    MIN(ano_letivo)            AS menor_ano,
    MAX(ano_letivo)            AS maior_ano,
    COUNT(DISTINCT campus_id)  AS qtd_campi,
    COUNT(DISTINCT id_curso)   AS qtd_cursos,
    COUNT(DISTINCT situacao)   AS qtd_situacoes
FROM matriculas_base;

-- Distribuição por partição: RANGE (ano_letivo)
SELECT
    tableoid::regclass AS particao,
    COUNT(*)           AS total_registros,
    pg_size_pretty(pg_relation_size(tableoid)) AS tamanho_tabela
FROM matriculas_range
GROUP BY tableoid
ORDER BY tableoid::regclass::TEXT;

-- Distribuição por partição: LIST (campus_id)
SELECT
    tableoid::regclass AS particao,
    COUNT(*)           AS total_registros,
    pg_size_pretty(pg_relation_size(tableoid)) AS tamanho_tabela
FROM matriculas_list
GROUP BY tableoid
ORDER BY tableoid::regclass::TEXT;

-- Distribuição por partição: HASH (id_aluno)
SELECT
    tableoid::regclass AS particao,
    COUNT(*)           AS total_registros,
    pg_size_pretty(pg_relation_size(tableoid)) AS tamanho_tabela
FROM matriculas_hash
GROUP BY tableoid
ORDER BY tableoid::regclass::TEXT;

-- =============================================================================
-- PARTE 3 — COMPARAÇÃO DO PARTICIONAMENTO HORIZONTAL
-- =============================================================================
-- Cada par de consultas executa 3 vezes consecutivas com EXPLAIN (ANALYZE, BUFFERS)
-- para registrar tempos individuais e calcular a mediana.
-- =============================================================================

-- -----------------------------------------------------------------------------
-- Consulta 1: Por período (ano_letivo = 2024, id_curso = 42, situacao = 'ATIVA')
-- Comparação: matriculas_base vs matriculas_range
-- -----------------------------------------------------------------------------
-- Execução 1 (Base)
EXPLAIN (ANALYZE, BUFFERS)
SELECT id_matricula, ano_letivo, campus_id, id_aluno, id_curso, situacao, valor_mensalidade
FROM matriculas_base
WHERE ano_letivo = 2024 AND id_curso = 42 AND situacao = 'ATIVA';

-- Execução 2 (Base)
EXPLAIN (ANALYZE, BUFFERS)
SELECT id_matricula, ano_letivo, campus_id, id_aluno, id_curso, situacao, valor_mensalidade
FROM matriculas_base
WHERE ano_letivo = 2024 AND id_curso = 42 AND situacao = 'ATIVA';

-- Execução 3 (Base)
EXPLAIN (ANALYZE, BUFFERS)
SELECT id_matricula, ano_letivo, campus_id, id_aluno, id_curso, situacao, valor_mensalidade
FROM matriculas_base
WHERE ano_letivo = 2024 AND id_curso = 42 AND situacao = 'ATIVA';

-- Execução 1 (RANGE)
EXPLAIN (ANALYZE, BUFFERS)
SELECT id_matricula, ano_letivo, campus_id, id_aluno, id_curso, situacao, valor_mensalidade
FROM matriculas_range
WHERE ano_letivo = 2024 AND id_curso = 42 AND situacao = 'ATIVA';

-- Execução 2 (RANGE)
EXPLAIN (ANALYZE, BUFFERS)
SELECT id_matricula, ano_letivo, campus_id, id_aluno, id_curso, situacao, valor_mensalidade
FROM matriculas_range
WHERE ano_letivo = 2024 AND id_curso = 42 AND situacao = 'ATIVA';

-- Execução 3 (RANGE)
EXPLAIN (ANALYZE, BUFFERS)
SELECT id_matricula, ano_letivo, campus_id, id_aluno, id_curso, situacao, valor_mensalidade
FROM matriculas_range
WHERE ano_letivo = 2024 AND id_curso = 42 AND situacao = 'ATIVA';

-- -----------------------------------------------------------------------------
-- Consulta 2: Por campus (campus_id = 3, situacao = 'TRANCADA')
-- Comparação: matriculas_base vs matriculas_list
-- -----------------------------------------------------------------------------
-- Execução 1 (Base)
EXPLAIN (ANALYZE, BUFFERS)
SELECT id_matricula, ano_letivo, campus_id, id_aluno, id_curso, situacao, valor_mensalidade
FROM matriculas_base
WHERE campus_id = 3 AND situacao = 'TRANCADA';

-- Execução 2 (Base)
EXPLAIN (ANALYZE, BUFFERS)
SELECT id_matricula, ano_letivo, campus_id, id_aluno, id_curso, situacao, valor_mensalidade
FROM matriculas_base
WHERE campus_id = 3 AND situacao = 'TRANCADA';

-- Execução 3 (Base)
EXPLAIN (ANALYZE, BUFFERS)
SELECT id_matricula, ano_letivo, campus_id, id_aluno, id_curso, situacao, valor_mensalidade
FROM matriculas_base
WHERE campus_id = 3 AND situacao = 'TRANCADA';

-- Execução 1 (LIST)
EXPLAIN (ANALYZE, BUFFERS)
SELECT id_matricula, ano_letivo, campus_id, id_aluno, id_curso, situacao, valor_mensalidade
FROM matriculas_list
WHERE campus_id = 3 AND situacao = 'TRANCADA';

-- Execução 2 (LIST)
EXPLAIN (ANALYZE, BUFFERS)
SELECT id_matricula, ano_letivo, campus_id, id_aluno, id_curso, situacao, valor_mensalidade
FROM matriculas_list
WHERE campus_id = 3 AND situacao = 'TRANCADA';

-- Execução 3 (LIST)
EXPLAIN (ANALYZE, BUFFERS)
SELECT id_matricula, ano_letivo, campus_id, id_aluno, id_curso, situacao, valor_mensalidade
FROM matriculas_list
WHERE campus_id = 3 AND situacao = 'TRANCADA';

-- -----------------------------------------------------------------------------
-- Consulta 3: Por aluno (id_aluno = 1066)
-- Comparação: matriculas_base vs matriculas_hash
-- -----------------------------------------------------------------------------
-- Execução 1 (Base)
EXPLAIN (ANALYZE, BUFFERS)
SELECT id_matricula, ano_letivo, campus_id, id_aluno, id_curso, situacao, valor_mensalidade
FROM matriculas_base
WHERE id_aluno = 1066;

-- Execução 2 (Base)
EXPLAIN (ANALYZE, BUFFERS)
SELECT id_matricula, ano_letivo, campus_id, id_aluno, id_curso, situacao, valor_mensalidade
FROM matriculas_base
WHERE id_aluno = 1066;

-- Execução 3 (Base)
EXPLAIN (ANALYZE, BUFFERS)
SELECT id_matricula, ano_letivo, campus_id, id_aluno, id_curso, situacao, valor_mensalidade
FROM matriculas_base
WHERE id_aluno = 1066;

-- Execução 1 (HASH)
EXPLAIN (ANALYZE, BUFFERS)
SELECT id_matricula, ano_letivo, campus_id, id_aluno, id_curso, situacao, valor_mensalidade
FROM matriculas_hash
WHERE id_aluno = 1066;

-- Execução 2 (HASH)
EXPLAIN (ANALYZE, BUFFERS)
SELECT id_matricula, ano_letivo, campus_id, id_aluno, id_curso, situacao, valor_mensalidade
FROM matriculas_hash
WHERE id_aluno = 1066;

-- Execução 3 (HASH)
EXPLAIN (ANALYZE, BUFFERS)
SELECT id_matricula, ano_letivo, campus_id, id_aluno, id_curso, situacao, valor_mensalidade
FROM matriculas_hash
WHERE id_aluno = 1066;

-- -----------------------------------------------------------------------------
-- Consulta 4: Sem a chave de particionamento (situacao = 'CANCELADA')
-- Comparação: matriculas_base vs matriculas_range (e verificação em LIST/HASH)
-- -----------------------------------------------------------------------------
-- Execução 1 a 3 (Base)
EXPLAIN (ANALYZE, BUFFERS)
SELECT COUNT(*), ROUND(AVG(valor_mensalidade), 2) AS media_mensalidade
FROM matriculas_base
WHERE situacao = 'CANCELADA';

EXPLAIN (ANALYZE, BUFFERS)
SELECT COUNT(*), ROUND(AVG(valor_mensalidade), 2) AS media_mensalidade
FROM matriculas_base
WHERE situacao = 'CANCELADA';

EXPLAIN (ANALYZE, BUFFERS)
SELECT COUNT(*), ROUND(AVG(valor_mensalidade), 2) AS media_mensalidade
FROM matriculas_base
WHERE situacao = 'CANCELADA';

-- Execução 1 a 3 (RANGE — sem chave de particionamento)
EXPLAIN (ANALYZE, BUFFERS)
SELECT COUNT(*), ROUND(AVG(valor_mensalidade), 2) AS media_mensalidade
FROM matriculas_range
WHERE situacao = 'CANCELADA';

EXPLAIN (ANALYZE, BUFFERS)
SELECT COUNT(*), ROUND(AVG(valor_mensalidade), 2) AS media_mensalidade
FROM matriculas_range
WHERE situacao = 'CANCELADA';

EXPLAIN (ANALYZE, BUFFERS)
SELECT COUNT(*), ROUND(AVG(valor_mensalidade), 2) AS media_mensalidade
FROM matriculas_range
WHERE situacao = 'CANCELADA';

-- Execução 1 a 3 (LIST — sem chave de particionamento)
EXPLAIN (ANALYZE, BUFFERS)
SELECT COUNT(*), ROUND(AVG(valor_mensalidade), 2) AS media_mensalidade
FROM matriculas_list
WHERE situacao = 'CANCELADA';

EXPLAIN (ANALYZE, BUFFERS)
SELECT COUNT(*), ROUND(AVG(valor_mensalidade), 2) AS media_mensalidade
FROM matriculas_list
WHERE situacao = 'CANCELADA';

EXPLAIN (ANALYZE, BUFFERS)
SELECT COUNT(*), ROUND(AVG(valor_mensalidade), 2) AS media_mensalidade
FROM matriculas_list
WHERE situacao = 'CANCELADA';

-- Execução 1 a 3 (HASH — sem chave de particionamento)
EXPLAIN (ANALYZE, BUFFERS)
SELECT COUNT(*), ROUND(AVG(valor_mensalidade), 2) AS media_mensalidade
FROM matriculas_hash
WHERE situacao = 'CANCELADA';

EXPLAIN (ANALYZE, BUFFERS)
SELECT COUNT(*), ROUND(AVG(valor_mensalidade), 2) AS media_mensalidade
FROM matriculas_hash
WHERE situacao = 'CANCELADA';

EXPLAIN (ANALYZE, BUFFERS)
SELECT COUNT(*), ROUND(AVG(valor_mensalidade), 2) AS media_mensalidade
FROM matriculas_hash
WHERE situacao = 'CANCELADA';

-- =============================================================================
-- PARTE 4 — APLICAÇÃO DO PARTICIONAMENTO VERTICAL
-- =============================================================================

-- Tabela com atributos principais (consultas administrativas frequentes)
CREATE TABLE matriculas_vertical_principal (
    id_matricula      BIGINT         NOT NULL,
    ano_letivo        SMALLINT       NOT NULL,
    data_matricula    DATE           NOT NULL,
    campus_id         SMALLINT       NOT NULL,
    id_aluno          INT            NOT NULL,
    id_curso          SMALLINT       NOT NULL,
    situacao          VARCHAR(20)    NOT NULL,
    valor_mensalidade NUMERIC(10, 2) NOT NULL,
    CONSTRAINT pk_matriculas_vertical_principal PRIMARY KEY (id_matricula)
);

-- Tabela com atributos de detalhe (relacionamento 1:1 via id_matricula)
CREATE TABLE matriculas_vertical_detalhe (
    id_matricula              BIGINT        NOT NULL,
    observacao                TEXT,
    carga_horaria_aproveitada SMALLINT      NOT NULL,
    bolsa_percentual          NUMERIC(5, 2) NOT NULL,
    documentos                TEXT,
    CONSTRAINT pk_matriculas_vertical_detalhe PRIMARY KEY (id_matricula),
    CONSTRAINT fk_detalhe_principal FOREIGN KEY (id_matricula)
        REFERENCES matriculas_vertical_principal (id_matricula)
);

-- Carga sincronizada a partir da tabela base
INSERT INTO matriculas_vertical_principal (
    id_matricula, ano_letivo, data_matricula, campus_id,
    id_aluno, id_curso, situacao, valor_mensalidade
)
SELECT
    id_matricula, ano_letivo, data_matricula, campus_id,
    id_aluno, id_curso, situacao, valor_mensalidade
FROM matriculas_base;

INSERT INTO matriculas_vertical_detalhe (
    id_matricula, observacao, carga_horaria_aproveitada,
    bolsa_percentual, documentos
)
SELECT
    id_matricula, observacao, carga_horaria_aproveitada,
    bolsa_percentual, documentos
FROM matriculas_base;

VACUUM ANALYZE matriculas_vertical_principal;
VACUUM ANALYZE matriculas_vertical_detalhe;

-- Conferência da estrutura vertical (contagem e tamanho em disco)
SELECT
    'matriculas_base' AS tabela,
    (SELECT COUNT(*) FROM matriculas_base) AS total_registros,
    pg_size_pretty(pg_relation_size('matriculas_base')) AS tamanho_heap,
    pg_size_pretty(pg_total_relation_size('matriculas_base')) AS tamanho_total
UNION ALL
SELECT
    'matriculas_vertical_principal' AS tabela,
    (SELECT COUNT(*) FROM matriculas_vertical_principal) AS total_registros,
    pg_size_pretty(pg_relation_size('matriculas_vertical_principal')) AS tamanho_heap,
    pg_size_pretty(pg_total_relation_size('matriculas_vertical_principal')) AS tamanho_total
UNION ALL
SELECT
    'matriculas_vertical_detalhe' AS tabela,
    (SELECT COUNT(*) FROM matriculas_vertical_detalhe) AS total_registros,
    pg_size_pretty(pg_relation_size('matriculas_vertical_detalhe')) AS tamanho_heap,
    pg_size_pretty(pg_total_relation_size('matriculas_vertical_detalhe')) AS tamanho_total;

-- -----------------------------------------------------------------------------
-- Caso V1: Consulta retornando SOMENTE atributos principais
-- Comparação: matriculas_base vs matriculas_vertical_principal
-- -----------------------------------------------------------------------------
EXPLAIN (ANALYZE, BUFFERS)
SELECT id_matricula, ano_letivo, campus_id, id_aluno, id_curso, situacao, valor_mensalidade
FROM matriculas_base
WHERE ano_letivo = 2024 AND campus_id = 2 AND situacao = 'ATIVA';

EXPLAIN (ANALYZE, BUFFERS)
SELECT id_matricula, ano_letivo, campus_id, id_aluno, id_curso, situacao, valor_mensalidade
FROM matriculas_base
WHERE ano_letivo = 2024 AND campus_id = 2 AND situacao = 'ATIVA';

EXPLAIN (ANALYZE, BUFFERS)
SELECT id_matricula, ano_letivo, campus_id, id_aluno, id_curso, situacao, valor_mensalidade
FROM matriculas_base
WHERE ano_letivo = 2024 AND campus_id = 2 AND situacao = 'ATIVA';

EXPLAIN (ANALYZE, BUFFERS)
SELECT id_matricula, ano_letivo, campus_id, id_aluno, id_curso, situacao, valor_mensalidade
FROM matriculas_vertical_principal
WHERE ano_letivo = 2024 AND campus_id = 2 AND situacao = 'ATIVA';

EXPLAIN (ANALYZE, BUFFERS)
SELECT id_matricula, ano_letivo, campus_id, id_aluno, id_curso, situacao, valor_mensalidade
FROM matriculas_vertical_principal
WHERE ano_letivo = 2024 AND campus_id = 2 AND situacao = 'ATIVA';

EXPLAIN (ANALYZE, BUFFERS)
SELECT id_matricula, ano_letivo, campus_id, id_aluno, id_curso, situacao, valor_mensalidade
FROM matriculas_vertical_principal
WHERE ano_letivo = 2024 AND campus_id = 2 AND situacao = 'ATIVA';

-- -----------------------------------------------------------------------------
-- Caso V2: Consulta retornando atributos PRINCIPAIS + DE DETALHE
-- Comparação: matriculas_base vs JOIN entre tabelas verticais
-- -----------------------------------------------------------------------------
EXPLAIN (ANALYZE, BUFFERS)
SELECT
    id_matricula, ano_letivo, campus_id, id_aluno, id_curso, situacao, valor_mensalidade,
    observacao, carga_horaria_aproveitada, bolsa_percentual, documentos
FROM matriculas_base
WHERE ano_letivo = 2024 AND campus_id = 2 AND situacao = 'ATIVA';

EXPLAIN (ANALYZE, BUFFERS)
SELECT
    id_matricula, ano_letivo, campus_id, id_aluno, id_curso, situacao, valor_mensalidade,
    observacao, carga_horaria_aproveitada, bolsa_percentual, documentos
FROM matriculas_base
WHERE ano_letivo = 2024 AND campus_id = 2 AND situacao = 'ATIVA';

EXPLAIN (ANALYZE, BUFFERS)
SELECT
    id_matricula, ano_letivo, campus_id, id_aluno, id_curso, situacao, valor_mensalidade,
    observacao, carga_horaria_aproveitada, bolsa_percentual, documentos
FROM matriculas_base
WHERE ano_letivo = 2024 AND campus_id = 2 AND situacao = 'ATIVA';

EXPLAIN (ANALYZE, BUFFERS)
SELECT
    p.id_matricula, p.ano_letivo, p.campus_id, p.id_aluno, p.id_curso, p.situacao, p.valor_mensalidade,
    d.observacao, d.carga_horaria_aproveitada, d.bolsa_percentual, d.documentos
FROM matriculas_vertical_principal p
JOIN matriculas_vertical_detalhe d ON d.id_matricula = p.id_matricula
WHERE p.ano_letivo = 2024 AND p.campus_id = 2 AND p.situacao = 'ATIVA';

EXPLAIN (ANALYZE, BUFFERS)
SELECT
    p.id_matricula, p.ano_letivo, p.campus_id, p.id_aluno, p.id_curso, p.situacao, p.valor_mensalidade,
    d.observacao, d.carga_horaria_aproveitada, d.bolsa_percentual, d.documentos
FROM matriculas_vertical_principal p
JOIN matriculas_vertical_detalhe d ON d.id_matricula = p.id_matricula
WHERE p.ano_letivo = 2024 AND p.campus_id = 2 AND p.situacao = 'ATIVA';

EXPLAIN (ANALYZE, BUFFERS)
SELECT
    p.id_matricula, p.ano_letivo, p.campus_id, p.id_aluno, p.id_curso, p.situacao, p.valor_mensalidade,
    d.observacao, d.carga_horaria_aproveitada, d.bolsa_percentual, d.documentos
FROM matriculas_vertical_principal p
JOIN matriculas_vertical_detalhe d ON d.id_matricula = p.id_matricula
WHERE p.ano_letivo = 2024 AND p.campus_id = 2 AND p.situacao = 'ATIVA';
