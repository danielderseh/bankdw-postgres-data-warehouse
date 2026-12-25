-- 04_run_day1_dims.sql : build the model, install the ETL, load day 1 dimensions, show results
\set ON_ERROR_STOP on
\i sql/02_dw_model.sql
\i sql/03_etl_functions.sql
SELECT dw.load_dimensions('day1');
SELECT id, batch, step, rows_in, rows_out, rows_rejected FROM dw.etl_log ORDER BY id;
SELECT table_name, rule, rows_affected FROM dq.corrections WHERE batch = 'day1' ORDER BY id;
SELECT table_name, reason, count(*) AS rejected FROM dq.rejected_rows WHERE batch = 'day1' GROUP BY 1, 2 ORDER BY 1, 2;
SELECT 'dim_customer' AS tbl, count(*) AS rows FROM dw.dim_customer
UNION ALL SELECT 'dim_account', count(*) FROM dw.dim_account
UNION ALL SELECT 'dim_branch', count(*) FROM dw.dim_branch;