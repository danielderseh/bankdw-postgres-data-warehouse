-- 01_staging.sql : raw landing tables (all text) and the day 1 load
\set ON_ERROR_STOP on
\timing on

DROP SCHEMA IF EXISTS stg CASCADE;
CREATE SCHEMA stg;

CREATE TABLE stg.branches (
    branch_id text, branch_name text, region text, city text,
    batch text DEFAULT 'day1', loaded_at timestamptz DEFAULT now());

CREATE TABLE stg.customers (
    customer_id text, full_name text, segment text, city text,
    birth_date text, opened_date text, email text,
    batch text DEFAULT 'day1', loaded_at timestamptz DEFAULT now());

CREATE TABLE stg.accounts (
    account_id text, customer_id text, branch_id text, product text,
    currency text, opened_date text, status text,
    batch text DEFAULT 'day1', loaded_at timestamptz DEFAULT now());

CREATE TABLE stg.transactions (
    txn_id text, account_id text, txn_ts text, txn_type text,
    amount text, channel text, status text,
    batch text DEFAULT 'day1', loaded_at timestamptz DEFAULT now());

\copy stg.branches (branch_id, branch_name, region, city) FROM 'D:/Remote-Jobs/Portfolio/BankDW/data/day1/branches.csv' WITH (FORMAT csv, HEADER true)
\copy stg.customers (customer_id, full_name, segment, city, birth_date, opened_date, email) FROM 'D:/Remote-Jobs/Portfolio/BankDW/data/day1/customers.csv' WITH (FORMAT csv, HEADER true)
\copy stg.accounts (account_id, customer_id, branch_id, product, currency, opened_date, status) FROM 'D:/Remote-Jobs/Portfolio/BankDW/data/day1/accounts.csv' WITH (FORMAT csv, HEADER true)
\copy stg.transactions (txn_id, account_id, txn_ts, txn_type, amount, channel, status) FROM 'D:/Remote-Jobs/Portfolio/BankDW/data/day1/transactions.csv' WITH (FORMAT csv, HEADER true)

SELECT 'branches' AS table_name, batch, count(*) AS rows FROM stg.branches GROUP BY batch
UNION ALL SELECT 'customers', batch, count(*) FROM stg.customers GROUP BY batch
UNION ALL SELECT 'accounts', batch, count(*) FROM stg.accounts GROUP BY batch
UNION ALL SELECT 'transactions', batch, count(*) FROM stg.transactions GROUP BY batch
ORDER BY 1, 2;

SELECT relname AS table_name, pg_size_pretty(pg_total_relation_size(c.oid)) AS size
FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE n.nspname = 'stg' AND c.relkind = 'r' ORDER BY relname;