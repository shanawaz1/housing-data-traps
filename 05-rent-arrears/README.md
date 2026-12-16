# Money: how much do tenants really owe at month end?

**Question:** What were total rent arrears at each month end, and what does the usual Power BI report say?
**Data:** HousingPractice, a synthetic rent ledger (2,223 charges and payments, 61 tenancies, Apr 2025 to Oct 2026). Not a real landlord.
**Result:** At 31 Oct 2026 tenants owed **£60,171** (45 tenancies). The usual report says **£136,816**, 2.3 times too high. In June 2026 it showed arrears **falling by £5,173** when they really **rose by £3,481**.

> **Synthetic data.** Every number here comes from a database generated for practice. None of it describes a real landlord, tenant or tenancy.

> **Checked:** every SQL result below was confirmed on SQL Server, and all 3 DAX check queries match it in Power BI Desktop (16 Dec 2026).

![Rent arrears at month end: £60,171 owed vs £136,816 in the usual report](images/rent_arrears_dashboard.png)

## The question

An income manager wants one line for the board: how much do tenants owe, and is it going up or down? The ledger has a `balance` column, so the obvious Power BI build is a line chart with month on the axis and `balance` as the value.

## Why the usual report is wrong

`RentTransactions[balance]` is a **running balance**: what the tenancy owes straight after that row, like the balance on a bank statement. A running balance is a snapshot. You can read it at a point in time. You cannot add it up over time.

Drag it onto a visual and Power BI writes `SUM(balance)`. Every row in the month adds that tenancy's whole balance again. Tenancy 10 has a charge and a payment in October, so it is counted at £6,190.74 + £5,808.93 = £11,999.67. It owes £5,808.93.

The error is not a fixed multiple. It depends on how many rows each tenancy has that month, so it moves from 4.3 times to 2.1 times. You cannot correct it by dividing, and it can point the wrong way: in June 2026 there were fewer rows, so the report fell while arrears rose.

![Tenancy 10 counted twice in October](images/rent_arrears_why.png)

Two textbook fixes also fail here, which is why this trap survives:

- `LASTDATE` reads the balance on the last day of the month. Nobody had a row on 31 Oct 2026, so it returns blank.
- `LASTNONBLANK` reads the last day that has any row: 26 Oct 2026. Two tenancies had a row that day, so it returns £5,234.76 and ignores the other 59.

Both assume every tenancy has a row on the same date. In a rent ledger each tenancy's last row falls on a different day, so the last row must be found **per tenancy**.

## Data

- Database: HousingPractice, built by [`../sql/01_setup_housingpractice.sql`](../sql/01_setup_housingpractice.sql). Runs on SQL Server 2019 or later, including the free Express edition.
- Tables used: `RentTransactions` (2,223 rows: 1,138 charges, 1,085 payments), `Tenancies` (to split current and former), `Properties` (weekly rent), `DimDate`.
- `balance` checked as a true running balance: in 2,162 of 2,162 rows after a tenancy's first, previous balance + amount = balance (step 1).
- `txn_id` rises with `txn_date` inside every tenancy, so the latest `txn_id` is the latest row.

## Model (Power BI)

- `DimDate[date]` to `RentTransactions[txn_date]`: one to many, active.
- `Tenancies[tenancy_id]` to `RentTransactions[tenancy_id]`: one to many, active.
- Set `balance` to **Don't summarize** in the model, so nobody can drag it onto a visual and get `SUM` by accident.
- Set `balance` and `amount` to **Fixed decimal number**. Loaded as Decimal number (floating point) they add up to values like 25264.639999999996.
- Never put a DAX function name followed by a bracket in a measure name, such as `Arrears LASTNONBLANK (wrong)`. The formula bar reads it as a function call and fails.

## Queries and measures

[`rent_arrears.sql`](rent_arrears.sql) runs in order, in one query window. Each step states the result you should get.

| Step | What it does | Expected result |
|---|---|---|
| 0 | Profile the ledger | 2,223 rows, 61 tenancies, 1 Apr 2025 to 26 Oct 2026 |
| 1 | Prove `balance` is a running balance | 2,162 rows checked, 0 break |
| 2 | Usual report: `SUM(balance)` by month | Oct 2026 136,816.40; Jun 2026 108,471.20 (down from 113,644.35) |
| 3 | Why: tenancy 10 in October | 2 rows, 6,190.74 and 5,808.93 |
| 4 | Fix: last balance per tenancy at each month end | Oct 2026 60,171.40 owed by 45; credit -1,209.89 (4); net 58,961.51 |
| 5 | Usual vs real, month on month | Jun 2026 usual -5,173.15, real +3,480.55; overstated 2.09 to 4.27 times |
| 6 | Current vs former tenancies, 31 Oct 2026 | Current 59,871.40 (44); former 300.00 (1, tenancy 61) |
| 7 | Reconcile: opening + movements = net | 5,940.00 + 53,021.51 = 58,961.51, difference 0.00 |
| 8 | Top 5 balances, usual vs real | Tenancy 10: 11,999.67 vs 5,808.93 (46.2 weeks of rent) |

[`rent_arrears.pbix`](rent_arrears.pbix) is the Power BI file (RentTransactions, DimDate, Tenancies; source `localhost\SQLEXPRESS`; 2 pages).

[`rent_arrears_measures.dax`](rent_arrears_measures.dax) has the usual measure, the two textbook fixes that fail, the fix (`Arrears at Month End`, `Tenancies in Arrears`, `Credit at Month End`) and three check queries for DAX query view with expected results.

How the fix works, in one breath: for the last date in the filter, lift the month filter, keep every row up to that date, take each tenancy's latest row, then add up only the positive balances.

## Result

| | Usual report | Real |
|---|---|---|
| Arrears at 31 Oct 2026 | £136,816.40 | **£60,171.40** (45 tenancies) |
| Change in June 2026 | -£5,173.15 | **+£3,480.55** |
| Card with no date filter | £1,680,420.84 | **£60,171.40** |

Real arrears rose in all 19 months, from £9,520 at 30 Apr 2025 to £60,171 at 31 Oct 2026.

## How to spot this in other sectors

Any column that is a level, not a flow, has the same trap: stock on hand in a warehouse, account balances in finance, headcount, open tickets. The test is one question: if I add yesterday's value to today's, does the total mean anything? If not, the measure needs "last value per item at the period end", not `SUM`.

## Limitations

- Synthetic data, one ledger. Real ledgers have housing benefit and Universal Credit timing, adjustments and write-offs, which change what "arrears" means. Agree the definition with the income team first.
- Credit is shown separately and not netted off. Netting would show £58,961.51 instead of £60,171.40.
- Landlords usually report arrears as a percentage of the annual rent debit, not as a £ total. This part does not build that ratio.
- One former tenancy (61, £300.00) is inside the £60,171.40. Step 6 splits it out.
- Months before the first ledger row (Apr 2025) and after the last (Oct 2026) return blank on purpose.

## Sources

Current and former tenant arrears as separate measures, and arrears as a percentage of rent debit, are standard in UK social housing reporting, for example: [Karbon Homes income management policy](https://www.karbonhomes.co.uk/media/0kzc5qq1/income-management-policy.pdf) (former tenant arrears as % of rent debit) and [Platform Housing Group financial statements 2022](https://www.platformhg.com/sites/default/files/2023-01/Financial%20Statements%20Year%20ended%2031%20March%202022.pdf) (current and former tenant arrears benchmarked separately).
