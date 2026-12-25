-- 06_run_day2.sql : incremental load of day 2, SCD2 proof, reconciliation, then re-run test
\set ON_ERROR_STOP on
\timing on

\echo === Land day 2 in staging ===
\i sql/05_staging_day2.sql

\echo === Load day 2 dimensions and facts ===
SELECT dw.load_dimensions('day2');
SELECT dw.load_facts('day2');
ANALYZE dw.fact_transaction;

\echo === ETL log ===
SELECT id, batch, step, rows_in, rows_out, rows_rejected,
       round(extract(epoch FROM finished_at - started_at)::numeric, 1) AS seconds
FROM dw.etl_log ORDER BY id;

\echo === Day 2 corrections ===
SELECT table_name, rule, rows_affected FROM dq.corrections WHERE batch = 'day2' ORDER BY id;

\echo === Day 2 rejected rows by reason ===
SELECT table_name, reason, count(*) AS rejected
FROM dq.rejected_rows WHERE batch = 'day2' GROUP BY 1, 2 ORDER BY 1, 2;

\echo === dim_customer after day 2 (expect 52500 rows, 2000 closed, 50500 current) ===
SELECT count(*) AS total_rows, count(*) FILTER (WHERE NOT is_current) AS closed_versions,
       count(*) FILTER (WHERE is_current) AS current_versions,
       count(DISTINCT customer_id) AS distinct_customers
FROM dw.dim_customer;

\echo === SCD2 example: one customer with two history rows ===
SELECT customer_id AS scd_id FROM dw.dim_customer
GROUP BY customer_id HAVING count(*) > 1 ORDER BY customer_id LIMIT 1 \gset
SELECT customer_key, customer_id, segment, city, valid_from, valid_to, is_current
FROM dw.dim_customer WHERE customer_id = :scd_id ORDER BY valid_from;

\echo === Same customer: which version do the facts point to ===
SELECT f.batch, dc.customer_key, dc.segment, dc.city, dc.valid_from, dc.valid_to, count(*) AS facts
FROM dw.fact_transaction f JOIN dw.dim_customer dc ON dc.customer_key = f.customer_key
WHERE dc.customer_id = :scd_id
GROUP BY f.batch, dc.customer_key, dc.segment, dc.city, dc.valid_from, dc.valid_to
ORDER BY dc.valid_from, f.batch;

\echo === Check 1 (day2): staging rows = fact rows + rejected rows ===
SELECT (SELECT count(*) FROM stg.transactions WHERE batch = 'day2') AS staging_rows,
       (SELECT count(*) FROM dw.fact_transaction WHERE batch = 'day2') AS fact_rows,
       (SELECT count(*) FROM dq.rejected_rows WHERE batch = 'day2' AND table_name = 'transactions') AS rejected_rows,
       (SELECT count(*) FROM stg.transactions WHERE batch = 'day2')
       - (SELECT count(*) FROM dw.fact_transaction WHERE batch = 'day2')
       - (SELECT count(*) FROM dq.rejected_rows WHERE batch = 'day2' AND table_name = 'transactions') AS difference_should_be_0;

\echo === Check 2 (all facts): wrong customer or wrong version (should be 0) ===
SELECT count(*) AS wrong_customer_version
FROM dw.fact_transaction f
JOIN dw.dim_customer dc ON dc.customer_key = f.customer_key
JOIN dw.dim_account da ON da.account_key = f.account_key
WHERE dc.customer_id <> da.customer_id
   OR f.txn_ts::date NOT BETWEEN dc.valid_from AND dc.valid_to;

\echo === Check 3 (day2): control total of amounts ===
SELECT (SELECT sum(NULLIF(btrim(amount), '')::numeric) FROM stg.transactions WHERE batch = 'day2') AS staging_total,
       (SELECT sum(amount) FROM dw.fact_transaction WHERE batch = 'day2') AS fact_total,
       (SELECT sum((raw ->> 'amount')::numeric) FROM dq.rejected_rows WHERE batch = 'day2' AND table_name = 'transactions') AS rejected_total,
       (SELECT sum(NULLIF(btrim(amount), '')::numeric) FROM stg.transactions WHERE batch = 'day2')
       - (SELECT sum(amount) FROM dw.fact_transaction WHERE batch = 'day2')
       - (SELECT sum((raw ->> 'amount')::numeric) FROM dq.rejected_rows WHERE batch = 'day2' AND table_name = 'transactions') AS difference_should_be_0;

\echo === Row counts BEFORE the re-run ===
SELECT (SELECT count(*) FROM dw.dim_customer) AS dim_customer, (SELECT count(*) FROM dw.dim_account) AS dim_account,
       (SELECT count(*) FROM dw.fact_transaction) AS fact_transaction,
       (SELECT count(*) FROM dq.rejected_rows) AS rejected_rows, (SELECT count(*) FROM dw.etl_log) AS etl_log_rows;

\echo === Re-run all four loads (each should print: already loaded, skipped) ===
SELECT dw.load_dimensions('day1');
SELECT dw.load_facts('day1');
SELECT dw.load_dimensions('day2');
SELECT dw.load_facts('day2');

\echo === Row counts AFTER the re-run (must be identical) ===
SELECT (SELECT count(*) FROM dw.dim_customer) AS dim_customer, (SELECT count(*) FROM dw.dim_account) AS dim_account,
       (SELECT count(*) FROM dw.fact_transaction) AS fact_transaction,
       (SELECT count(*) FROM dq.rejected_rows) AS rejected_rows, (SELECT count(*) FROM dw.etl_log) AS etl_log_rows;

\echo === Batch register ===
SELECT batch, layer, loaded_at FROM dw.etl_batches ORDER BY loaded_at;