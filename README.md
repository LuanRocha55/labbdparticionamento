# Lab BD — Particionamento no PostgreSQL (UniATENEU)

Repositório da **Avaliação Subjetiva – 2: Particionamento no PostgreSQL**, contendo o script SQL autocontido, os planos reais de execução (`EXPLAIN (ANALYZE, BUFFERS)`) coletados no **PostgreSQL 15.8**, o relatório completo (Markdown e PDF) e o pacote `.zip` pronto para entrega.

## Arquivos do Repositório

- [`particionamento_postgresql.sql`](particionamento_postgresql.sql) — Script SQL completo e reexecutável: criação da tabela base (`600.000` matrículas), partições horizontais (`RANGE` por `ano_letivo`, `LIST` por `campus_id`, `HASH` por `id_aluno`), consultas de conferência, 3 execuções por consulta com `EXPLAIN (ANALYZE, BUFFERS)` e particionamento vertical (`matriculas_vertical_principal` + `matriculas_vertical_detalhe`).
- [`relatorio_particionamento_postgresql.pdf`](relatorio_particionamento_postgresql.pdf) — Relatório acadêmico completo em PDF (Partes 1 a 5, tabelas comparativas e planos reais identificados).
- [`relatorio_particionamento_postgresql.md`](relatorio_particionamento_postgresql.md) — Versão em Markdown do relatório completo.
- [`avaliacao2_particionamento_postgresql.zip`](avaliacao2_particionamento_postgresql.zip) — Pacote único de entrega contendo `particionamento_postgresql.sql` e `relatorio_particionamento_postgresql.pdf`.

## Resumo dos Resultados (PostgreSQL 15.8 — 600.000 registros)

| Teste | Estratégia | Partições acessadas | Buffers (shared) | Mediana (3 exec.) |
| --- | --- | --- | --- | --- |
| Por ano letivo (Q1) | Sem particionamento | Tabela inteira | 31.575 | 467,084 ms |
| Por ano letivo (Q1) | `RANGE (ano_letivo)` | 1 de 6 (`2024`) | 6.312 (-80,0%) | 70,311 ms |
| Por campus (Q2) | Sem particionamento | Tabela inteira | 31.575 | 167,396 ms |
| Por campus (Q2) | `LIST (campus_id)` | 1 de 4 (`campus 3`) | 6.320 (-80,0%) | 50,307 ms |
| Por aluno (Q3) | Sem particionamento | Tabela inteira | 31.575 | 151,406 ms |
| Por aluno (Q3) | `HASH (id_aluno)` | 1 de 8 (`p5`) | 3.959 (-87,5%) | 11,074 ms |
| Sem chave (Q4) | `HASH (id_aluno)` | 8 de 8 (todas) | 31.582 | 467,283 ms |
| Vertical V1 (só principais) | `matriculas_vertical_principal` | 1 tabela (42 MB) | 5.343 (-83,1%) | 121,963 ms |
| Vertical V2 (princ. + detalhe) | `JOIN` 1:1 (`Nested Loop`) | 2 tabelas | 98.201 (+211%) | 334,099 ms |

## Como Reproduzir em PostgreSQL 15+

```bash
createdb -U postgres lab_particionamento
psql -U postgres -d lab_particionamento -v ON_ERROR_STOP=1 -f particionamento_postgresql.sql
```
