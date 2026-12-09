# The backlog trap: how many repairs are really open at month end?

**Question:** How many repairs were open at the end of each month, and how far off is the query most people write?
**Data:** HousingPractice, a synthetic housing repairs database (430 repairs, Apr 2024 to Oct 2026). Not a real landlord.
**Result:** At 31 Oct 2026 the real backlog was **34** open repairs. The common query showed **3**. It missed at least 78% of the backlog in every one of the 31 months.

> **Synthetic data.** Every number here comes from a database generated for practice. None of it describes a real landlord, tenant or contractor.

## The question

A repairs manager asks a simple thing: how many repairs were still open at the end of each month? The answer drives staffing, contractor spend and the board report.

The usual first attempt is to take repairs with no completion date and group them by the month they were reported. It runs, it gives a tidy chart, and it is wrong.

## Why the usual query is wrong

That query answers a different question: "of the repairs reported in each month, which are still open **today**?" It misses two groups:

- **Carried over:** repairs reported in an earlier month and still open at this month end. The query never looks back, so old repairs vanish from recent months.
- **Closed later:** repairs that were open at month end but have been fixed since. Because they are closed today, the query forgets they were ever open.

Every repair it does count really was open at that month end, so it can only **undercount**, never overcount. Add up its column across all 31 months and you get 34, which is just today's open list sorted by month reported.

The right test is a point-in-time one. A repair is open at a month end if:

```
reported_date <= month_end
AND (completed_date IS NULL OR completed_date > month_end)
```

## Data

- Database: HousingPractice, built by [`../sql/01_setup_housingpractice.sql`](../sql/01_setup_housingpractice.sql). Runs on SQL Server 2019 or later, including the free Express edition.
- Table used: `Repairs` (430 rows): `reported_date`, `completed_date` (NULL while open), `priority`, `target_days`, `is_hazard`. Plus `DimDate` for the list of month ends.
- Reported dates run from 5 Apr 2024 to 25 Oct 2026. 34 repairs are still open.
- One repair has a completion date before its reported date. It is a deliberate data quality issue, kept for a later part of the series. It has a completion date, so neither query ever counts it as open and it cannot change any number below.

## Model (Power BI)

- `DimDate[date]` to `Repairs[reported_date]`: **active**.
- `DimDate[date]` to `Repairs[completed_date]`: **inactive**.
- The right measure removes the date filter and rebuilds "open at month end" from both dates against the last date in the current filter context.

## Queries and measures

[`backlog_trap.sql`](backlog_trap.sql) runs in order. Each step states the result you should get.

| Step | What it does | Expected result |
|---|---|---|
| 0 | Confirms column names and types | Repairs 10 columns, DimDate 7, both repair dates are `date` |
| 1 | Profiles the dates | 430 repairs, 34 open today, 1 bad-order row, reported 2024-04-05 to 2026-10-25 |
| 2 | The wrong query | Open today, grouped by month reported |
| 3 | The right query | Open at each month end |
| 4 | Both side by side, gap split into its two causes | 31 rows, table below |
| 5 | Reconciles steps 2, 3 and 4 independently | 0 rows (no month disagrees) |
| 6 | Checks the last month against a one-line count | 34 / 34 / 0 |
| 7 | Optional: how much of the backlog is overdue or a hazard | 32 of 34 overdue, 4 hazards at 31 Oct 2026 |

[`backlog_trap_measures.dax`](backlog_trap_measures.dax) has the same logic as Power BI measures: `Open Repairs (Wrong)`, `Open Repairs at Month End` and `Backlog Gap`. Checked in Power BI Desktop on 9 Dec 2026: all three match SQL step 4 in every one of the 31 months.

## Result

![Power BI page: 34 repairs really open at 31 Oct 2026, 3 shown by the usual query, 31 missing. Line chart Apr 2024 to Oct 2026: the real backlog rises from 3 to a peak of 39 while the usual query stays between 0 and 4. Synthetic data.](images/backlog_trap_dashboard.png)

*Built in Power BI Desktop with the measures in this folder. Synthetic data.*

- The real backlog climbs from 3 (Apr 2024) to a peak of 39 (Aug and Sep 2026).
- The common query stays between 0 and 4 the whole time, and shows **0 in 11 of the 31 months**.
- It misses at least 78% of the real backlog every month, and at least 90% every month since May 2025.
- On 31 Oct 2026, **32 of the 34** open repairs were already past their target, and **4** were flagged as hazards.
- Example: repair #132, Damp and Mould, Emergency priority, flagged as a hazard, 1-day target, reported 20 May 2024 and still open. The common query counts it once, in May 2024, and it never appears in any later month.

Full step 4 and step 7 output (SQL Server 2022, 9 Dec 2026):

| Month end | Open (right) | Open (wrong) | Gap | Gap: closed later | Gap: carried over | Overdue | Hazards open |
|---|---|---|---|---|---|---|---|
| 30 Apr 2024 | 3 | 0 | 3 | 3 | 0 | 0 | 0 |
| 31 May 2024 | 9 | 2 | 7 | 6 | 1 | 4 | 2 |
| 30 Jun 2024 | 10 | 1 | 9 | 5 | 4 | 4 | 1 |
| 31 Jul 2024 | 7 | 0 | 7 | 3 | 4 | 4 | 1 |
| 31 Aug 2024 | 12 | 1 | 11 | 6 | 5 | 6 | 1 |
| 30 Sep 2024 | 9 | 1 | 8 | 3 | 5 | 6 | 2 |
| 31 Oct 2024 | 11 | 1 | 10 | 5 | 5 | 6 | 2 |
| 30 Nov 2024 | 15 | 1 | 14 | 7 | 7 | 7 | 2 |
| 31 Dec 2024 | 20 | 4 | 16 | 6 | 10 | 11 | 2 |
| 31 Jan 2025 | 16 | 0 | 16 | 4 | 12 | 13 | 2 |
| 28 Feb 2025 | 26 | 2 | 24 | 11 | 13 | 16 | 3 |
| 31 Mar 2025 | 20 | 2 | 18 | 3 | 15 | 16 | 2 |
| 30 Apr 2025 | 22 | 2 | 20 | 3 | 17 | 18 | 2 |
| 31 May 2025 | 24 | 0 | 24 | 7 | 17 | 18 | 3 |
| 30 Jun 2025 | 26 | 1 | 25 | 7 | 18 | 20 | 3 |
| 31 Jul 2025 | 29 | 1 | 28 | 7 | 21 | 21 | 3 |
| 31 Aug 2025 | 30 | 3 | 27 | 7 | 20 | 21 | 3 |
| 30 Sep 2025 | 34 | 0 | 34 | 9 | 25 | 26 | 4 |
| 31 Oct 2025 | 30 | 0 | 30 | 6 | 24 | 24 | 3 |
| 30 Nov 2025 | 29 | 0 | 29 | 6 | 23 | 24 | 3 |
| 31 Dec 2025 | 28 | 2 | 26 | 4 | 22 | 24 | 3 |
| 31 Jan 2026 | 32 | 0 | 32 | 8 | 24 | 25 | 3 |
| 28 Feb 2026 | 32 | 2 | 30 | 5 | 25 | 25 | 3 |
| 31 Mar 2026 | 34 | 0 | 34 | 7 | 27 | 27 | 3 |
| 30 Apr 2026 | 33 | 1 | 32 | 3 | 29 | 30 | 3 |
| 31 May 2026 | 33 | 0 | 33 | 6 | 27 | 27 | 3 |
| 30 Jun 2026 | 34 | 2 | 32 | 5 | 27 | 28 | 4 |
| 31 Jul 2026 | 35 | 0 | 35 | 6 | 29 | 30 | 6 |
| 31 Aug 2026 | 39 | 1 | 38 | 8 | 30 | 31 | 4 |
| 30 Sep 2026 | 39 | 1 | 38 | 5 | 33 | 35 | 3 |
| 31 Oct 2026 | 34 | 3 | 31 | 0 | 31 | 32 | 4 |

## Spot the same trap elsewhere

Any "open at a point in time" count has this trap: unshipped ecommerce orders, unpicked warehouse orders, open support tickets, unpaid invoices. If the query groups by the date an item **arrived** and filters on its status **today**, it is not measuring a backlog.

## Limitations

- **Synthetic data.** The size of the gap depends on how this dataset was generated. The method transfers; the 34 vs 3 does not describe any real organisation.
- **Overdue assumes calendar days.** `target_days` is read as calendar days from `reported_date` (1, 7 and 28 days for Emergency, Urgent and Routine). Real repair targets are often in working days, which would change the overdue count.
- **The data ends on 30 Oct 2026.** In the last month nothing has had time to close later, so the whole gap shows as carried over.
- **Month end only.** Counting open repairs at a single moment hides how long each one has waited. An ageing view (open for 0 to 7, 8 to 28, 29+ days) is the natural next step.

## How to reproduce

1. Run `sql/01_setup_housingpractice.sql` in SSMS (F5). Check `SELECT COUNT(*) FROM dbo.Repairs;` returns 430.
2. Run `backlog_trap.sql` step by step and compare each result to its EXPECT comment.
3. Optional: load the tables into Power BI, set the relationships above and add the measures.
