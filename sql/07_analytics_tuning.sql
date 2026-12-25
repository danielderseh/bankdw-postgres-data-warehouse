-- 07_analytics_tuning.sql : three business queries, then one index tuning test
\set ON_ERROR_STOP on
\timing on

\echo === Data range ===
SELECT min(date_key) AS first_date_key, max(date_key) AS last_date_key,
       count(DISTINCT branch_key) AS branches_used, count(DISTINCT channel) AS channels
FROM dw.fact_transaction;

\echo === Query 1: monthly volume by region and channel (latest 12 groups) ===
WITH m AS (
    SELECT d.year, d.month, b.region, f.channel, count(*) AS txns, sum(f.amount) AS total_amount
    FROM dw.fact_transaction f
    JOIN dw.dim_date d ON d.date_key = f.date_key
    JOIN dw.dim_branch b ON b.branch_key = f.branch_key
    GROUP BY d.year, d.month, b.region, f.channel
)
SELECT *, count(*) OVER () AS groups_total
FROM m ORDER BY year DESC, month DESC, region, channel LIMIT 12;

\echo === Query 2: top 10 branches by total amount ===
SELECT b.branch_name, b.region, count(*) AS txns, sum(f.amount) AS total_amount
FROM dw.fact_transaction f
JOIN dw.dim_branch b ON b.branch_key = f.branch_key
GROUP BY b.branch_key, b.branch_name, b.region
ORDER BY total_amount DESC LIMIT 10;

\echo === Query 3a: how many facts use old and new customer versions ===
SELECT count(*) AS total_facts,
       count(*) FILTER (WHERE NOT dc.is_current) AS facts_on_closed_versions,
       count(*) FILTER (WHERE dc.is_current AND dc.valid_from > DATE '1900-01-01') AS facts_on_new_versions,
       count(*) FILTER (WHERE dc.segment <> cur.segment) AS facts_where_segment_differs_from_today
FROM dw.fact_transaction f
JOIN dw.dim_customer dc ON dc.customer_key = f.customer_key
JOIN dw.dim_customer cur ON cur.customer_id = dc.customer_id AND cur.is_current;

\echo === Query 3b: customer segment at transaction date versus segment today ===
SELECT dc.segment AS segment_at_txn_date, cur.segment AS segment_today,
       count(*) AS txns, sum(f.amount) AS total_amount
FROM dw.fact_transaction f
JOIN dw.dim_customer dc ON dc.customer_key = f.customer_key
JOIN dw.dim_customer cur ON cur.customer_id = dc.customer_id AND cur.is_current
GROUP BY dc.segment, cur.segment
ORDER BY txns DESC;

\echo ============================================================
\echo TUNING TEST: one branch, one half year, count and total amount
\echo ============================================================
DROP INDEX IF EXISTS dw.fact_branch_date_ix;
VACUUM (ANALYZE) dw.fact_transaction;

\echo === Index list BEFORE (only the primary key and the unique constraint should exist) ===
SELECT indexname FROM pg_indexes WHERE schemaname = 'dw' AND tablename = 'fact_transaction';

\echo === Warm-up run and save result BEFORE ===
SELECT count(*) AS n, COALESCE(sum(amount), 0) AS s
FROM dw.fact_transaction WHERE branch_key = 7 AND date_key BETWEEN 20260101 AND 20260630 \gset before_

\echo === Plan BEFORE the index ===
EXPLAIN (ANALYZE, BUFFERS)
SELECT count(*), COALESCE(sum(amount), 0)
FROM dw.fact_transaction WHERE branch_key = 7 AND date_key BETWEEN 20260101 AND 20260630;

\echo === Create the covering index ===
CREATE INDEX fact_branch_date_ix ON dw.fact_transaction (branch_key, date_key) INCLUDE (amount);
VACUUM (ANALYZE) dw.fact_transaction;
SELECT pg_size_pretty(pg_relation_size('dw.fact_branch_date_ix')) AS index_size,
       pg_size_pretty(pg_relation_size('dw.fact_transaction')) AS table_size;

\echo === Save result AFTER ===
SELECT count(*) AS n, COALESCE(sum(amount), 0) AS s
FROM dw.fact_transaction WHERE branch_key = 7 AND date_key BETWEEN 20260101 AND 20260630 \gset after_

\echo === Plan AFTER the index ===
EXPLAIN (ANALYZE, BUFFERS)
SELECT count(*), COALESCE(sum(amount), 0)
FROM dw.fact_transaction WHERE branch_key = 7 AND date_key BETWEEN 20260101 AND 20260630;

\echo === Identical result check ===
SELECT (:before_n = :after_n AND :before_s = :after_s) AS identical_result,
       :before_n AS rows_counted, :before_s AS total_amount;