-- SCENARIO 1 - La transazione dimenticata ("idle in transaction")
--
-- TERMINALE A (la "vittima": un report o un client che non fa COMMIT):
--   docker compose exec pg psql -U postgres -d lab
--   lab=# BEGIN ISOLATION LEVEL REPEATABLE READ;
--   lab=# SELECT count(*) FROM ordini;     -- prende lo snapshot e... resta lì
--   (non chiudere, non fare COMMIT)
--
-- TERMINALE B: esegui questo file
--   docker compose exec pg psql -U postgres -d lab -f /scenari/01_transazione_appesa.sql
    
\echo '>>> Chi trattiene l orizzonte xmin?'
SELECT * FROM v_sospetti;

\echo '>>> Genero tuple morte e aspetto autovacuum'
CALL sporca();
-- riconnessione: forza il flush delle statistiche (altrimenti autovacuum non vede le tuple morte)
\c
SELECT pg_sleep(15);
SELECT * FROM v_salute;

\echo '>>> autovacuum_count sale, ma n_dead_tup NON scende: lavora a vuoto.'
\echo '>>> Nei log (docker compose logs pg | grep -A3 "automatic vacuum") cerca:'
\echo '>>>   tuples: 0 removed, ... N are dead but not yet removable'
\echo '>>>   removable cutoff: ..., which was X XIDs old when operation ended'

\echo '>>> FIX: chiudi la sessione in A (COMMIT/ROLLBACK) oppure:'
\echo '>>>   SELECT pg_terminate_backend(pid) FROM pg_stat_activity WHERE state = ''idle in transaction'';'
\echo '>>> PREVENZIONE: ALTER SYSTEM SET idle_in_transaction_session_timeout = ''5min''; SELECT pg_reload_conf();'
