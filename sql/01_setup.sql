-- Eseguito automaticamente al primo avvio del container (database "lab")

-- Tabella "vittima": 1 milione di righe
CREATE TABLE ordini (
    id          bigint PRIMARY KEY,
    cliente_id  int         NOT NULL,
    stato       text        NOT NULL,
    importo     numeric(10,2) NOT NULL,
    aggiornato  timestamptz NOT NULL DEFAULT now()
);

INSERT INTO ordini (id, cliente_id, stato, importo)
SELECT g, (random()*10000)::int, 'NUOVO', round((random()*1000)::numeric, 2)
FROM generate_series(1, 1000000) g;

-- Soglie basse SOLO su questa tabella, per vedere l'autovacuum partire in fretta:
-- si attiva dopo 50.000 tuple morte (5% di 1M)
ALTER TABLE ordini SET (
    autovacuum_vacuum_scale_factor = 0.05,
    autovacuum_vacuum_threshold    = 1000
);

VACUUM (ANALYZE) ordini;

-- Vista di salute: tuple morte + statistiche PG18 sul tempo speso da (auto)vacuum
CREATE VIEW v_salute AS
SELECT relname,
       n_live_tup,
       n_dead_tup,
       last_autovacuum,
       autovacuum_count,
       round(total_autovacuum_time::numeric, 0) AS total_autovacuum_ms,   -- novità PG18
       pg_size_pretty(pg_table_size(relid))     AS dimensione
FROM pg_stat_user_tables
WHERE relname = 'ordini';

-- Chi sta trattenendo l'orizzonte xmin? (i soliti sospetti)
CREATE VIEW v_sospetti AS
SELECT 'sessione' AS tipo,
       format('pid %s - %s', pid, state) AS chi,
       greatest(age(backend_xid), age(backend_xmin)) AS eta_xmin,
       now() - xact_start AS durata
FROM pg_stat_activity
WHERE coalesce(backend_xid, backend_xmin) IS NOT NULL
  AND pid <> pg_backend_pid()
  AND backend_type = 'client backend'
UNION ALL
SELECT 'prepared xact', gid, age(transaction), now() - prepared
FROM pg_prepared_xacts
UNION ALL
SELECT 'replication slot', slot_name,
       greatest(age(xmin), age(catalog_xmin)), NULL
FROM pg_replication_slots
WHERE xmin IS NOT NULL OR catalog_xmin IS NOT NULL
ORDER BY eta_xmin DESC NULLS LAST;

-- Generatore di tuple morte: aggiorna 100.000 righe a caso
CREATE PROCEDURE sporca(n int DEFAULT 100000)
LANGUAGE sql AS $$
    UPDATE ordini
       SET stato = CASE stato WHEN 'NUOVO' THEN 'SPEDITO' ELSE 'NUOVO' END,
           aggiornato = now()
     WHERE id IN (SELECT (random()*999999)::bigint + 1 FROM generate_series(1, n));
$$;
