-- Riporta il lab allo stato iniziale (senza ricreare il container)
--   docker compose exec pg psql -U postgres -d lab -f /scenari/99_reset.sql
SELECT pg_terminate_backend(pid) FROM pg_stat_activity
 WHERE datname = 'lab' AND pid <> pg_backend_pid() AND backend_type = 'client backend';
DO $$ DECLARE g text; BEGIN
  FOR g IN SELECT gid FROM pg_prepared_xacts LOOP EXECUTE format('ROLLBACK PREPARED %L', g); END LOOP;
END $$;
ALTER TABLE ordini RESET (autovacuum_vacuum_cost_limit, autovacuum_vacuum_cost_delay, autovacuum_vacuum_max_threshold);
ALTER TABLE ordini SET (autovacuum_vacuum_scale_factor = 0.05, autovacuum_vacuum_threshold = 1000);
VACUUM ordini;
SELECT * FROM v_salute;
SELECT * FROM v_sospetti;
