-- SCENARIO 5 - La tabella troppo grande per la formula classica
-- Soglia classica = autovacuum_vacuum_threshold + scale_factor * reltuples
-- Con i default (50 + 0.2) una tabella da 1 miliardo di righe aspetta 200 MILIONI di tuple morte.
-- PG18 introduce autovacuum_vacuum_max_threshold: un tetto massimo (default 100.000.000).
--
--   docker compose exec pg psql -U postgres -d lab -f /scenari/05_tabella_gigante.sql

\echo '>>> Torno ai default "da manuale" sulla tabella'
ALTER TABLE ordini RESET (autovacuum_vacuum_scale_factor, autovacuum_vacuum_threshold,
                         autovacuum_vacuum_cost_limit, autovacuum_vacuum_cost_delay);
SHOW autovacuum_vacuum_max_threshold;

\echo '>>> Soglia effettiva calcolata (stessa logica del launcher)'
SELECT s.relname, c.reltuples::bigint,
       least(current_setting('autovacuum_vacuum_threshold')::int
             + current_setting('autovacuum_vacuum_scale_factor')::float * c.reltuples,
             current_setting('autovacuum_vacuum_max_threshold')::bigint)::bigint AS soglia_pg18
FROM pg_class c JOIN pg_stat_user_tables s ON s.relid = c.oid
WHERE s.relname = 'ordini';

\echo '>>> Con 1M righe servono ~200k tuple morte: ne genero ~95k -> nessun autovacuum'
CALL sporca();
-- riconnessione: forza il flush delle statistiche (altrimenti autovacuum non vede le tuple morte)
\c
SELECT pg_sleep(12);
SELECT * FROM v_salute;

\echo '>>> Simulo una "tabella gigante" abbassando il tetto PG18 solo su questa tabella'
ALTER TABLE ordini SET (autovacuum_vacuum_max_threshold = 50000);
SELECT pg_sleep(12);
SELECT * FROM v_salute;
\echo '>>> Ora autovacuum parte: il tetto ha vinto sulla percentuale.'
\echo '>>> Il modo per "romperlo": autovacuum_vacuum_max_threshold = -1 -> torni al comportamento pre-18.'
