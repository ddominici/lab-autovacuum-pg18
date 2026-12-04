-- SCENARIO 4 - Il freno a mano tirato (cost-based throttling)
-- Autovacuum parte, ma va così piano che non finisce mai.
-- PG18: con track_cost_delay_timing=on vediamo QUANTO tempo passa a dormire.
--
--   docker compose exec pg psql -U postgres -d lab -f /scenari/04_freno_a_mano.sql

\echo '>>> Strozzo autovacuum SOLO su questa tabella'
ALTER TABLE ordini SET (autovacuum_vacuum_cost_limit = 10, autovacuum_vacuum_cost_delay = 100);

CALL sporca();
-- riconnessione: forza il flush delle statistiche (altrimenti autovacuum non vede le tuple morte)
\c
SELECT pg_sleep(15);

\echo '>>> Autovacuum è in corso... ma guarda delay_time (novità PG18, in ms)'
SELECT pid, relid::regclass AS tabella, phase,
       heap_blks_scanned, heap_blks_total,
       round(100.0 * heap_blks_scanned / nullif(heap_blks_total,0), 1) AS perc,
       delay_time
FROM pg_stat_progress_vacuum;

SELECT pg_sleep(10);
SELECT pid, phase, heap_blks_scanned, heap_blks_total, delay_time FROM pg_stat_progress_vacuum;
\echo '>>> delay_time cresce quasi quanto il tempo trascorso: il worker passa la vita a dormire.'

\echo '>>> FIX: rimuovo il freno. Attenzione a cosa succede al worker in corso...'
ALTER TABLE ordini RESET (autovacuum_vacuum_cost_limit, autovacuum_vacuum_cost_delay);
SELECT pg_sleep(10);
SELECT * FROM v_salute;
\echo '>>> Nei log: ERROR: canceling autovacuum task'
\echo '>>> ALTER TABLE chiede un lock in conflitto -> PostgreSQL CANCELLA l autovacuum (lavoro perso).'
\echo '>>> Al giro successivo riparte senza freno e finisce in pochi secondi.'
\echo '>>> Morale: DDL frequenti (anche "innocui") possono impedire all autovacuum di finire MAI.'
