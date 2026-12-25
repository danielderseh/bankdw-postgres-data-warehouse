-- 05_staging_day2.sql : land the day 2 (incremental) files in staging, batch = day2
\set ON_ERROR_STOP on
\timing on

DELETE FROM stg.customers WHERE batch = 'day2';
DELETE FROM stg.accounts WHERE batch = 'day2';
DELETE FROM stg.transactions WHERE batch = 'day2';

ALTER TABLE stg.customers ALTER COLUMN batch SET DEFAULT 'day2';
ALTER TABLE stg.accounts ALTER COLUMN batch SET DEFAULT 'day2';
ALTER TABLE stg.transactions ALTER COLUMN batch SET DEFAULT 'day2';

\copy stg.customers (customer_id, full_name, segment, city, birth_date, opened_date, email) FROM 'D:/Remote-Jobs/Portfolio/BankDW/data/day2/customers.csv' WITH (FORMAT csv, HEADER true)
\copy stg.accounts (account_id, customer_id, branch_id, product, currency, opened_date, status) FROM 'D:/Remote-Jobs/Portfolio/BankDW/data/day2/accounts.csv' WITH (FORMAT csv, HEADER true)
\copy stg.transactions (txn_id, account_id, txn_ts, txn_type, amount, channel, status) FROM 'D:/Remote-Jobs/Portfolio/BankDW/data/day2/transactions.csv' WITH (FORMAT csv, HEADER true)

ALTER TABLE stg.customers ALTER COLUMN batch SET DEFAULT 'day1';
ALTER TABLE stg.accounts ALTER COLUMN batch SET DEFAULT 'day1';
ALTER TABLE stg.transactions ALTER COLUMN batch SET DEFAULT 'day1';

SELECT 'customers' AS table_name, batch, count(*) AS rows FROM stg.customers GROUP BY batch
UNION ALL SELECT 'accounts', batch, count(*) FROM stg.accounts GROUP BY batch
UNION ALL SELECT 'transactions', batch, count(*) FROM stg.transactions GROUP BY batch
ORDER BY 1, 2;