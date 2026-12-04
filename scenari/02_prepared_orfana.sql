-- SCENARIO 2 - La prepared transaction orfana (two-phase commit)
-- Sopravvive alla chiusura della sessione E al riavvio del server.
--
--   docker compose exec pg psql -U postgres -d lab -f /scenari/02_prepared_orfana.sql

\echo '>>> Creo una prepared transaction e la abbandono'
BEGIN;
UPDATE ordini SET importo = importo WHERE id = 1;   -- assegna un XID
PREPARE TRANSACTION 'pagamento_mai_confermato';

\echo '>>> La sessione può anche chiudersi: la transazione resta lì'
SELECT * FROM v_sospetti;

CALL sporca();
-- riconnessione: forza il flush delle statistiche (altrimenti autovacuum non vede le tuple morte)
\c
SELECT pg_sleep(15);
SELECT * FROM v_salute;
\echo '>>> Di nuovo: autovacuum gira, ma le tuple morte restano.'
\echo '>>> Prova anche: docker compose restart pg  -> dopo il riavvio è ancora in pg_prepared_xacts!'
\echo ''
\echo '>>> FIX:  ROLLBACK PREPARED ''pagamento_mai_confermato'';'
\echo '>>> PREVENZIONE: max_prepared_transactions = 0 se non usi 2PC (è il default), '
\echo '>>> e un alert su pg_prepared_xacts con prepared < now() - interval ''5 min''.'
