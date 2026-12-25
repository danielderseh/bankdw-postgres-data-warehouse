-- 02_dw_model.sql : warehouse model (star schema), data quality tables and ETL log
\set ON_ERROR_STOP on
\timing on

DROP SCHEMA IF EXISTS dw CASCADE;
DROP SCHEMA IF EXISTS dq CASCADE;
CREATE SCHEMA dw;
CREATE SCHEMA dq;

-- Fixed "as of" date of the load, so the ETL gives the same result on any day.
CREATE TABLE dw.etl_params (as_of_date date NOT NULL);
INSERT INTO dw.etl_params VALUES (DATE '2026-10-27');

-- ---------- dimensions ----------
CREATE TABLE dw.dim_date (
    date_key     int PRIMARY KEY,           -- 20261027
    full_date    date NOT NULL UNIQUE,
    year         int NOT NULL,
    quarter      int NOT NULL,
    month        int NOT NULL,
    month_name   text NOT NULL,
    day          int NOT NULL,
    day_of_week  int NOT NULL,              -- 1 = Monday
    day_name     text NOT NULL,
    is_weekend   boolean NOT NULL
);
INSERT INTO dw.dim_date
SELECT to_char(d, 'YYYYMMDD')::int, d, extract(year FROM d)::int, extract(quarter FROM d)::int,
       extract(month FROM d)::int, trim(to_char(d, 'Month')), extract(day FROM d)::int,
       extract(isodow FROM d)::int, trim(to_char(d, 'Day')), extract(isodow FROM d) IN (6, 7)
FROM (SELECT DATE '2025-01-01' + g AS d FROM generate_series(0, 729) AS g) x;

CREATE TABLE dw.dim_branch (
    branch_key   serial PRIMARY KEY,
    branch_id    int NOT NULL UNIQUE,
    branch_name  text NOT NULL,
    region       text,
    city         text
);

-- Customer: slowly changing dimension type 2 (history kept for segment and city)
CREATE TABLE dw.dim_customer (
    customer_key bigserial PRIMARY KEY,
    customer_id  int NOT NULL,
    full_name    text,
    segment      text,
    city         text,
    birth_date   date,
    opened_date  date,
    email        text,
    valid_from   date NOT NULL,
    valid_to     date NOT NULL DEFAULT DATE '9999-12-31',
    is_current   boolean NOT NULL DEFAULT true
);
CREATE UNIQUE INDEX dim_customer_one_current_ux ON dw.dim_customer (customer_id) WHERE is_current;
CREATE INDEX dim_customer_lookup_ix ON dw.dim_customer (customer_id, valid_from, valid_to);

CREATE TABLE dw.dim_account (
    account_key  bigserial PRIMARY KEY,
    account_id   int NOT NULL UNIQUE,
    customer_id  int NOT NULL,
    branch_id    int NOT NULL,
    product      text,
    currency     text,
    opened_date  date,
    status       text
);

-- ---------- fact ----------
CREATE TABLE dw.fact_transaction (
    txn_id       bigint PRIMARY KEY,
    date_key     int    NOT NULL REFERENCES dw.dim_date (date_key),
    txn_ts       timestamp NOT NULL,
    account_key  bigint NOT NULL REFERENCES dw.dim_account (account_key),
    customer_key bigint NOT NULL REFERENCES dw.dim_customer (customer_key),
    branch_key   int    NOT NULL REFERENCES dw.dim_branch (branch_key),
    txn_type     text   NOT NULL,
    channel      text,
    status       text,
    amount       numeric(14,2) NOT NULL CHECK (amount > 0),
    currency     text,
    batch        text   NOT NULL
);

-- ---------- data quality and ETL log ----------
CREATE TABLE dq.rejected_rows (
    id           bigserial PRIMARY KEY,
    batch        text NOT NULL,
    table_name   text NOT NULL,
    reason       text NOT NULL,
    business_key text,
    raw          jsonb,
    rejected_at  timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE dq.corrections (
    id           bigserial PRIMARY KEY,
    batch        text NOT NULL,
    table_name   text NOT NULL,
    rule         text NOT NULL,
    rows_affected bigint NOT NULL,
    logged_at    timestamptz NOT NULL DEFAULT now()
);
-- A batch is loaded once per layer. Running it again is skipped, so old data can never overwrite newer history.
CREATE TABLE dw.etl_batches (
    batch      text NOT NULL,
    layer      text NOT NULL,              -- 'dimensions' or 'facts'
    loaded_at  timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (batch, layer)
);
CREATE TABLE dw.etl_log (
    id            bigserial PRIMARY KEY,
    batch         text NOT NULL,
    step          text NOT NULL,
    rows_in       bigint,
    rows_out      bigint,
    rows_rejected bigint,
    started_at    timestamptz,
    finished_at   timestamptz
);

SELECT table_schema, table_name FROM information_schema.tables
WHERE table_schema IN ('dw', 'dq') ORDER BY 1, 2;
SELECT count(*) AS dim_date_rows, min(full_date), max(full_date) FROM dw.dim_date;