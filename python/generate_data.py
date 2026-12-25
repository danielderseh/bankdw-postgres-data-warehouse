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