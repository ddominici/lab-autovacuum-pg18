-- SCENARIO 0 - Baseline: autovacuum che funziona
-- Esegui:  docker compose exec pg psql -U postgres -d lab -f /scenari/00_baseline.sql

\echo '>>> Genero ~95.000 tuple morte'
CALL sporca();
-- riconnessione: forza il flush delle statistiche (altrimenti autovacuum non vede le tuple morte)
\c
SELECT * FROM v_salute;

\echo '>>> Aspetto 15 secondi: autovacuum dovrebbe passare (naptime = 5s)'
SELECT pg_sleep(15);
SELECT * FROM v_salute;
\echo '>>> Atteso: n_dead_tup vicino a 0, autovacuum_count aumentato, total_autovacuum_ms > 0'
