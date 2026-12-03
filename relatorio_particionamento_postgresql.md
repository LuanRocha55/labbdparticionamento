# Avaliação Subjetiva 2 — Particionamento no PostgreSQL

**Instituição:** Centro Universitário Ateneu (UniATENEU)  
**Disciplina:** Banco de Dados  
**Aluno:** Luan Rocha  
**Ambiente de Execução:** PostgreSQL 15.8 (64-bit, Windows) — banco `lab_particionamento`  
**Arquivos da Entrega:** `particionamento_postgresql.sql` e `relatorio_particionamento_postgresql.pdf`

---

## Parte 1 — Conceitos e decisões de projeto

### 1. Diferença entre particionamento horizontal e vertical

No **particionamento horizontal**, a tabela é dividida em subconjuntos de **linhas (tuplas)**: todas as partições mantêm exatamente as mesmas colunas da tabela lógica, mas cada partição física armazena apenas os registros que satisfazem uma regra definida sobre uma chave de particionamento. No estudo de caso de matrículas, todas as 12 colunas (`id_matricula` até `documentos`) permanecem juntas em cada registro, porém os registros são separados fisicamente por **ano letivo**, por **campus** ou por **hash do aluno**.

Já no **particionamento vertical**, a tabela é dividida por **colunas (atributos)**: os registros continuam correspondendo às mesmas matrículas (1:1 por meio da chave `id_matricula`), mas os atributos são separados em duas ou mais tabelas especializadas conforme a frequência e o padrão de acesso. No cenário da instituição, os 8 **atributos principais** de uso administrativo frequente (`id_matricula`, `ano_letivo`, `data_matricula`, `campus_id`, `id_aluno`, `id_curso`, `situacao`, `valor_mensalidade`) ficam em uma tabela enxuta, enquanto os 4 **atributos de detalhe** mais pesados e menos acessados (`observacao`, `carga_horaria_aproveitada`, `bolsa_percentual`, `documentos`) vão para uma tabela complementar ligada por chave primária/estrangeira.

---

### 2. Comparação entre RANGE, LIST e HASH no estudo de caso

| Critério | RANGE | LIST | HASH |
| --- | --- | --- | --- |
| **Coluna escolhida** | `ano_letivo` | `campus_id` | `id_aluno` |
| **Distribuição dos registros** | Por faixas contínuas de valores (uma partição por ano letivo: `[2020, 2021)` até `[2025, 2026)`). Tende a acompanhar o crescimento anual da instituição. | Por valores discretos explícitos (uma partição dedicada para cada campus: `1`, `2`, `3`, `4`). O tamanho reflete a proporção de alunos por campus. | Por função de espalhamento (`MODULUS 8`, `REMAINDER 0..7`) aplicada ao `id_aluno`, distribuindo os alunos de modo quase uniforme entre 8 partições de tamanho semelhante. |
| **Consulta beneficiada** | Consultas administrativas por período ou safra acadêmica, como `WHERE ano_letivo = 2024 AND id_curso = 42 AND situacao = 'ATIVA'`. | Relatórios e atendimentos segmentados por unidade física, como `WHERE campus_id = 3 AND situacao = 'TRANCADA'`. | Consultas individuais de histórico acadêmico de um estudante específico: `WHERE id_aluno = 1066`. |
| **Limitação / quando não ajuda** | Não ajuda quando a consulta filtra apenas por `campus_id`, `id_aluno` ou `situacao` (sem `ano_letivo`); além disso, se um ano receber muito mais matrículas que os demais, surge desbalanceamento. | Não ajuda em consultas por ano letivo, curso, aluno ou situação sem `campus_id`; também sofre forte desbalanceamento se um campus concentrar a maior parte das matrículas (no experimento, o campus 1 teve 227.591 linhas e o campus 4 teve 89.886). | Não ajuda em consultas por faixa de valores (`ano_letivo BETWEEN 2022 AND 2024`), por `campus_id` ou apenas por `situacao`; além disso, dificulta arquivamento ou exclusão por período (já que dados de todos os anos ficam misturados em todas as partições). |

---

### 3. O que é *partition pruning* e como identificá-lo no plano de execução

*Partition pruning* (poda de partições) é a otimização pela qual o PostgreSQL descarta, durante o planejamento (ou no início da execução, quando usa parâmetros dinâmicos), todas as partições que comprovadamente não podem conter registros compatíveis com os predicados da cláusula `WHERE`. Assim, o mecanismo lê apenas a(s) partição(ões) relevante(s) em vez de varrer a tabela inteira.

No plano de `EXPLAIN` / `EXPLAIN (ANALYZE, BUFFERS)`, a poda pode ser identificada por evidências objetivas:

1. **Redução ou eliminação do nó `Append`:** quando apenas uma partição sobrevive ao planejamento estático, o nó `Append` nem aparece no plano — o PostgreSQL gera diretamente `Seq Scan on matriculas_range_2024` (ou `Parallel Seq Scan on matriculas_range_2024`), omitindo `2020`, `2021`, `2022`, `2023` e `2025`.
2. **Menos subplanos listados:** quando mais de uma partição é necessária (ex.: `ano_letivo IN (2024, 2025)`), o nó `Append` exibe apenas as partições elegíveis como filhos, e não todas as partições declaradas.
3. **Execução em tempo real (*run-time pruning*):** quando aparecem nós com `Subplans Removed: N` ou filhos com `(never executed)`, indicando descarte dinâmico durante a execução.

---

### 4. Avaliação crítica: *"Particionar uma tabela sempre deixa as consultas mais rápidas."*

A afirmação é **falsa**. O particionamento só reduz trabalho quando a consulta alinha seus filtros com o critério de divisão; fora desse alinhamento, pode igualar ou até piorar o desempenho em relação à tabela única. Dois exemplos concretos do estudo de caso comprovam isso:

1. **Consulta horizontal sem a chave de particionamento (filtro apenas por `situacao`):** ao executar `WHERE situacao = 'CANCELADA'` sobre `matriculas_hash` (particionada por `id_aluno`), nenhuma partição pode ser podada. O PostgreSQL precisa abrir e coordenar **8 partições** via `Parallel Append`, percorrendo os mesmos ~31.582 *buffers* da tabela base, mas pagando custo extra de planejamento (`0,590 ms` contra `0,179 ms`) e coordenação. No experimento real, a mediana na tabela `HASH` foi **467,283 ms**, sendo **2,55× mais lenta** do que na tabela sem particionamento (**183,427 ms**).
2. **Particionamento vertical quando a consulta exige colunas dos dois grupos:** ao buscar atributos principais junto com `observacao`, `carga_horaria_aproveitada`, `bolsa_percentual` e `documentos` para 23.214 matrículas, a estrutura única lê tudo em uma única passagem sequencial (**172,527 ms** e **31.575 buffers**). Já a estrutura vertical precisa executar um `JOIN` (`Nested Loop` com 23.214 `Index Scan` em `matriculas_vertical_detalhe`), saltando para **98.201 acessos a buffers** e mediana de **334,099 ms** (quase o **dobro do tempo**).

---

### 5. Necessidade de `JOIN` no particionamento vertical e custos envolvidos

Como os atributos da mesma matrícula foram divididos entre `matriculas_vertical_principal` e `matriculas_vertical_detalhe`, qualquer consulta que exija simultaneamente campos administrativos (como `ano_letivo`, `situacao`, `valor_mensalidade`) e campos detalhados (como `observacao` ou `documentos`) precisa **reconstruir a linha lógica** por meio de um `JOIN` usando a chave compartilhada `id_matricula`.

Os principais custos que surgem nesse cenário são:

- **Leitura adicional de páginas de índice e tabela:** em vez de ler cada tupla completa em uma única página da tabela original, o SGBD lê a tabela principal, consulta o índice da chave primária da tabela detalhe (`pk_matriculas_vertical_detalhe`) e busca as páginas correspondentes no segundo heap (I/O aleatório se `Nested Loop`).
- **Multiplicação de acessos a *buffers*:** no nosso teste com 23.214 linhas retornadas, cada chamada de `Index Scan` no `Nested Loop` percorreu a árvore B-tree + folha de dados, totalizando **98.201 buffers** contra **31.575 buffers** na tabela única.
- **Uso de memória/CPU para junção:** caso o otimizador opte por `Hash Join` ou `Merge Join`, há custo de alocação de `work_mem` para tabela hash ou ordenação, além do aumento no tempo de planejamento (`Planning Time`).

---

## Parte 2 — Preparação dos dados

Foi criada a tabela `matriculas_base` com **600.000 registros** sintéticos e determinísticos (acima do mínimo de 500 mil exigido), cobrindo:
- **Anos letivos:** 2020 a 2025, com distribuição crescente realista (~12% em 2020 até 20% em 2024 e 2025);
- **Campi:** 4 campi (`campus_id` 1 a 4) com participação não uniforme (~38%, ~27%, ~20%, ~15%);
- **Cursos:** 120 cursos distintos (`id_curso` de 1 a 120, acima do mínimo de 100);
- **Alunos:** 150.000 alunos distintos (`id_aluno` de 1 a 150.000, média de ~4 matrículas/aluno);
- **Situações:** 5 situações (`ATIVA`, `CONCLUIDA`, `TRANCADA`, `CANCELADA`, `TRANSFERIDA`), correlacionadas ao `ano_letivo` (anos recentes têm ~72% `ATIVA`; anos antigos predominam `CONCLUIDA` e `CANCELADA`);
- **Atributos de detalhe:** textos variados em `observacao` e `documentos`, `carga_horaria_aproveitada` (0 a 585h em múltiplos de 15) e `bolsa_percentual` (0% a 100%), mantendo cada tupla inline (~430 bytes úteis) sem disparo de TOAST externo.

> **Observação metodológica sobre índices:** em tabelas particionadas no PostgreSQL, toda `PRIMARY KEY` exige incluir a chave de partição (ex.: `(id_matricula, id_aluno)`). Em testes preliminares, isso criou um índice B-tree contendo `id_aluno` nas partições HASH ausente na tabela base, fazendo o planejador usar `Index Scan` em uma única versão. Para respeitar rigorosamente a regra do enunciado (*"não crie índices em apenas uma das versões comparadas"*), as quatro tabelas horizontais da comparação (`matriculas_base`, `matriculas_range`, `matriculas_list` e `matriculas_hash`) foram mantidas **sem índices**, assegurando comparação justa entre varredura completa e *partition pruning* puro.

### Consultas de conferência (totais, domínio e distribuição)

**Totais de registros por estrutura (todos exatamente iguais):**

| Tabela | Total de registros |
| --- | --- |
| `matriculas_base` | 600.000 |
| `matriculas_range` | 600.000 |
| `matriculas_list` | 600.000 |
| `matriculas_hash` | 600.000 |

**Cobertura dos domínios verificada em `matriculas_base`:** `6` anos letivos (`2020` a `2025`), `4` campi, `120` cursos e `5` situações distintas.

**Distribuição das partições `RANGE` (`matriculas_range`):**

| Partição (RANGE — ano_letivo) | Registros | Tamanho em disco |
| --- | --- | --- |
| `matriculas_range_2020` | 72.000 | 30 MB |
| `matriculas_range_2021` | 84.000 | 35 MB |
| `matriculas_range_2022` | 96.000 | 39 MB |
| `matriculas_range_2023` | 108.000 | 44 MB |
| `matriculas_range_2024` | 120.000 | 49 MB |
| `matriculas_range_2025` | 120.000 | 49 MB |

**Distribuição das partições `LIST` (`matriculas_list`):**

| Partição (LIST — campus_id) | Registros | Tamanho em disco |
| --- | --- | --- |
| `matriculas_list_campus_1` | 227.591 | 94 MB |
| `matriculas_list_campus_2` | 162.452 | 67 MB |
| `matriculas_list_campus_3` | 120.071 | 49 MB |
| `matriculas_list_campus_4` | 89.886 | 37 MB |

**Distribuição das partições `HASH` (`matriculas_hash`):**

| Partição (HASH — id_aluno) | Registros | Tamanho em disco |
| --- | --- | --- |
| `matriculas_hash_p0` | 75.487 | 31 MB |
| `matriculas_hash_p1` | 75.343 | 31 MB |
| `matriculas_hash_p2` | 75.363 | 31 MB |
| `matriculas_hash_p3` | 74.271 | 31 MB |
| `matriculas_hash_p4` | 74.376 | 31 MB |
| `matriculas_hash_p5` | 75.221 | 31 MB |
| `matriculas_hash_p6` | 74.298 | 31 MB |
| `matriculas_hash_p7` | 75.641 | 31 MB |

---

## Parte 3 — Comparação do particionamento horizontal

Como não houve filtros individualizados fornecidos pelo professor, foram definidos filtros livres representativos, executando cada consulta **3 vezes consecutivas** com `EXPLAIN (ANALYZE, BUFFERS)`:

- **Consulta 1 (Período — `RANGE`):** `ano_letivo = 2024 AND id_curso = 42 AND situacao = 'ATIVA'`
- **Consulta 2 (Campus — `LIST`):** `campus_id = 3 AND situacao = 'TRANCADA'`
- **Consulta 3 (Aluno — `HASH`):** `id_aluno = 1066` (10 matrículas existentes no conjunto)
- **Consulta 4 (Sem chave de particionamento):** `situacao = 'CANCELADA'` (executada na base, `RANGE`, `LIST` e `HASH`)

### Tabela comparativa de resultados (Parte 3)

| Teste | Estratégia | Partições acessadas | Linhas reais | Buffers (shared) | Tempo — execuções e mediana |
| --- | --- | --- | --- | --- | --- |
| Por ano letivo (Q1) | Sem particionamento | 1 tabela inteira (equiv. 6/6) | 700 | total=31575 (exec 1–3: hit 0→192, read 31575→31383) | 474.394; 321.592; 467.084 (med: 467.084 ms) |
| Por ano letivo (Q1) | RANGE (`ano_letivo`) | 1 de 6 (`matriculas_range_2024`) | 700 | total=6312 (exec 1–3: hit 0→192, read 6312→6120) | 97.319; 69.095; 70.311 (med: 70.311 ms) |
| Por campus (Q2) | Sem particionamento | 1 tabela inteira (equiv. 4/4) | 13450 | total=31575 (exec 1–3: hit 288→480, read 31287→31095) | 166.043; 170.621; 167.396 (med: 167.396 ms) |
| Por campus (Q2) | LIST (`campus_id`) | 1 de 4 (`matriculas_list_campus_3`) | 13450 | total=6320 (exec 1–3: hit 0→64, read 6320→6256) | 69.632; 47.186; 50.307 (med: 50.307 ms) |
| Por aluno (Q3) | Sem particionamento | 1 tabela inteira (equiv. 8/8) | 10 | total=31575 (exec 1–3: hit 576→768, read 30999→30807) | 151.406; 219.839; 131.914 (med: 151.406 ms) |
| Por aluno (Q3) | HASH (`id_aluno`) | 1 de 8 (`matriculas_hash_p5`) | 10 | total=3959 (exec 1–3: hit 3959→3959, read 0→0) | 10.815; 11.699; 11.074 (med: 11.074 ms) |
| Sem chave — situação (Q4) | Sem particionamento | 1 tabela inteira | 1 agregada (~74.955 tuplas filtradas) | total=31575 (exec 1–3: hit 864→1056, read 30711→30519) | 147.844; 183.427; 185.779 (med: 183.427 ms) |
| Sem chave — situação (Q4) | RANGE (`ano_letivo`) | 6 de 6 (todas) | 1 agregada (~74.955 tuplas filtradas) | total=31575 (exec 1–3: hit 288→4590, read 31287→26985) | 162.391; 135.917; 142.497 (med: 142.497 ms) |
| Sem chave — situação (Q4) | LIST (`campus_id`) | 4 de 4 (todas) | 1 agregada (~74.955 tuplas filtradas) | total=31581 (exec 1–3: hit 96→544, read 31485→31037) | 158.119; 161.875; 147.416 (med: 158.119 ms) |
| Sem chave — situação (Q4) | HASH (`id_aluno`) | 8 de 8 (todas) | 1 agregada (~74.955 tuplas filtradas) | total=31582 (exec 1–3: hit 0→0, read 31582→31582) | 467.283; 642.878; 256.266 (med: 467.283 ms) |

### Análise detalhada por consulta

#### Consulta 1 — Por período (`matriculas_base` vs. `matriculas_range`)
- **SQL executado:**
```sql
SELECT id_matricula, ano_letivo, campus_id, id_aluno, id_curso, situacao, valor_mensalidade
FROM matriculas_base -- (comparada com matriculas_range)
WHERE ano_letivo = 2024 AND id_curso = 42 AND situacao = 'ATIVA';
```
- **Partições consideradas:** na `matriculas_range`, apenas **1 de 6 partições** (`matriculas_range_2024`).
- **Houve *partition pruning*?** **Sim.** Evidência direta no plano: não existe nó `Append` nem referência às partições `2020`, `2021`, `2022`, `2023` ou `2025`; o `Gather` executa `Parallel Seq Scan on matriculas_range_2024` diretamente.
- **Tempos e cache:** Base teve execuções de 474.394 / 321.592 / 467.084 ms (mediana: **467.084 ms**) (31.575 buffers: de 0 hits / 31.575 reads na 1ª para 192 hits / 31.383 reads na 3ª). `RANGE` caiu para 97.319 / 69.095 / 70.311 ms (mediana: **70.311 ms**) (6.312 buffers — redução de **80,0%** nas páginas acessadas e **6,6×** mais rápida na mediana). A oscilação entre a 1ª execução (`97,319 ms`) e a 2ª/3ª (`69,095 ms` / `70,311 ms`) decorre do aquecimento inicial das páginas em cache do sistema operacional/PostgreSQL.

**Plano `EXPLAIN (ANALYZE, BUFFERS)` — Consulta 1 (Base, 1ª exec.):**
```text
Gather  (cost=1000.00..36989.11 rows=391 width=32) (actual time=0.459..474.291 rows=700 loops=1)
  Workers Planned: 2
  Workers Launched: 2
  Buffers: shared read=31575
  ->  Parallel Seq Scan on matriculas_base  (cost=0.00..35950.01 rows=163 width=32) (actual time=1.111..97.325 rows=233 loops=3)
        Filter: ((ano_letivo = 2024) AND (id_curso = 42) AND ((situacao)::text = 'ATIVA'::text))
        Rows Removed by Filter: 199767
        Buffers: shared read=31575
Planning:
  Buffers: shared hit=13 read=1 dirtied=1
Planning Time: 0.112 ms
Execution Time: 474.394 ms
```

**Plano `EXPLAIN (ANALYZE, BUFFERS)` — Consulta 1 (RANGE, 1ª exec.):**
```text
Gather  (cost=1000.00..8258.70 rows=717 width=30) (actual time=1.727..97.203 rows=700 loops=1)
  Workers Planned: 2
  Workers Launched: 2
  Buffers: shared read=6312
  ->  Parallel Seq Scan on matriculas_range_2024 matriculas_range  (cost=0.00..7187.00 rows=299 width=30) (actual time=0.423..24.323 rows=233 loops=3)
        Filter: ((ano_letivo = 2024) AND (id_curso = 42) AND ((situacao)::text = 'ATIVA'::text))
        Rows Removed by Filter: 39767
        Buffers: shared read=6312
Planning:
  Buffers: shared hit=22 read=2 dirtied=2
Planning Time: 0.566 ms
Execution Time: 97.319 ms
```

#### Consulta 2 — Por campus (`matriculas_base` vs. `matriculas_list`)
- **SQL executado:**
```sql
SELECT id_matricula, ano_letivo, campus_id, id_aluno, id_curso, situacao, valor_mensalidade
FROM matriculas_base -- (comparada com matriculas_list)
WHERE campus_id = 3 AND situacao = 'TRANCADA';
```
- **Partições consideradas:** apenas **1 de 4 partições** (`matriculas_list_campus_3`, com 120.071 registros).
- **Houve *partition pruning*?** **Sim.** O plano foi reduzido a um único `Seq Scan on matriculas_list_campus_3` (sem `Append` e sem paralelismo necessário para o volume menor), descartando os campi `1`, `2` e `4`.
- **Tempos e cache:** Base executou em 166.043 / 170.621 / 167.396 ms (mediana: **167.396 ms**) (31.575 buffers), enquanto `LIST` executou em 69.632 / 47.186 / 50.307 ms (mediana: **50.307 ms**) (6.320 buffers — redução de **80,0%** nos buffers e **3,3×** na mediana). Nota-se queda progressiva de `69,632 ms` para `47,186 ms`/`50,307 ms` à medida que páginas do campus 3 permaneceram no cache do SO e nos `shared_buffers` (`hit` subindo de `0` para `64`).

**Plano `EXPLAIN (ANALYZE, BUFFERS)` — Consulta 2 (Base, 1ª exec.):**
```text
Gather  (cost=1000.00..37724.21 rows=13992 width=32) (actual time=0.376..165.458 rows=13450 loops=1)
  Workers Planned: 2
  Workers Launched: 2
  Buffers: shared hit=288 read=31287
  ->  Parallel Seq Scan on matriculas_base  (cost=0.00..35325.01 rows=5830 width=32) (actual time=0.888..98.948 rows=4483 loops=3)
        Filter: ((campus_id = 3) AND ((situacao)::text = 'TRANCADA'::text))
        Rows Removed by Filter: 195517
        Buffers: shared hit=288 read=31287
Planning Time: 0.069 ms
Execution Time: 166.043 ms
```

**Plano `EXPLAIN (ANALYZE, BUFFERS)` — Consulta 2 (LIST, 1ª exec.):**
```text
Seq Scan on matriculas_list_campus_3 matriculas_list  (cost=0.00..8121.06 rows=13584 width=32) (actual time=0.106..68.952 rows=13450 loops=1)
  Filter: ((campus_id = 3) AND ((situacao)::text = 'TRANCADA'::text))
  Rows Removed by Filter: 106621
  Buffers: shared read=6320
Planning:
  Buffers: shared hit=20 read=1 dirtied=1
Planning Time: 0.477 ms
Execution Time: 69.632 ms
```

#### Consulta 3 — Por aluno (`matriculas_base` vs. `matriculas_hash`)
- **SQL executado:**
```sql
SELECT id_matricula, ano_letivo, campus_id, id_aluno, id_curso, situacao, valor_mensalidade
FROM matriculas_base -- (comparada com matriculas_hash)
WHERE id_aluno = 1066;
```
- **Partições consideradas:** apenas **1 de 8 partições** (`matriculas_hash_p5`, 75.221 registros).
- **Houve *partition pruning*?** **Sim.** Como o filtro usa igualdade exata na chave de hash (`id_aluno = 1066`), o planejador calcula `hashtext`/`hashint4` no planejamento e direciona o plano diretamente para `Seq Scan on matriculas_hash_p5`, descartando as outras 7 partições (`p0..p4`, `p6..p7`).
- **Tempos e cache:** Base executou em 151.406 / 219.839 / 131.914 ms (mediana: **151.406 ms**) (31.575 buffers), enquanto `HASH` executou em 10.815 / 11.699 / 11.074 ms (mediana: **11.074 ms**) (3.959 buffers — redução de **87,5%** nos buffers e **13,7×** mais rápida na mediana). Como a partição `matriculas_hash_p5` tem apenas **31 MB**, ela coube integralmente nos `128 MB` de `shared_buffers` (`shared hit=3959`, zero leituras em disco), gerando tempos extremamente estáveis (`10,8` a `11,7 ms`).

**Plano `EXPLAIN (ANALYZE, BUFFERS)` — Consulta 3 (Base, 1ª exec.):**
```text
Gather  (cost=1000.00..35700.51 rows=5 width=32) (actual time=48.198..151.377 rows=10 loops=1)
  Workers Planned: 2
  Workers Launched: 2
  Buffers: shared hit=576 read=30999
  ->  Parallel Seq Scan on matriculas_base  (cost=0.00..34700.01 rows=2 width=32) (actual time=29.443..92.280 rows=3 loops=3)
        Filter: (id_aluno = 1066)
        Rows Removed by Filter: 199997
        Buffers: shared hit=576 read=30999
Planning Time: 0.047 ms
Execution Time: 151.406 ms
```

**Plano `EXPLAIN (ANALYZE, BUFFERS)` — Consulta 3 (HASH, 1ª exec.):**
```text
Seq Scan on matriculas_hash_p5 matriculas_hash  (cost=0.00..4899.26 rows=4 width=32) (actual time=2.944..10.802 rows=10 loops=1)
  Filter: (id_aluno = 1066)
  Rows Removed by Filter: 75211
  Buffers: shared hit=3959
Planning:
  Buffers: shared hit=19 read=2 dirtied=2
Planning Time: 0.130 ms
Execution Time: 10.815 ms
```

#### Consulta 4 — Sem a chave de particionamento (`WHERE situacao = 'CANCELADA'`)
- **SQL executado:**
```sql
SELECT COUNT(*), ROUND(AVG(valor_mensalidade), 2) AS media_mensalidade
FROM matriculas_base -- (comparada com RANGE, LIST e HASH)
WHERE situacao = 'CANCELADA';
```
- **Partições consideradas:** **todas** as partições em todas as estratégias (`6/6` em `RANGE`, `4/4` em `LIST` e `8/8` em `HASH`).
- **Houve *partition pruning*?** **Não.** Evidência direta: o plano exibe `Parallel Append` listando explicitamente todas as 6 partições em `RANGE`, todas as 4 em `LIST` e todas as 8 em `HASH`.
- **Tempos e cache:** Base obteve 147.844 / 183.427 / 185.779 ms (mediana: **183.427 ms**) (31.575 buffers); `RANGE` obteve 162.391 / 135.917 / 142.497 ms (mediana: **142.497 ms**) (31.575 buffers); `LIST` obteve 158.119 / 161.875 / 147.416 ms (mediana: **158.119 ms**) (31.581 buffers); e `HASH` obteve 467.283 / 642.878 / 256.266 ms (mediana: **467.283 ms**) (31.582 buffers, todos `read=31582`, `hit=0`). Em todas as estratégias, a tabela inteira ultrapassa os `128 MB` de `shared_buffers` (total ~247 MB), provocando despejo de cache e leitura de disco/SO, com forte degradação no `HASH` devido à coordenação de 8 subplanos em `Parallel Append` e I/O concorrente.

**Plano `EXPLAIN (ANALYZE, BUFFERS)` — Consulta 4 (Base, 1ª exec.):**
```text
Finalize Aggregate  (cost=35855.41..35855.42 rows=1 width=40) (actual time=123.382..147.797 rows=1 loops=1)
  Buffers: shared hit=864 read=30711
  ->  Gather  (cost=35855.18..35855.39 rows=2 width=40) (actual time=123.305..147.739 rows=3 loops=1)
        Workers Planned: 2
        Workers Launched: 2
        Buffers: shared hit=864 read=30711
        ->  Partial Aggregate  (cost=34855.18..34855.19 rows=1 width=40) (actual time=98.475..98.475 rows=1 loops=3)
              Buffers: shared hit=864 read=30711
              ->  Parallel Seq Scan on matriculas_base  (cost=0.00..34700.01 rows=31033 width=6) (actual time=0.384..94.889 rows=24985 loops=3)
                    Filter: ((situacao)::text = 'CANCELADA'::text)
                    Rows Removed by Filter: 175015
                    Buffers: shared hit=864 read=30711
Planning:
  Buffers: shared hit=15 read=3
Planning Time: 0.111 ms
Execution Time: 147.844 ms
```

**Plano `EXPLAIN (ANALYZE, BUFFERS)` — Consulta 4 (RANGE — todas as 6 partições, 1ª exec.):**
```text
Finalize Aggregate  (cost=36013.85..36013.86 rows=1 width=40) (actual time=141.292..162.316 rows=1 loops=1)
  Buffers: shared hit=288 read=31287
  ->  Gather  (cost=36013.62..36013.83 rows=2 width=40) (actual time=141.150..162.305 rows=3 loops=1)
        Workers Planned: 2
        Workers Launched: 2
        Buffers: shared hit=288 read=31287
        ->  Partial Aggregate  (cost=35013.62..35013.63 rows=1 width=40) (actual time=104.930..104.931 rows=1 loops=3)
              Buffers: shared hit=288 read=31287
              ->  Parallel Append  (cost=0.00..34856.81 rows=31362 width=5) (actual time=0.508..101.257 rows=24985 loops=3)
                    Buffers: shared hit=288 read=31287
                    ->  Parallel Seq Scan on matriculas_range_2025 matriculas_range_6  (cost=0.00..6938.00 rows=4053 width=6) (actual time=0.470..54.343 rows=9738 loops=1)
                          Filter: ((situacao)::text = 'CANCELADA'::text)
                          Rows Removed by Filter: 110262
                          Buffers: shared read=6313
                    ->  Parallel Seq Scan on matriculas_range_2024 matriculas_range_5  (cost=0.00..6937.00 rows=3897 width=5) (actual time=0.983..54.202 rows=9492 loops=1)
                          Filter: ((situacao)::text = 'CANCELADA'::text)
                          Rows Removed by Filter: 110508
                          Buffers: shared hit=288 read=6024
                    ->  Parallel Seq Scan on matriculas_range_2023 matriculas_range_4  (cost=0.00..6247.50 rows=5466 width=5) (actual time=0.528..17.589 rows=4298 loops=3)
                          Filter: ((situacao)::text = 'CANCELADA'::text)
                          Rows Removed by Filter: 31702
                          Buffers: shared read=5685
                    ->  Parallel Seq Scan on matriculas_range_2022 matriculas_range_3  (cost=0.00..5553.00 rows=4876 width=6) (actual time=0.274..23.790 rows=5820 loops=2)
                          Filter: ((situacao)::text = 'CANCELADA'::text)
                          Rows Removed by Filter: 42180
                          Buffers: shared read=5053
                    ->  Parallel Seq Scan on matriculas_range_2021 matriculas_range_2  (cost=0.00..4859.50 rows=7076 width=5) (actual time=0.015..45.022 rows=16657 loops=1)
                          Filter: ((situacao)::text = 'CANCELADA'::text)
                          Rows Removed by Filter: 67343
                          Buffers: shared read=4422
                    ->  Parallel Seq Scan on matriculas_range_2020 matriculas_range_1  (cost=0.00..4165.00 rows=5994 width=5) (actual time=0.064..45.094 rows=14531 loops=1)
                          Filter: ((situacao)::text = 'CANCELADA'::text)
                          Rows Removed by Filter: 57469
                          Buffers: shared read=3790
Planning:
  Buffers: shared hit=25 read=5 dirtied=5
Planning Time: 0.912 ms
Execution Time: 162.391 ms
```

**Plano `EXPLAIN (ANALYZE, BUFFERS)` — Consulta 4 (HASH — todas as 8 partições, 1ª exec.):**
```text
Finalize Aggregate  (cost=36018.53..36018.54 rows=1 width=40) (actual time=314.139..467.176 rows=1 loops=1)
  Buffers: shared read=31582 written=19
  ->  Gather  (cost=36018.30..36018.51 rows=2 width=40) (actual time=180.767..467.135 rows=3 loops=1)
        Workers Planned: 2
        Workers Launched: 2
        Buffers: shared read=31582 written=19
        ->  Partial Aggregate  (cost=35018.30..35018.31 rows=1 width=40) (actual time=130.755..130.777 rows=1 loops=3)
              Buffers: shared read=31582 written=19
              ->  Parallel Append  (cost=0.00..34862.65 rows=31130 width=6) (actual time=0.487..126.869 rows=24985 loops=3)
                    Buffers: shared read=31582 written=19
                    ->  Parallel Seq Scan on matriculas_hash_p7 matriculas_hash_8  (cost=0.00..4375.96 rows=3877 width=6) (actual time=0.664..54.204 rows=9474 loops=1)
                          Filter: ((situacao)::text = 'CANCELADA'::text)
                          Rows Removed by Filter: 66167
                          Buffers: shared read=3982 written=7
                    ->  Parallel Seq Scan on matriculas_hash_p0 matriculas_hash_1  (cost=0.00..4366.16 rows=3832 width=6) (actual time=0.728..54.863 rows=9325 loops=1)
                          Filter: ((situacao)::text = 'CANCELADA'::text)
                          Rows Removed by Filter: 66162
                          Buffers: shared read=3973 written=4
                    ->  Parallel Seq Scan on matriculas_hash_p2 matriculas_hash_3  (cost=0.00..4359.52 rows=3933 width=5) (actual time=2.077..51.155 rows=9377 loops=1)
                          Filter: ((situacao)::text = 'CANCELADA'::text)
                          Rows Removed by Filter: 65986
                          Buffers: shared read=3967
                    ->  Parallel Seq Scan on matriculas_hash_p1 matriculas_hash_2  (cost=0.00..4358.41 rows=3984 width=6) (actual time=0.485..16.258 rows=3181 loops=3)
                          Filter: ((situacao)::text = 'CANCELADA'::text)
                          Rows Removed by Filter: 21934
                          Buffers: shared read=3966 written=1
                    ->  Parallel Seq Scan on matriculas_hash_p5 matriculas_hash_6  (cost=0.00..4350.78 rows=3851 width=6) (actual time=0.012..36.286 rows=9317 loops=1)
                          Filter: ((situacao)::text = 'CANCELADA'::text)
                          Rows Removed by Filter: 65904
                          Buffers: shared read=3959
                    ->  Parallel Seq Scan on matriculas_hash_p4 matriculas_hash_5  (cost=0.00..4302.38 rows=3858 width=6) (actual time=0.013..35.481 rows=9302 loops=1)
                          Filter: ((situacao)::text = 'CANCELADA'::text)
                          Rows Removed by Filter: 65074
                          Buffers: shared read=3915 written=5
                    ->  Parallel Seq Scan on matriculas_hash_p6 matriculas_hash_7  (cost=0.00..4297.97 rows=3869 width=6) (actual time=0.012..47.442 rows=9232 loops=1)
                          Filter: ((situacao)::text = 'CANCELADA'::text)
                          Rows Removed by Filter: 65066
                          Buffers: shared read=3911 written=2
                    ->  Parallel Seq Scan on matriculas_hash_p3 matriculas_hash_4  (cost=0.00..4295.83 rows=3926 width=6) (actual time=0.062..45.980 rows=9385 loops=1)
                          Filter: ((situacao)::text = 'CANCELADA'::text)
                          Rows Removed by Filter: 64886
                          Buffers: shared read=3909
Planning:
  Buffers: shared hit=34 read=8 dirtied=8
Planning Time: 0.799 ms
Execution Time: 467.283 ms
```

---

## Parte 4 — Aplicação do particionamento vertical

Os 600.000 registros foram divididos em duas tabelas com relacionamento **1:1** via `id_matricula` (`PRIMARY KEY` em ambas e `FOREIGN KEY` de detalhe para principal):
- `matriculas_vertical_principal`: 8 atributos principais (`id_matricula`, `ano_letivo`, `data_matricula`, `campus_id`, `id_aluno`, `id_curso`, `situacao`, `valor_mensalidade`);
- `matriculas_vertical_detalhe`: `id_matricula` + 4 atributos de detalhe (`observacao`, `carga_horaria_aproveitada`, `bolsa_percentual`, `documentos`).

### Conferência de linhas e tamanho em disco

| Tabela | Registros | Tamanho Heap | Tamanho Total (c/ índices) |
| --- | --- | --- | --- |
| `matriculas_base` | 600.000 | 247 MB | 247 MB |
| `matriculas_vertical_principal` | 600.000 | 42 MB | 55 MB |
| `matriculas_vertical_detalhe` | 600.000 | 223 MB | 236 MB |

A separação reduziu a tabela de atributos principais de **247 MB (31.575 páginas)** para apenas **42 MB de heap (5.343 páginas)** — uma compactação de **83,1%** no espaço de dados administrativos frequentemente varridos.

### Tabela comparativa de resultados (Parte 4)

| Caso de Teste | Estrutura | Tabelas acessadas | Linhas reais | Buffers (shared) | Tempo — execuções e mediana |
| --- | --- | --- | --- | --- | --- |
| V1 — Somente principais | Tabela única (`matriculas_base`) | 1 (`matriculas_base`) | 23214 | total=31575 (exec 1–3: hit 96→288, read 31479→31287) | 198.538; 185.965; 156.544 (med: 185.965 ms) |
| V1 — Somente principais | Vertical (`matriculas_vertical_principal`) | 1 (`matriculas_vertical_principal`) | 23214 | total=5343 (exec 1–3: hit 2520→2648, read 2823→2695) | 121.963; 79.926; 172.118 (med: 121.963 ms) |
| V2 — Principais + detalhe | Tabela única (`matriculas_base`) | 1 (`matriculas_base`) | 23214 | total=31575 (exec 1–3: hit 384→576, read 31191→30999) | 153.717; 172.527; 300.290 (med: 172.527 ms) |
| V2 — Principais + detalhe | Vertical c/ JOIN (`principal` + `detalhe`) | 2 (`principal` + `detalhe`) | 23214 | total=98201 (exec 1–3: hit 86871→93662, read 11330→4539) | 400.722; 334.099; 211.795 (med: 334.099 ms) |

### Casos comparados (`EXPLAIN (ANALYZE, BUFFERS)`)

#### Caso V1 — Consulta retornando somente atributos principais
- **SQL executado:**
```sql
-- Tabela base vs matriculas_vertical_principal
SELECT id_matricula, ano_letivo, campus_id, id_aluno, id_curso, situacao, valor_mensalidade
FROM matriculas_vertical_principal
WHERE ano_letivo = 2024 AND campus_id = 2 AND situacao = 'ATIVA';
```

**Plano `EXPLAIN (ANALYZE, BUFFERS)` — V1 (Base, 1ª exec.):**
```text
Gather  (cost=1000.00..38228.21 rows=12782 width=32) (actual time=1.250..197.474 rows=23214 loops=1)
  Workers Planned: 2
  Workers Launched: 2
  Buffers: shared hit=96 read=31479
  ->  Parallel Seq Scan on matriculas_base  (cost=0.00..35950.01 rows=5326 width=32) (actual time=0.676..110.151 rows=7738 loops=3)
        Filter: ((ano_letivo = 2024) AND (campus_id = 2) AND ((situacao)::text = 'ATIVA'::text))
        Rows Removed by Filter: 192262
        Buffers: shared hit=96 read=31479
Planning Time: 0.164 ms
Execution Time: 198.538 ms
```

**Plano `EXPLAIN (ANALYZE, BUFFERS)` — V1 (Vertical Principal, 1ª exec.):**
```text
Gather  (cost=1000.00..11940.50 rows=12225 width=32) (actual time=0.606..120.786 rows=23214 loops=1)
  Workers Planned: 2
  Workers Launched: 2
  Buffers: shared hit=2520 read=2823
  ->  Parallel Seq Scan on matriculas_vertical_principal  (cost=0.00..9718.00 rows=5094 width=32) (actual time=0.030..32.554 rows=7738 loops=3)
        Filter: ((ano_letivo = 2024) AND (campus_id = 2) AND ((situacao)::text = 'ATIVA'::text))
        Rows Removed by Filter: 192262
        Buffers: shared hit=2520 read=2823
Planning:
  Buffers: shared hit=18
Planning Time: 0.161 ms
Execution Time: 121.963 ms
```

#### Caso V2 — Consulta retornando atributos principais e de detalhe
- **SQL executado:**
```sql
-- Tabela base vs JOIN vertical
SELECT
    p.id_matricula, p.ano_letivo, p.campus_id, p.id_aluno, p.id_curso, p.situacao, p.valor_mensalidade,
    d.observacao, d.carga_horaria_aproveitada, d.bolsa_percentual, d.documentos
FROM matriculas_vertical_principal p
JOIN matriculas_vertical_detalhe d ON d.id_matricula = p.id_matricula
WHERE p.ano_letivo = 2024 AND p.campus_id = 2 AND p.situacao = 'ATIVA';
```

**Plano `EXPLAIN (ANALYZE, BUFFERS)` — V2 (Base, 1ª exec.):**
```text
Gather  (cost=1000.00..38228.21 rows=12782 width=370) (actual time=0.428..152.857 rows=23214 loops=1)
  Workers Planned: 2
  Workers Launched: 2
  Buffers: shared hit=384 read=31191
  ->  Parallel Seq Scan on matriculas_base  (cost=0.00..35950.01 rows=5326 width=370) (actual time=1.439..102.382 rows=7738 loops=3)
        Filter: ((ano_letivo = 2024) AND (campus_id = 2) AND ((situacao)::text = 'ATIVA'::text))
        Rows Removed by Filter: 192262
        Buffers: shared hit=384 read=31191
Planning Time: 0.076 ms
Execution Time: 153.717 ms
```

**Plano `EXPLAIN (ANALYZE, BUFFERS)` — V2 (Vertical com JOIN, 1ª exec.):**
```text
Gather  (cost=1000.42..33727.22 rows=12225 width=370) (actual time=1.169..394.122 rows=23214 loops=1)
  Workers Planned: 2
  Workers Launched: 2
  Buffers: shared hit=86871 read=11330 written=5336
  ->  Nested Loop  (cost=0.42..31504.72 rows=5094 width=370) (actual time=0.744..139.225 rows=7738 loops=3)
        Buffers: shared hit=86871 read=11330 written=5336
        ->  Parallel Seq Scan on matriculas_vertical_principal p  (cost=0.00..9718.00 rows=5094 width=32) (actual time=0.660..35.326 rows=7738 loops=3)
              Filter: ((ano_letivo = 2024) AND (campus_id = 2) AND ((situacao)::text = 'ATIVA'::text))
              Rows Removed by Filter: 192262
              Buffers: shared hit=1788 read=3555 written=62
        ->  Index Scan using pk_matriculas_vertical_detalhe on matriculas_vertical_detalhe d  (cost=0.42..4.28 rows=1 width=346) (actual time=0.013..0.013 rows=1 loops=23214)
              Index Cond: (id_matricula = p.id_matricula)
              Buffers: shared hit=85083 read=7775 written=5274
Planning:
  Buffers: shared hit=61 read=16 dirtied=1
Planning Time: 1.524 ms
Execution Time: 400.722 ms
```

### Análise crítica do particionamento vertical (Parte 4)

1. **Quantas tabelas o plano vertical acessa?**
   - No **Caso V1**, o plano acessa **apenas 1 tabela** (`Parallel Seq Scan on matriculas_vertical_principal`), dispensando completamente o acesso a `matriculas_vertical_detalhe`.
   - No **Caso V2**, o plano precisa acessar **2 tabelas**: lê `matriculas_vertical_principal` via `Parallel Seq Scan` e faz um `Nested Loop` executando `23.214` buscas por `Index Scan using pk_matriculas_vertical_detalhe on matriculas_vertical_detalhe`.
2. **Diferenças em linhas, buffers e tempo:**
   - **Linhas:** ambos os modelos retornam exatamente **23.214 linhas reais** (com 192.262 linhas descartadas por worker no `Parallel Seq Scan`).
   - **Buffers:** em V1, o volume de páginas caiu de **31.575** (base) para **5.343** (vertical) — redução de **83,1%**, permitindo que quase metade dos blocos já viesse de `shared hit` (`2.520`–`2.648`). Em V2, ocorreu o inverso: os acessos a *buffers* saltaram de **31.575** (base) para **98.201** (`86.871 hit + 11.330 read` na 1ª exec.) — **3,11× mais buffers** devido às 23.214 descidas na B-tree do índice de detalhe.
   - **Tempo:** em V1, a mediana caiu de **185,965 ms** para **121,963 ms** (**-34,4%**; na 2ª exec. chegou a `79,926 ms`, enquanto a 3ª teve jitter pontual para `172,118 ms`). Já em V2, a estrutura vertical foi **quase 2× mais lenta** na mediana: **334,099 ms** (`400,722 / 334,099 / 211,795 ms`) contra **172,527 ms** (`153,717 / 172,527 / 300,290 ms`) da tabela única.
3. **Quando ajuda e quando prejudica:**
   - **Ajuda** quando a grande maioria das cargas de trabalho (relatórios gerenciais, painéis financeiros, conferência de vagas) consulta apenas os atributos principais, pois reduz drasticamente o tamanho da tabela em memória (`42 MB` vs. `247 MB`), aumenta a taxa de *cache hit* e reduz I/O sequencial.
   - **Prejudica** quando consultas frequentes recuperam um volume grande de registros trazendo também colunas de detalhe (`observacao`, `documentos`), pois impõe o custo de `JOIN`, multiplicação de *buffers* via `Index Scan` (ou memória de `Hash Join`) e manutenção adicional de duas tabelas e dois índices nas operações de `INSERT`/`UPDATE`/`DELETE`.

---

## Parte 5 — Análise individual dos resultados

### 1. Qual consulta apresentou evidência mais clara de redução do trabalho por particionamento?

A redução mais expressiva ocorreu na **Consulta 3 (por aluno, `id_aluno = 1066`, usando particionamento `HASH`)**, na qual os *buffers* caíram de **31.575** na `matriculas_base` para **3.959** na `matriculas_hash` (**-87,5% de blocos lidos**) e a mediana de tempo caiu de **151,406 ms** para **11,074 ms** (ganho de **13,7×**), pois a partição única `matriculas_hash_p5` (31 MB) coube inteira em `shared_buffers` (`shared hit=3959`, zero leitura em disco). Logo em seguida vêm `RANGE` (**-80,0%** de *buffers*, de 31.575 para 6.312; mediana **6,6×** menor) e `LIST` (**-80,0%** de *buffers*, de 31.575 para 6.320; mediana **3,3×** menor).

**Trecho real do plano que sustenta a conclusão (`Q3_Aluno_HASH`, 1ª execução):**
```text
Seq Scan on matriculas_hash_p5 matriculas_hash  (cost=0.00..4899.26 rows=4 width=32) (actual time=2.944..10.802 rows=10 loops=1)
  Filter: (id_aluno = 1066)
  Rows Removed by Filter: 75211
  Buffers: shared hit=3959
Planning Time: 0.130 ms
Execution Time: 10.815 ms
```
O plano confirma que apenas `matriculas_hash_p5` (75.221 registros) foi varrida — sem `Append` e sem tocar nas outras 7 partições —, contrastando com os 31.575 *buffers* e 599.990 linhas descartadas na `matriculas_base`.

---

### 2. Em qual teste o tempo não refletiu diretamente o número de partições acessadas?

O caso mais evidente foi a **Consulta 4 (sem chave de particionamento, `WHERE situacao = 'CANCELADA'`)**: todas as versões leram rigorosamente toda a massa de dados (~31.575 a 31.582 *buffers*), porém a tabela **`HASH` (8 partições)** obteve mediana de **467,283 ms** (`467,283 / 642,878 / 256,266 ms`), contra **183,427 ms** na tabela sem particionamento, **142,497 ms** no `RANGE` (6 partições) e **158,119 ms** no `LIST` (4 partições).

**Explicação baseada no resultado observado:**
1. Embora o volume de dados lidos em páginas seja idêntico (~31.580 páginas / ~247 MB, maior que os 128 MB de `shared_buffers`), na execução do `HASH` todas as páginas resultaram em **`shared hit=0` e `shared read=31582`** nas 3 rodadas (despejo de cache em anel durante varredura sequencial grande somado à concorrência de `Parallel Append` alternando entre 8 relações físicas diferentes).
2. Cada partição extra adiciona custo de planejamento (`0,590 ms` mediano em `HASH` vs. `0,179 ms` na base), abertura de descritores/estatísticas e coordenação entre os 2 *workers* paralelos no `Parallel Append`, além de oscilações de I/O e escalonamento do sistema operacional (visível também no pico de `642,878 ms` na 2ª execução de `HASH` e no pico de `172,118 ms` na 3ª execução de `V1_Principal_Vertical`).

---

### 3. O que mudou entre `rows` estimado e `actual rows`, e qual o efeito na escolha do plano?

Observamos dois casos reais diretamente ligados à correlação entre colunas no estudo de caso (nas matrículas geradas, `ano_letivo = 2024` concentra ~72% de registros `'ATIVA'`, enquanto nos anos 2020–2021 predomina `'CONCLUIDA'`):

1. **Na Consulta 1 (Base vs. `RANGE`):**
   - Na `matriculas_base`, ao filtrar `ano_letivo = 2024 AND id_curso = 42 AND situacao = 'ATIVA'`, o PostgreSQL estimou **`rows=391`** porque multiplica as seletividades individuais assumindo independência estatística entre `ano_letivo` e `situacao` (usando a taxa global de `'ATIVA'` da tabela toda). O valor real foi **`actual rows=700`** (subestimação de 44,1%).
   - Já na partição `matriculas_range_2024`, como o `ANALYZE` gera estatísticas isoladas para o ano de 2024, o planejador conhecia a real frequência de `'ATIVA'` naquele ano e estimou **`rows=717`**, praticamente idêntico ao real (`700`, erro de apenas 2,4%).
2. **No Particionamento Vertical (V1 e V2):**
   - Ao filtrar `ano_letivo = 2024 AND campus_id = 2 AND situacao = 'ATIVA'`, o planejador estimou **`rows=12.782`** na tabela base e **`rows=12.225`** na `matriculas_vertical_principal`, mas o valor real foi **`actual rows=23.214`** (quase o **dobro** do estimado!).
   - **Efeito na escolha do plano:** essa subestimação de cardinalidade afetou diretamente o plano de **V2** (`JOIN`). Estimando apenas ~12 mil linhas (em vez de 23,2 mil), o otimizador considerou barato fazer **`Nested Loop` + `Index Scan` em `matriculas_vertical_detalhe`**, executando **23.214 buscas indexadas** (`loops=23214`) que consumiram **98.201 buffers** e levaram **334,099 ms** — enquanto uma leitura sequencial combinada com `Hash Join` teria percorrido toda a tabela detalhe (28.573 páginas) com menos da metade dos acessos a *buffers*! Em consultas mais complexas, subestimativas desse tipo induzem `Nested Loop` onde `Hash Join` seria superior, ou subdimensionam tabelas hash causando *spill* para disco.

---

### 4. Estratégia recomendada para o cenário da instituição

Considerando o padrão de consultas relatado (consultas por ano letivo, campus e aluno; predominância de leituras administrativas e consultas pontuais com detalhes), a recomendação mais equilibrada para produção é **uma estratégia híbrida baseada em particionamento horizontal por `RANGE (ano_letivo)` combinado com índices B-tree bem direcionados (e particionamento vertical opcional conforme proporção de uso dos detalhes)**:

1. **Eixo principal — Particionamento `RANGE` por `ano_letivo`:**
   - Atende nativamente às consultas por período letivo (as mais frequentes em gestão acadêmica e relatórios anuais) com *partition pruning* de alta eficiência (**-80% de I/O** no experimento de 6 anos, e ganho ainda maior ao longo de 10–15 anos).
   - Facilita drasticamente a **gestão do ciclo de vida dos dados**: anos antigos (`2020`, `2021`) podem ser compactados, movidos para *tablespaces* mais baratos ou desanexados (`DETACH PARTITION`) para arquivo morto sem travar a tabela inteira com `DELETE` em massa.
2. **Apoio às consultas por aluno e campus — Índices B-tree em vez de múltiplas estratégias simultâneas:**
   - Como o PostgreSQL permite apenas um esquema de particionamento físico por tabela, escolher `RANGE` por `ano_letivo` significa que filtros por `id_aluno` ou `campus_id` sem `ano_letivo` não fariam *pruning*. Em vez de sub-particionar excessivamente (o que multiplicaria o número de partições e o custo de `Planning Time` e `Parallel Append`, como visto no `HASH`), recomenda-se criar **índices B-tree** locais por partição em `id_aluno` (altíssima seletividade) e índice composto `(campus_id, situacao)` (ou estatísticas estendidas `CREATE STATISTICS` para corrigir a correlação `ano_letivo`/`situacao`).
3. **Particionamento vertical (condicional ao perfil de carga):**
   - Só deve ser combinado ao modelo caso o monitoramento em produção comprove que **mais de 75%–80% das consultas** acessam apenas os atributos administrativos e que os campos `observacao` e `documentos` tenham crescido em volume.
   - **Custos a considerar:** toda inserção/atualização passa a gravar em duas tabelas e atualizar índices duplicados; e qualquer relatório completo que una os dois grupos paga o custo de `JOIN` e aumento de *buffers* observado no Caso V2 (**98.201 vs. 31.575 buffers**), exigindo atenção para evitar `Nested Loop` excessivos quando muitas linhas são retornadas.
