# BankDW: Bank Data Warehouse on PostgreSQL 18

Sample project on synthetic retail-bank data. Not client work.

A data warehouse with staging tables, a star schema, customer history kept with SCD type 2, and a PL/pgSQL ETL with a batch register and a rejects table. It was run as one initial load (day 1) and one incremental load (day 2).

## Results (from the saved logs)

| Check | Day 1 | Day 2 |
|---|---|---|
| Transaction rows staged | 2,004,000 | 100,200 |
| Loaded into the warehouse | 1,987,610 | 99,420 |
| Rejected | 16,390 | 780 |

- Amounts reconcile to the cent.
- 0 wrong customer versions among 2,087,030 sales facts.
- Running a load again is skipped.
- Index tuning: 29,360 buffers read down to 58 with a covering index, with an identical result of 13,830 rows.

## Screenshots

Star schema:

![Star schema](evidence/screenshots/1_star_schema.png)

Customer history (SCD type 2):

![SCD2 history](evidence/screenshots/2_scd2_customer8.png)

Query plan before and after tuning:

![Plan before](evidence/screenshots/3a_plan_before.png)

![Plan after](evidence/screenshots/3b_plan_after.png)

## Files

| File or folder | What it is |
|---|---|
| `python/generate_data.py` | Builds the synthetic source data, with injected defects |
| `sql/` | Staging, warehouse model, ETL functions, day 1 and day 2 runs, analytics and tuning |
| `evidence/` | Saved output logs and screenshots |
| `BankDW_PostgreSQL_Report.pdf` | 2-page report |
| `BankDW_All_Commands.md` | The command record, with the exact commands as run |

The generated data is not stored here because of its size. To run the project, follow `BankDW_All_Commands.md`.

## Limits

- Synthetic data on one machine, run by hand: no scheduler, no Airflow, no cloud services.
- No transaction in this data set points to a new customer version, because there is no transaction after the change date.
