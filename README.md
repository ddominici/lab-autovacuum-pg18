# Lab — Come rompere l'autovacuum di PostgreSQL 18

Lab riproducibile con Docker per vedere **dal vivo** i 5 modi più comuni in cui l'autovacuum smette di fare il suo lavoro, e le novità di PostgreSQL 18 che aiutano a diagnosticarli.

Testato su PostgreSQL 18.7.

## Requisiti

- Docker con Docker Compose v2
- ~200 MB di spazio, porta locale `55432` libera
- Due terminali (alcuni scenari richiedono una sessione "colpevole" aperta in parallelo)

## Struttura

```
lab-autovacuum-pg18/
├── docker-compose.yml        # PG18 con autovacuum "nervoso" (naptime 5s) e log completi
├── sql/01_setup.sql          # tabella ordini (1M righe), viste v_salute e v_sospetti, procedura sporca()
└── scenari/
    ├── 00_baseline.sql            # autovacuum che funziona
    ├── 01_transazione_appesa.sql  # idle in transaction che blocca l'orizzonte xmin
    ├── 02_prepared_orfana.sql     # prepared transaction che sopravvive al riavvio
    ├── 03_lock_conflict.sql       # lock che fa saltare il turno all'autovacuum
    ├── 04_freno_a_mano.sql        # throttling eccessivo + cancellazione da DDL
    ├── 05_tabella_gigante.sql     # autovacuum_vacuum_max_threshold (novità PG18)
    └── 99_reset.sql               # riporta il lab allo stato iniziale
```

## Avvio

```bash
docker compose up -d
docker compose ps            # attendi lo stato "healthy" (il setup carica 1M righe, ~5 secondi)
```

Alias comodi (bash/zsh):

```bash
alias labsql='docker compose exec pg psql -U postgres -d lab'
alias lablog='docker compose logs -f pg | grep -E -A8 "automatic vacuum|skipping vacuum|canceling autovacuum"'
```

Tieni aperto `lablog` in un terminale: è lì che si vede la verità.

## Gli strumenti del lab

| Oggetto | Cosa fa |
|---|---|
| `CALL sporca();` | aggiorna ~95.000 righe a caso → ~95.000 tuple morte |
| `SELECT * FROM v_salute;` | tuple vive/morte, ultimo autovacuum, conteggio e **`total_autovacuum_time`** (nuova colonna PG18) |
| `SELECT * FROM v_sospetti;` | chi sta trattenendo l'orizzonte xmin: sessioni, prepared transaction, replication slot |

La tabella `ordini` ha soglie basse (scale factor 5%): l'autovacuum parte dopo ~51.000 tuple morte.

> **Nota tecnica:** gli script fanno `\c` (riconnessione) subito dopo `CALL sporca()`. Le statistiche di una sessione vengono inviate al cumulative stats system quando la sessione è *idle*: se la stessa sessione resta occupata in `pg_sleep`, l'autovacuum non vede le tuple morte. È un dettaglio che in produzione non conta, ma in un lab sì.

---

## Scenario 0 — Baseline

```bash
labsql -f /scenari/00_baseline.sql
```

Atteso: `n_dead_tup` torna a 0 in pochi secondi, `autovacuum_count` e `total_autovacuum_ms` crescono.

## Scenario 1 — La transazione dimenticata

**Terminale A** (la sessione colpevole, lasciala aperta):

```sql
labsql
BEGIN ISOLATION LEVEL REPEATABLE READ;
SELECT count(*) FROM ordini;
-- non fare COMMIT
```

**Terminale B:**

```bash
labsql -f /scenari/01_transazione_appesa.sql
```

Cosa vedrai: l'autovacuum **gira in loop** (nel nostro test: 7 passaggi in 30 secondi, ogni volta 9.300 pagine lette) ma rimuove **zero** tuple. Nel log:

```
tuples: 0 removed, 1095145 remain, 95145 are dead but not yet removable
removable cutoff: 785, which was 2 XIDs old when operation ended
```

Fix: `COMMIT`/`ROLLBACK` nel terminale A, oppure `pg_terminate_backend(pid)`.
Prevenzione: `idle_in_transaction_session_timeout` (es. `5min`) e un alert su `v_sospetti`.

## Scenario 2 — La prepared transaction orfana

```bash
labsql -f /scenari/02_prepared_orfana.sql
docker compose restart pg
labsql -c "SELECT * FROM v_sospetti;"     # è ancora lì
labsql -c "ROLLBACK PREPARED 'pagamento_mai_confermato';"
```

È lo scenario più subdolo: non c'è nessuna sessione in `pg_stat_activity`, e sopravvive al riavvio.

## Scenario 3 — Il lock che fa saltare il turno

**Terminale A:**

```sql
labsql
BEGIN;
LOCK TABLE ordini IN SHARE UPDATE EXCLUSIVE MODE;
```

**Terminale B:**

```bash
labsql -f /scenari/03_lock_conflict.sql
```

Nel log, a ripetizione: `skipping vacuum of "ordini" --- lock not available`.
Senza `log_autovacuum_min_duration` impostato non lo vedresti mai.

Stesso lock preso da: `CREATE INDEX CONCURRENTLY`, `ANALYZE` manuale, `ALTER TABLE ... SET (...)`, `REINDEX CONCURRENTLY`.

## Scenario 4 — Il freno a mano tirato

```bash
labsql -f /scenari/04_freno_a_mano.sql
```

Con `cost_limit = 10` e `cost_delay = 100ms` sulla tabella, `pg_stat_progress_vacuum.delay_time` (novità PG18, richiede `track_cost_delay_timing = on`) mostra che il worker passa ~quasi tutto il tempo a dormire (nel test: 23 secondi di sleep su ~25 di esecuzione, al 24% della tabella).

Poi lo script rimuove il freno con `ALTER TABLE ... RESET` e succede una cosa istruttiva: l'`ALTER TABLE` chiede un lock in conflitto e PostgreSQL **cancella** l'autovacuum in corso (`ERROR: canceling autovacuum task`). Il lavoro fatto fino a quel momento è perso. Il giro successivo, senza freno, finisce in 3 secondi.

Morale: DDL frequenti su una tabella grande possono impedire all'autovacuum di arrivare in fondo. Mai.

## Scenario 5 — La tabella troppo grande per la formula

```bash
labsql -f /scenari/05_tabella_gigante.sql
```

Soglia classica: `autovacuum_vacuum_threshold + autovacuum_vacuum_scale_factor × reltuples`.
Con i default (50 + 20%) una tabella da 1 miliardo di righe aspetta **200 milioni** di tuple morte.

PG18 introduce `autovacuum_vacuum_max_threshold` (default 100.000.000), impostabile anche per tabella. Lo scenario lo abbassa a 50.000 su `ordini` e l'autovacuum parte subito, anche se la formula classica chiederebbe 200.050 tuple morte.

Il modo per "romperlo": `autovacuum_vacuum_max_threshold = -1` → torni al comportamento pre-18.

## Reset e pulizia

```bash
labsql -f /scenari/99_reset.sql     # torna allo stato iniziale
docker compose down -v              # elimina tutto
```

## Query da portarsi in produzione

```sql
-- 1. Chi trattiene l'orizzonte xmin
SELECT pid, usename, application_name, state,
       greatest(age(backend_xid), age(backend_xmin)) AS eta_xid,
       now() - xact_start AS durata
FROM pg_stat_activity
WHERE coalesce(backend_xid, backend_xmin) IS NOT NULL
ORDER BY eta_xid DESC NULLS LAST;

SELECT gid, prepared, age(transaction) FROM pg_prepared_xacts;

SELECT slot_name, active, age(xmin), age(catalog_xmin)
FROM pg_replication_slots;

-- 2. Tabelle dove autovacuum lavora tanto (PG18)
SELECT relname, n_dead_tup, autovacuum_count,
       round(total_autovacuum_time / 1000) AS autovacuum_sec,
       round(total_autovacuum_time / nullif(autovacuum_count, 0)) AS ms_per_run
FROM pg_stat_user_tables
ORDER BY total_autovacuum_time DESC
LIMIT 20;

-- 3. Vacuum in corso e quanto dormono (PG18, track_cost_delay_timing = on)
SELECT pid, relid::regclass, phase, heap_blks_scanned, heap_blks_total, delay_time
FROM pg_stat_progress_vacuum;
```

## Riferimenti

- [Documentazione PostgreSQL 18 — Automatic Vacuuming](https://www.postgresql.org/docs/18/runtime-config-vacuum.html)
- [Documentazione PostgreSQL 18 — Routine Vacuuming](https://www.postgresql.org/docs/18/routine-vacuuming.html)
