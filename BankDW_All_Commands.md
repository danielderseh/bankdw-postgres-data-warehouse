# BankDW: all commands, in order (Part F)

Project: bank data warehouse on PostgreSQL 18 (synthetic data, sample project, not client work).
Parts A to E are the Oracle record (Oracle_Lab_All_Commands.md). This file is Part F.

How to read this file
- Every command below was pasted into PowerShell on the Windows laptop, in the order shown.
- Run all commands from the project folder D:\Remote-Jobs\Portfolio\BankDW.
- Each psql run is ONE session, so the postgres password is typed once per run, in the PowerShell window.
- In the "Save" blocks, the here-string text is the file itself. To keep this record short, the here-string bodies are left out here. The full text of every file is in the Appendix at the end (added from the files on disk by the command in section F9).
- "Result" lines come from the pasted psql output and logs. Nothing here is claimed without that output.

## F0. Environment

Facts from the outputs: psql 18.3 at "C:\Program Files\PostgreSQL\18\bin\psql.exe", service postgresql-x64-18 running, host localhost, port 5432, user postgres, database bank_dw.
Folders: D:\Remote-Jobs\Portfolio\BankDW with subfolders sql, python, data, evidence.

Commands used at the start of every step:

```powershell
Set-Location "D:\Remote-Jobs\Portfolio\BankDW"
$psql = "C:\Program Files\PostgreSQL\18\bin\psql.exe"
function Save($p, $t) {
    if (Test-Path $p) { Copy-Item $p "$p.bak" -Force }
    [IO.File]::WriteAllText((Join-Path (Get-Location) $p), $t, (New-Object System.Text.UTF8Encoding($false)))
}
```

Why: $psql avoids typing the long path. Save keeps a .bak copy of an existing file, then writes the new file as UTF-8 without BOM (psql reads it cleanly).

## F1. Steps 1 to 3 (done in the first chat)

NOT AVAILABLE in this record: the exact text of the commands typed in steps 1 and 2 and the run line of step 3. They were typed in the earlier chat, and I do not have their text. Do not invent them. If you want a perfect record, copy those commands from the earlier chat into this section.

What is known from the verified outputs:
- Step 1: database bank_dw created, schemas stg and dw created, four project folders created.
- Step 2: python\generate_data.py saved (10,954 bytes) and run. It uses only the Python standard library, seed 42. Files created: data\injected_defects.csv, data\day1\ (branches, customers, accounts, transactions), data\day2\ (customers, accounts, transactions). Rows: customers day 1 50,500 (50,000 plus 500 duplicates), day 2 2,500; accounts day 1 80,000, day 2 800; transactions day 1 2,004,000, day 2 100,200.
- Step 3: sql\01_staging.sql saved and run, log in evidence\01_staging.log. Result: COPY 40, 50,500, 80,000, 2,004,000. The transactions load took 8.2 seconds. The file text is in the Appendix.

## F2. Step 4: model, ETL functions, day 1 dimensions

Files saved: sql\02_dw_model.sql, sql\03_etl_functions.sql, sql\04_run_day1_dims.sql.

```powershell
$s02 = @'
(text of sql\02_dw_model.sql, see Appendix)
'@
$s03 = @'
(text of sql\03_etl_functions.sql, see Appendix)
'@
$s04 = @'
(text of sql\04_run_day1_dims.sql, see Appendix)
'@

Save "sql\02_dw_model.sql" $s02
Save "sql\03_etl_functions.sql" $s03
Save "sql\04_run_day1_dims.sql" $s04
Get-ChildItem sql | Select-Object Name, Length

& $psql -U postgres -h localhost -p 5432 -d bank_dw -L "evidence\04_run_day1_dims.log" -f "sql\04_run_day1_dims.sql"
```

Why: 02 builds schemas dw and dq, the star schema, the quality tables and the ETL log. 03 installs two PL/pgSQL functions, load_dimensions(batch) and load_facts(batch). 04 runs 02 and 03 with \i, calls load_dimensions('day1') and prints the results. -L writes a log file as evidence.

Result (from the output): dim_branch 40; dim_customer 50,000 (500 duplicates rejected); dim_account 79,800 (200 orphan_customer_id rejected); corrections: segment 1,500, birth dates set NULL 150, missing email 3,961, account status 800. Load time 1.7 seconds.

## F3. Step 5: day 1 facts and reconciliation

```powershell
$s04b = @'
(text of sql\04b_run_day1_facts.sql, see Appendix)
'@
Save "sql\04b_run_day1_facts.sql" $s04b
& $psql -U postgres -h localhost -p 5432 -d bank_dw -L "evidence\04b_run_day1_facts.log" -f "sql\04b_run_day1_facts.sql"
```

Why: load_facts('day1') loads the facts, then three checks prove the numbers: rows (staging = facts + rejected), no fact points to a wrong customer version, and an amount control total.

Result: staging 2,004,000 = 1,987,610 facts + 16,390 rejected (difference 0). Rejected by reason: account_rejected 4,890, duplicate_txn_id 4,000, future_dated 1,500, missing_amount 1,000, non_positive_amount 3,000, orphan_account 2,000. Wrong customer version: 0. Amounts: 6,488,160,645.38 = 6,457,715,269.39 + 30,445,375.99. The facts load took 261.3 seconds. Fact table 278 MB with its index.

## F4. Step 6: day 2 incremental load, SCD2, re-run test

```powershell
$s05 = @'
(text of sql\05_staging_day2.sql, see Appendix)
'@
$s06 = @'
(text of sql\06_run_day2.sql, see Appendix)
'@
Save "sql\05_staging_day2.sql" $s05
Save "sql\06_run_day2.sql" $s06
& $psql -U postgres -h localhost -p 5432 -d bank_dw -L "evidence\06_run_day2.log" -f "sql\06_run_day2.sql"
```

Why: 05 lands the day 2 files in staging as batch day2 (the column default is switched to day2 for the load, then back to day1). 06 loads day 2 dimensions and facts, shows one customer with two history rows, runs the three checks for day 2, then calls all four load functions again to prove they skip.

Result: day 2 staging COPY 2,500, 800, 100,200. dim_customer 52,500 rows: 2,000 closed, 50,500 current. Example customer 8: SME in Adama valid 1900-01-01 to 2026-10-26, then CORPORATE in Gondar valid from 2026-10-27. Day 2 transactions 100,200 = 99,420 facts + 780 rejected (difference 0); amounts 322,895,921.18 = 321,467,050.68 + 1,428,870.50. Wrong customer version across all 2,087,030 facts: 0. Re-run: all four calls printed "already loaded, skipped" and the row counts stayed identical (dim_customer 52,500, dim_account 80,600, fact_transaction 2,087,030, rejected_rows 17,870, etl_log 8).

## F5. Step 7: analytics queries and index tuning

```powershell
$s07 = @'
(text of sql\07_analytics_tuning.sql, see Appendix)
'@
Save "sql\07_analytics_tuning.sql" $s07
& $psql -U postgres -h localhost -p 5432 -d bank_dw -L "evidence\07_analytics_tuning.log" -f "sql\07_analytics_tuning.sql"
```

Why: three business queries, then one tuning test. The tuning test saves the query result, shows EXPLAIN (ANALYZE, BUFFERS) before the index, creates a covering index, shows the plan after, and compares the two results.

Result: data range 20250101 to 20261026, 40 branches, 5 channels. Query 1 has 660 groups. Query 3a: 2,087,030 facts, 83,165 on closed customer versions, 0 on new versions. Tuning query (branch 7, 2026-01-01 to 2026-06-30, 13,830 rows, total 44,530,702.14):
- Before: Parallel Seq Scan, 29,360 buffers (12,223 hit + 17,137 read), 163.2 ms.
- Index: (branch_key, date_key) INCLUDE (amount), 64 MB, built in 3.8 seconds.
- After: Index Only Scan, Heap Fetches 0, 58 buffers, 2.8 ms.
- identical_result: t.

## F6. Evidence files

All in D:\Remote-Jobs\Portfolio\BankDW\evidence: 01_staging.log, 04_run_day1_dims.log, 04b_run_day1_facts.log, 06_run_day2.log, 07_analytics_tuning.log.

## F7. Build order from scratch

Order: steps 1 to 3 (database, generator, staging), then F2, F3, F4, F5. The batch register means each load runs once; running it again is skipped. Running 02_dw_model.sql again drops and rebuilds schemas dw and dq (stg is kept), so after that the loads must be run again from day 1.

## F8. Honest limits

Sample project on synthetic data, not client work. On-premises ETL in SQL and PL/pgSQL. It does not show Airflow, cloud services or scheduling tools. No fact points to a new customer version because no transaction is dated after the change date (26 October 2026 is the last transaction date).

## F9. Add the file texts to this record (appendix)

Save this file in D:\Remote-Jobs\Portfolio\BankDW, then paste this into PowerShell on the Windows laptop:

```powershell
Set-Location "D:\Remote-Jobs\Portfolio\BankDW"
$rec = "BankDW_All_Commands.md"
Copy-Item $rec "$rec.bak" -Force
$files = @("python\generate_data.py","sql\01_staging.sql","sql\02_dw_model.sql","sql\03_etl_functions.sql","sql\04_run_day1_dims.sql","sql\04b_run_day1_facts.sql","sql\05_staging_day2.sql","sql\06_run_day2.sql","sql\07_analytics_tuning.sql")
$out = "`r`n# Appendix: full text of every file`r`n"
foreach ($f in $files) {
    $out += "`r`n## $f`r`n`r`n" + '```' + "`r`n" + (Get-Content $f -Raw -Encoding UTF8) + "`r`n" + '```' + "`r`n"
}
[IO.File]::AppendAllText((Join-Path (Get-Location) $rec), $out, (New-Object System.Text.UTF8Encoding($false)))
(Get-Item $rec).Length
```

Why: the file texts come from the disk, so the appendix is exactly what was run. If you run this twice the appendix is added twice; the .bak copy lets you go back.

# Appendix: full text of every file

## python\generate_data.py

```
"""Generate synthetic retail-bank source files for the BankDW warehouse project.

All data is random and fake. No real person or bank is represented.
Day 1 = initial full load. Day 2 = incremental load (new rows and changed customers).
Known defects are injected on purpose and counted in injected_defects.csv,
so the ETL can later be checked against what was really injected.
"""
import argparse
import csv
import os
import random
from datetime import date, timedelta

AS_OF = date(2026, 10, 27)
HIST_START = date(2025, 1, 1)
HIST_END = date(2026, 9, 30)
DAY2_START = date(2026, 10, 1)
DAY2_END = date(2026, 10, 26)

CITIES = [("Addis Ababa", "Addis Ababa"), ("Adama", "Oromia"), ("Bahir Dar", "Amhara"),
          ("Hawassa", "Sidama"), ("Mekelle", "Tigray"), ("Dire Dawa", "Dire Dawa"),
          ("Jimma", "Oromia"), ("Gondar", "Amhara")]
SEGMENTS = ["RETAIL", "SME", "CORPORATE", "PRIVATE"]
SEG_W = [70, 15, 3, 12]
PRODUCTS = ["SAVINGS", "CURRENT", "FIXED_DEPOSIT", "LOAN"]
PROD_W = [55, 30, 10, 5]
STATUSES = ["ACTIVE", "DORMANT", "CLOSED"]
STAT_W = [92, 6, 2]
TYPES = ["DEPOSIT", "WITHDRAWAL", "TRANSFER", "PAYMENT", "FEE"]
TYPE_W = [30, 25, 20, 20, 5]
CHANNELS = ["BRANCH", "ATM", "MOBILE", "ONLINE", "POS"]
CHAN_W = [20, 20, 30, 20, 10]
TXN_STATUS = ["POSTED", "REVERSED", "PENDING"]
TXN_STAT_W = [97, 2, 1]


def rand_date(rnd, d0, d1):
    return d0 + timedelta(days=rnd.randint(0, (d1 - d0).days))


def day_strings(d0, d1):
    n = (d1 - d0).days + 1
    return [(d0 + timedelta(days=i)).isoformat() for i in range(n)]


def customer_row(cid, seg, city, birth, opened, email_blank):
    email = "" if email_blank else "customer%06d@example.com" % cid
    return [cid, "Customer %06d" % cid, seg, city, birth, opened, email]


def write_csv(path, header, rows):
    with open(path, "w", newline="", encoding="utf-8") as f:
        w = csv.writer(f)
        w.writerow(header)
        w.writerows(rows)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default=r"D:\Remote-Jobs\Portfolio\BankDW\data")
    ap.add_argument("--customers", type=int, default=50000)
    ap.add_argument("--accounts", type=int, default=80000)
    ap.add_argument("--txns", type=int, default=2000000)
    ap.add_argument("--seed", type=int, default=42)
    a = ap.parse_args()
    rnd = random.Random(a.seed)
    n_cust, n_acc, n_txn = a.customers, a.accounts, a.txns
    d1 = os.path.join(a.out, "day1")
    d2 = os.path.join(a.out, "day2")
    os.makedirs(d1, exist_ok=True)
    os.makedirs(d2, exist_ok=True)
    defects = []  # (batch, table, defect, rows)

    # ---------- branches ----------
    branches = []
    for i in range(1, 41):
        city, region = CITIES[(i - 1) % len(CITIES)]
        branches.append([i, "Branch %02d" % i, region, city])
    write_csv(os.path.join(d1, "branches.csv"), ["branch_id", "branch_name", "region", "city"], branches)

    # ---------- customers (day 1) ----------
    cust = {}
    for cid in range(1, n_cust + 1):
        seg = rnd.choices(SEGMENTS, SEG_W)[0]
        city = rnd.choice(CITIES)[0]
        birth = "" if seg == "CORPORATE" else rand_date(rnd, date(1950, 1, 1), date(2005, 12, 31)).isoformat()
        opened = rand_date(rnd, date(2005, 1, 1), date(2024, 12, 31)).isoformat()
        cust[cid] = [seg, city, birth, opened, rnd.random() < 0.08]
    rows = [customer_row(cid, *cust[cid]) for cid in range(1, n_cust + 1)]
    defects.append(("day1", "customers", "missing_email", sum(1 for c in cust.values() if c[4])))

    non_corp = [cid for cid in range(1, n_cust + 1) if cust[cid][0] != "CORPORATE"]
    n_bad = int(n_cust * 0.003)
    for cid in rnd.sample(non_corp, n_bad):
        bad = date(2027, 3, 15).isoformat() if rnd.random() < 0.5 else "1850-01-01"
        rows[cid - 1][4] = bad
    defects.append(("day1", "customers", "impossible_birth_date", n_bad))

    n_var = int(n_cust * 0.03)
    for cid in rnd.sample(range(1, n_cust + 1), n_var):
        seg = rows[cid - 1][2]
        rows[cid - 1][2] = (" " + seg.lower() + " ") if rnd.random() < 0.5 else seg.title()
    defects.append(("day1", "customers", "segment_case_or_spaces", n_var))

    n_dup = int(n_cust * 0.01)
    for cid in rnd.sample(range(1, n_cust + 1), n_dup):
        dup = list(rows[cid - 1])
        dup[1] = dup[1].upper()
        rows.append(dup)
    defects.append(("day1", "customers", "duplicate_customer_rows", n_dup))
    write_csv(os.path.join(d1, "customers.csv"),
              ["customer_id", "full_name", "segment", "city", "birth_date", "opened_date", "email"], rows)

    # ---------- accounts (day 1) ----------
    acc_cur = {}
    acc_rows = []
    for aid in range(1, n_acc + 1):
        cid = aid if aid <= n_cust else rnd.randint(1, n_cust)
        cust_open = date.fromisoformat(cust[cid][3])
        opened = min(cust_open + timedelta(days=rnd.randint(0, 2000)), HIST_END)
        cur = "USD" if rnd.random() < 0.08 else "ETB"
        acc_cur[aid] = cur
        acc_rows.append([aid, cid, rnd.randint(1, 40), rnd.choices(PRODUCTS, PROD_W)[0], cur,
                         opened.isoformat(), rnd.choices(STATUSES, STAT_W)[0]])
    n_orph_a = int(n_acc * 0.0025)
    for aid in rnd.sample(range(1, n_acc + 1), n_orph_a):
        acc_rows[aid - 1][1] = n_cust + 100000 + aid
    defects.append(("day1", "accounts", "orphan_customer_id", n_orph_a))
    n_stat = int(n_acc * 0.01)
    for aid in rnd.sample(range(1, n_acc + 1), n_stat):
        s = acc_rows[aid - 1][6]
        acc_rows[aid - 1][6] = s.lower() if rnd.random() < 0.5 else s + " "
    defects.append(("day1", "accounts", "status_case_or_spaces", n_stat))
    write_csv(os.path.join(d1, "accounts.csv"),
              ["account_id", "customer_id", "branch_id", "product", "currency", "opened_date", "status"], acc_rows)

    # ---------- transactions generator ----------
    def gen_txns(path, batch, start_id, n, d0, d1_, max_acc):
        days = day_strings(d0, d1_)
        ndays = len(days)
        cnt = {k: int(n * f) for k, f in
               [("dup", 0.002), ("neg", 0.0015), ("nul", 0.0005), ("fut", 0.00075), ("orph", 0.001)]}
        total = sum(cnt.values())
        picks = rnd.sample(range(n), total)
        idx = {}
        pos = 0
        for k in ("dup", "neg", "nul", "fut", "orph"):
            for i in picks[pos:pos + cnt[k]]:
                idx[i] = k
            pos += cnt[k]
        written = 0
        with open(path, "w", newline="", encoding="utf-8") as f:
            w = csv.writer(f)
            w.writerow(["txn_id", "account_id", "txn_ts", "txn_type", "amount", "channel", "status"])
            for i in range(n):
                aid = rnd.randint(1, max_acc)
                ttype = rnd.choices(TYPES, TYPE_W)[0]
                kind = idx.get(i)
                if kind == "neg":
                    ttype = "DEPOSIT"
                cur = acc_cur.get(aid, "ETB")
                if ttype == "FEE":
                    amt = round(rnd.uniform(1, 50), 2)
                elif cur == "ETB":
                    amt = round(max(5.0, min(rnd.lognormvariate(7.5, 1.2), 500000.0)), 2)
                else:
                    amt = round(max(1.0, min(rnd.lognormvariate(4.5, 1.0), 20000.0)), 2)
                day = days[rnd.randrange(ndays)]
                if kind == "fut":
                    day = (AS_OF + timedelta(days=rnd.randint(1, 60))).isoformat()
                sec = rnd.randrange(86400)
                ts = "%s %02d:%02d:%02d" % (day, sec // 3600, (sec % 3600) // 60, sec % 60)
                amount = "%.2f" % amt
                if kind == "neg":
                    amount = "-" + amount
                elif kind == "nul":
                    amount = ""
                if kind == "orph":
                    aid = 900000 + i
                row = [start_id + i, aid, ts, ttype, amount,
                       rnd.choices(CHANNELS, CHAN_W)[0], rnd.choices(TXN_STATUS, TXN_STAT_W)[0]]
                w.writerow(row)
                written += 1
                if kind == "dup":
                    w.writerow(row)
                    written += 1
        names = {"dup": "duplicate_rows", "neg": "negative_deposit_amount", "nul": "null_amount",
                 "fut": "future_dated", "orph": "orphan_account_id"}
        for k in ("dup", "neg", "nul", "fut", "orph"):
            defects.append((batch, "transactions", names[k], cnt[k]))
        return written

    t1 = gen_txns(os.path.join(d1, "transactions.csv"), "day1", 1, n_txn, HIST_START, HIST_END, n_acc)

    # ---------- day 2: changed + new customers, new accounts, new transactions ----------
    n_chg = int(n_cust * 0.04)
    n_new = int(n_cust * 0.01)
    d2_rows = []
    changed = rnd.sample(range(1, n_cust + 1), n_chg)
    for cid in changed:
        seg, city, birth, opened, blank = cust[cid]
        new_seg = rnd.choice([s for s in SEGMENTS if s != seg])
        new_city = rnd.choice([c[0] for c in CITIES if c[0] != city])
        d2_rows.append(customer_row(cid, new_seg, new_city, birth, opened, blank))
    for k in range(1, n_new + 1):
        cid = n_cust + k
        seg = rnd.choices(SEGMENTS, SEG_W)[0]
        birth = "" if seg == "CORPORATE" else rand_date(rnd, date(1950, 1, 1), date(2005, 12, 31)).isoformat()
        d2_rows.append(customer_row(cid, seg, rnd.choice(CITIES)[0], birth,
                                    rand_date(rnd, DAY2_START, DAY2_END).isoformat(), rnd.random() < 0.08))
    write_csv(os.path.join(d2, "customers.csv"),
              ["customer_id", "full_name", "segment", "city", "birth_date", "opened_date", "email"], d2_rows)
    defects.append(("day2", "customers", "changed_existing_customers", n_chg))
    defects.append(("day2", "customers", "new_customers", n_new))

    n_new_acc = n_new + int(n_acc * 0.00375)
    acc2 = []
    for k in range(1, n_new_acc + 1):
        aid = n_acc + k
        cid = n_cust + k if k <= n_new else rnd.randint(1, n_cust)
        cur = "USD" if rnd.random() < 0.08 else "ETB"
        acc_cur[aid] = cur
        acc2.append([aid, cid, rnd.randint(1, 40), rnd.choices(PRODUCTS, PROD_W)[0], cur,
                     rand_date(rnd, DAY2_START, DAY2_END).isoformat(), "ACTIVE"])
    write_csv(os.path.join(d2, "accounts.csv"),
              ["account_id", "customer_id", "branch_id", "product", "currency", "opened_date", "status"], acc2)
    defects.append(("day2", "accounts", "new_accounts", n_new_acc))

    t2 = gen_txns(os.path.join(d2, "transactions.csv"), "day2", n_txn + 1, n_txn // 20,
                  DAY2_START, DAY2_END, n_acc + n_new_acc)

    write_csv(os.path.join(a.out, "injected_defects.csv"), ["batch", "table", "defect", "rows"], defects)

    print("customers day1 file rows:", len(rows), " day2:", len(d2_rows))
    print("accounts  day1 file rows:", len(acc_rows), " day2:", len(acc2))
    print("transactions day1 file rows:", t1, " day2:", t2)
    print("injected defects written to:", os.path.join(a.out, "injected_defects.csv"))


if __name__ == "__main__":
    main()
```

## sql\01_staging.sql

```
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
```

## sql\02_dw_model.sql

```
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
```

## sql\03_etl_functions.sql

```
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
```

## sql\04_run_day1_dims.sql

```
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
```

## sql\04b_run_day1_facts.sql

```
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
```

## sql\05_staging_day2.sql

```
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
```

## sql\06_run_day2.sql

```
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
```

## sql\07_analytics_tuning.sql

```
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
```
