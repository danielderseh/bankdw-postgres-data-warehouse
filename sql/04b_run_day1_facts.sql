-- 04b_run_day1_facts.sql : load day 1 facts, then prove the numbers add up
\set ON_ERROR_STOP on
\timing on

SELECT dw.load_facts('day1');
ANALYZE dw.fact_transaction;

\echo === ETL log ===
SELECT id, batch, step, rows_in, rows_out, rows_rejected,
       round(extract(epoch FROM finished_at - started_at)::numeric, 1) AS seconds
FROM dw.etl_log ORDER BY id;

\echo === Rejected transactions by reason (day1) ===
SELECT reason, count(*) AS rejected
FROM dq.rejected_rows WHERE batch = 'day1' AND table_name = 'transactions'
GROUP BY reason ORDER BY reason;

\echo === Check 1: staging rows = fact rows + rejected rows ===
SELECT (SELECT count(*) FROM stg.transactions WHERE batch = 'day1') AS staging_rows,
       (SELECT count(*) FROM dw.fact_transaction WHERE batch = 'day1') AS fact_rows,
       (SELECT count(*) FROM dq.rejected_rows WHERE batch = 'day1' AND table_name = 'transactions') AS rejected_rows,
       (SELECT count(*) FROM stg.transactions WHERE batch = 'day1')
       - (SELECT count(*) FROM dw.fact_transaction WHERE batch = 'day1')
       - (SELECT count(*) FROM dq.rejected_rows WHERE batch = 'day1' AND table_name = 'transactions') AS difference_should_be_0;

\echo === Check 2: facts pointing to a wrong customer or wrong customer version (should be 0) ===
SELECT count(*) AS wrong_customer_version
FROM dw.fact_transaction f
JOIN dw.dim_customer dc ON dc.customer_key = f.customer_key
JOIN dw.dim_account da ON da.account_key = f.account_key
WHERE dc.customer_id <> da.customer_id
   OR f.txn_ts::date NOT BETWEEN dc.valid_from AND dc.valid_to;

\echo === Check 3: control total of amounts (staging = facts + rejected) ===
SELECT (SELECT sum(NULLIF(btrim(amount), '')::numeric) FROM stg.transactions WHERE batch = 'day1') AS staging_total,
       (SELECT sum(amount) FROM dw.fact_transaction WHERE batch = 'day1') AS fact_total,
       (SELECT sum((raw ->> 'amount')::numeric) FROM dq.rejected_rows WHERE batch = 'day1' AND table_name = 'transactions') AS rejected_total,
       (SELECT sum(NULLIF(btrim(amount), '')::numeric) FROM stg.transactions WHERE batch = 'day1')
       - (SELECT sum(amount) FROM dw.fact_transaction WHERE batch = 'day1')
       - (SELECT sum((raw ->> 'amount')::numeric) FROM dq.rejected_rows WHERE batch = 'day1' AND table_name = 'transactions') AS difference_should_be_0;

\echo === Fact table size ===
SELECT count(*) AS fact_rows, pg_size_pretty(pg_total_relation_size('dw.fact_transaction')) AS total_size
FROM dw.fact_transaction;