-- SCENARIO 3 - Il lock che fa saltare il turno all'autovacuum
-- Autovacuum chiede SHARE UPDATE EXCLUSIVE in modo "gentile": se non lo ottiene, salta la tabella.
--
-- TERMINALE A:
--   docker compose exec pg psql -U postgres -d lab
--   lab=# BEGIN;
--   lab=# LOCK TABLE ordini IN SHARE UPDATE EXCLUSIVE MODE;
--   (stesso lock preso da un CREATE INDEX CONCURRENTLY lungo, un ANALYZE manuale, un ALTER TABLE ... SET STATISTICS)
--
-- TERMINALE B:
--   docker compose exec pg psql -U postgres -d lab -f /scenari/03_lock_conflict.sql

CALL sporca();
-- riconnessione: forza il flush delle statistiche (altrimenti autovacuum non vede le tuple morte)
\c
SELECT pg_sleep(15);
SELECT * FROM v_salute;
\echo '>>> autovacuum_count NON sale. Nei log troverai ripetuto:'
\echo '>>>   skipping vacuum of "ordini" --- lock not available'
\echo '>>> (visibile solo con log_autovacuum_min_duration >= 0: senza, è un fallimento silenzioso)'

SELECT l.pid, a.state, l.mode, l.granted, now() - a.xact_start AS durata
FROM pg_locks l JOIN pg_stat_activity a USING (pid)
WHERE l.relation = 'ordini'::regclass;
