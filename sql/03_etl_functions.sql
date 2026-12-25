-- 03_etl_functions.sql : the ETL as two PL/pgSQL functions
--   dw.load_dimensions(batch) : branches, customers (SCD2), accounts
--   dw.load_facts(batch)      : transactions
-- Both can be run again for the same batch without creating duplicates.
\set ON_ERROR_STOP on

CREATE OR REPLACE FUNCTION dw.load_dimensions(p_batch text) RETURNS void
LANGUAGE plpgsql AS $fn$
DECLARE
    v_t0 timestamptz;
    v_in bigint; v_rej bigint; v_n bigint;
    v_changed bigint; v_new bigint; v_upd bigint; v_out bigint;
BEGIN
    IF EXISTS (SELECT 1 FROM dw.etl_batches WHERE batch = p_batch AND layer = 'dimensions') THEN
        RAISE NOTICE 'Batch % dimensions already loaded, skipped', p_batch;
        RETURN;
    END IF;
    DELETE FROM dq.rejected_rows WHERE batch = p_batch AND table_name IN ('customers', 'accounts');
    DELETE FROM dq.corrections   WHERE batch = p_batch AND table_name IN ('customers', 'accounts');

    -- ===== branches (type 1: overwrite) =====
    v_t0 := clock_timestamp();
    INSERT INTO dw.dim_branch (branch_id, branch_name, region, city)
    SELECT branch_id::int, btrim(branch_name), btrim(region), btrim(city)
    FROM stg.branches WHERE batch = p_batch
    ON CONFLICT (branch_id) DO UPDATE
        SET branch_name = EXCLUDED.branch_name, region = EXCLUDED.region, city = EXCLUDED.city;
    GET DIAGNOSTICS v_n = ROW_COUNT;
    INSERT INTO dw.etl_log (batch, step, rows_in, rows_out, rows_rejected, started_at, finished_at)
    VALUES (p_batch, 'dim_branch', v_n, v_n, 0, v_t0, clock_timestamp());

    -- ===== customers (type 2 on segment and city) =====
    v_t0 := clock_timestamp();
    DROP TABLE IF EXISTS tmp_cust_all;
    CREATE TEMP TABLE tmp_cust_all AS
    SELECT s.customer_id::int AS customer_id, s.full_name, s.segment, s.city, s.birth_date, s.opened_date, s.email,
           row_number() OVER (PARTITION BY s.customer_id ORDER BY s.ctid) AS rn
    FROM stg.customers s WHERE s.batch = p_batch;
    SELECT count(*) INTO v_in FROM tmp_cust_all;

    INSERT INTO dq.rejected_rows (batch, table_name, reason, business_key, raw)
    SELECT p_batch, 'customers', 'duplicate_customer_id', customer_id::text,
           jsonb_build_object('customer_id', customer_id, 'full_name', full_name, 'segment', segment, 'city', city)
    FROM tmp_cust_all WHERE rn > 1;
    GET DIAGNOSTICS v_rej = ROW_COUNT;

    DROP TABLE IF EXISTS tmp_cust;
    CREATE TEMP TABLE tmp_cust AS
    SELECT customer_id, full_name, segment, city,
           CASE WHEN birth_raw < DATE '1900-01-01' OR birth_raw > (SELECT as_of_date FROM dw.etl_params)
                THEN NULL ELSE birth_raw END AS birth_date,
           opened_date, email, seg_fixed,
           COALESCE(birth_raw < DATE '1900-01-01' OR birth_raw > (SELECT as_of_date FROM dw.etl_params), false) AS bad_birth
    FROM (SELECT customer_id, btrim(full_name) AS full_name, upper(btrim(segment)) AS segment, btrim(city) AS city,
                 NULLIF(btrim(birth_date), '')::date AS birth_raw,
                 NULLIF(btrim(opened_date), '')::date AS opened_date,
                 NULLIF(btrim(email), '') AS email,
                 (segment <> upper(btrim(segment))) AS seg_fixed
          FROM tmp_cust_all WHERE rn = 1) x;

    INSERT INTO dq.corrections (batch, table_name, rule, rows_affected)
    SELECT p_batch, 'customers', 'segment_normalised_upper_trim', count(*) FILTER (WHERE seg_fixed) FROM tmp_cust
    UNION ALL
    SELECT p_batch, 'customers', 'impossible_birth_date_set_null', count(*) FILTER (WHERE bad_birth) FROM tmp_cust
    UNION ALL
    SELECT p_batch, 'customers', 'missing_email_left_null', count(*) FILTER (WHERE email IS NULL) FROM tmp_cust;

    DROP TABLE IF EXISTS tmp_changed;
    CREATE TEMP TABLE tmp_changed AS
    SELECT d.customer_key, d.customer_id
    FROM dw.dim_customer d JOIN tmp_cust t ON t.customer_id = d.customer_id
    WHERE d.is_current AND (d.segment IS DISTINCT FROM t.segment OR d.city IS DISTINCT FROM t.city);

    UPDATE dw.dim_customer d
       SET valid_to = (SELECT as_of_date FROM dw.etl_params) - 1, is_current = false
      FROM tmp_changed c WHERE d.customer_key = c.customer_key;
    GET DIAGNOSTICS v_changed = ROW_COUNT;

    INSERT INTO dw.dim_customer (customer_id, full_name, segment, city, birth_date, opened_date, email, valid_from)
    SELECT t.customer_id, t.full_name, t.segment, t.city, t.birth_date, t.opened_date, t.email,
           (SELECT as_of_date FROM dw.etl_params)
    FROM tmp_cust t JOIN tmp_changed c ON c.customer_id = t.customer_id;

    INSERT INTO dw.dim_customer (customer_id, full_name, segment, city, birth_date, opened_date, email, valid_from)
    SELECT t.customer_id, t.full_name, t.segment, t.city, t.birth_date, t.opened_date, t.email, DATE '1900-01-01'
    FROM tmp_cust t
    WHERE NOT EXISTS (SELECT 1 FROM dw.dim_customer d WHERE d.customer_id = t.customer_id);
    GET DIAGNOSTICS v_new = ROW_COUNT;

    UPDATE dw.dim_customer d
       SET full_name = t.full_name, birth_date = t.birth_date, opened_date = t.opened_date, email = t.email
      FROM tmp_cust t
     WHERE d.customer_id = t.customer_id AND d.is_current
       AND (d.full_name IS DISTINCT FROM t.full_name OR d.birth_date IS DISTINCT FROM t.birth_date
            OR d.opened_date IS DISTINCT FROM t.opened_date OR d.email IS DISTINCT FROM t.email);
    GET DIAGNOSTICS v_upd = ROW_COUNT;

    INSERT INTO dq.corrections (batch, table_name, rule, rows_affected) VALUES
        (p_batch, 'customers', 'new_customers_inserted', v_new),
        (p_batch, 'customers', 'scd2_changed_customers_new_version', v_changed),
        (p_batch, 'customers', 'scd1_other_attributes_updated', v_upd);
    v_out := v_new + v_changed;
    INSERT INTO dw.etl_log (batch, step, rows_in, rows_out, rows_rejected, started_at, finished_at)
    VALUES (p_batch, 'dim_customer', v_in, v_out, v_rej, v_t0, clock_timestamp());

    -- ===== accounts (type 1) =====
    v_t0 := clock_timestamp();
    DROP TABLE IF EXISTS tmp_acc;
    CREATE TEMP TABLE tmp_acc AS
    SELECT a.*,
           CASE WHEN a.rn > 1 THEN 'duplicate_account_id'
                WHEN c.customer_id IS NULL THEN 'orphan_customer_id'
                WHEN b.branch_id IS NULL THEN 'unknown_branch_id' END AS reason
    FROM (SELECT account_id::int AS account_id, customer_id::int AS customer_id, branch_id::int AS branch_id,
                 upper(btrim(product)) AS product, upper(btrim(currency)) AS currency,
                 NULLIF(btrim(opened_date), '')::date AS opened_date, upper(btrim(status)) AS status,
                 (status <> upper(btrim(status))) AS status_fixed,
                 row_number() OVER (PARTITION BY account_id ORDER BY ctid) AS rn
          FROM stg.accounts WHERE batch = p_batch) a
    LEFT JOIN (SELECT DISTINCT customer_id FROM dw.dim_customer) c ON c.customer_id = a.customer_id
    LEFT JOIN dw.dim_branch b ON b.branch_id = a.branch_id;
    SELECT count(*) INTO v_in FROM tmp_acc;

    INSERT INTO dq.rejected_rows (batch, table_name, reason, business_key, raw)
    SELECT p_batch, 'accounts', reason, account_id::text,
           jsonb_build_object('account_id', account_id, 'customer_id', customer_id, 'branch_id', branch_id)
    FROM tmp_acc WHERE reason IS NOT NULL;
    GET DIAGNOSTICS v_rej = ROW_COUNT;

    INSERT INTO dw.dim_account (account_id, customer_id, branch_id, product, currency, opened_date, status)
    SELECT account_id, customer_id, branch_id, product, currency, opened_date, status
    FROM tmp_acc WHERE reason IS NULL
    ON CONFLICT (account_id) DO UPDATE
        SET customer_id = EXCLUDED.customer_id, branch_id = EXCLUDED.branch_id, product = EXCLUDED.product,
            currency = EXCLUDED.currency, opened_date = EXCLUDED.opened_date, status = EXCLUDED.status;
    GET DIAGNOSTICS v_out = ROW_COUNT;

    INSERT INTO dq.corrections (batch, table_name, rule, rows_affected)
    SELECT p_batch, 'accounts', 'status_normalised_upper_trim', count(*) FILTER (WHERE status_fixed AND rn = 1) FROM tmp_acc;
    INSERT INTO dw.etl_log (batch, step, rows_in, rows_out, rows_rejected, started_at, finished_at)
    VALUES (p_batch, 'dim_account', v_in, v_out, v_rej, v_t0, clock_timestamp());

    INSERT INTO dw.etl_batches (batch, layer) VALUES (p_batch, 'dimensions');
    DROP TABLE IF EXISTS tmp_cust_all, tmp_cust, tmp_changed, tmp_acc;
END
$fn$;

CREATE OR REPLACE FUNCTION dw.load_facts(p_batch text) RETURNS void
LANGUAGE plpgsql AS $fn$
DECLARE
    v_t0 timestamptz;
    v_in bigint; v_rej bigint; v_out bigint; v_skip bigint;
BEGIN
    IF EXISTS (SELECT 1 FROM dw.etl_batches WHERE batch = p_batch AND layer = 'facts') THEN
        RAISE NOTICE 'Batch % facts already loaded, skipped', p_batch;
        RETURN;
    END IF;
    v_t0 := clock_timestamp();
    DELETE FROM dq.rejected_rows WHERE batch = p_batch AND table_name = 'transactions';
    DELETE FROM dq.corrections   WHERE batch = p_batch AND table_name = 'transactions';

    DROP TABLE IF EXISTS tmp_t;
    CREATE TEMP TABLE tmp_t AS
    SELECT x.*,
           CASE WHEN x.rn > 1 THEN 'duplicate_txn_id'
                WHEN x.amount IS NULL THEN 'missing_amount'
                WHEN x.amount <= 0 THEN 'non_positive_amount'
                WHEN x.txn_ts::date > (SELECT as_of_date FROM dw.etl_params) THEN 'future_dated'
                WHEN sa.account_id IS NULL THEN 'orphan_account'
                WHEN da.account_id IS NULL THEN 'account_rejected'
           END AS reason
    FROM (SELECT s.txn_id::bigint AS txn_id, s.account_id::int AS account_id, s.txn_ts::timestamp AS txn_ts,
                 upper(btrim(s.txn_type)) AS txn_type, NULLIF(btrim(s.amount), '')::numeric(14,2) AS amount,
                 upper(btrim(s.channel)) AS channel, upper(btrim(s.status)) AS status,
                 row_number() OVER (PARTITION BY s.txn_id ORDER BY s.ctid) AS rn
          FROM stg.transactions s WHERE s.batch = p_batch) x
    LEFT JOIN (SELECT DISTINCT account_id::int AS account_id FROM stg.accounts) sa ON sa.account_id = x.account_id
    LEFT JOIN dw.dim_account da ON da.account_id = x.account_id;
    SELECT count(*) INTO v_in FROM tmp_t;

    INSERT INTO dq.rejected_rows (batch, table_name, reason, business_key, raw)
    SELECT p_batch, 'transactions', reason, txn_id::text,
           jsonb_build_object('txn_id', txn_id, 'account_id', account_id, 'txn_ts', txn_ts,
                              'txn_type', txn_type, 'amount', amount)
    FROM tmp_t WHERE reason IS NOT NULL;
    GET DIAGNOSTICS v_rej = ROW_COUNT;

    INSERT INTO dw.fact_transaction
           (txn_id, date_key, txn_ts, account_key, customer_key, branch_key, txn_type, channel, status, amount, currency, batch)
    SELECT t.txn_id, to_char(t.txn_ts, 'YYYYMMDD')::int, t.txn_ts, da.account_key, dc.customer_key, db.branch_key,
           t.txn_type, t.channel, t.status, t.amount, da.currency, p_batch
    FROM tmp_t t
    JOIN dw.dim_account da  ON da.account_id = t.account_id
    JOIN dw.dim_customer dc ON dc.customer_id = da.customer_id
                           AND t.txn_ts::date BETWEEN dc.valid_from AND dc.valid_to
    JOIN dw.dim_branch db   ON db.branch_id = da.branch_id
    WHERE t.reason IS NULL
      AND NOT EXISTS (SELECT 1 FROM dw.fact_transaction f WHERE f.txn_id = t.txn_id);
    GET DIAGNOSTICS v_out = ROW_COUNT;

    SELECT count(*) - v_out INTO v_skip FROM tmp_t WHERE reason IS NULL;
    INSERT INTO dq.corrections (batch, table_name, rule, rows_affected)
    VALUES (p_batch, 'transactions', 'already_loaded_skipped', v_skip);
    INSERT INTO dw.etl_log (batch, step, rows_in, rows_out, rows_rejected, started_at, finished_at)
    VALUES (p_batch, 'fact_transaction', v_in, v_out, v_rej, v_t0, clock_timestamp());

    INSERT INTO dw.etl_batches (batch, layer) VALUES (p_batch, 'facts');
    DROP TABLE IF EXISTS tmp_t;
END
$fn$;