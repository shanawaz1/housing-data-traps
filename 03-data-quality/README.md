# Data quality: who did the work, and does the report know?

**Question:** Can every repair, and every pound of repair spend, be traced to a contractor, and what does the usual "spend by contractor" report do with the ones that can't?
**Data:** HousingPractice, a synthetic housing repairs database (430 repairs, Apr 2024 to Oct 2026). Not a real landlord.
**Result:** 18 repairs have no contractor. The usual report drops them without an error, along with **£9,332** of spend, more than one real contractor's total. 3 of them are still open with nobody assigned, the oldest for **778 days**. A full set of checks then found two problems nobody had listed.

> **Synthetic data.** Every number here comes from a database generated for practice. None of it describes a real landlord, tenant or contractor.

> **Status: Power BI checked, SQL not yet run on SQL Server.** Every Power BI measure matches the expected results (10 Dec 2026). The SQL expected results were computed from the setup script and are still to be confirmed on SQL Server.

## The question

A repairs manager wants spend by contractor every month: who did the work, how much it cost, who to call when a job goes wrong. The usual way to build it is to join repairs to contractors to get each contractor's name.

## Why the usual report is wrong

An `INNER JOIN` only keeps rows that match on both sides. A repair with a blank `contractor_id` matches nothing, so it is dropped. There is no error and no warning. The report looks complete, the contractor totals look right, and £9,332 of spend is simply not there.

Power BI does the same thing more quietly. A repair with no contractor goes against a "(Blank)" row in any visual by contractor. Someone filters "(Blank)" out to tidy the chart, and the gap is gone. Or the table was loaded from a SQL view built with an inner join, and it was never there.

The test that catches it is plain: **compare the total after the join with the total before it.** 430 repairs went in, 412 came out.

The second problem is repair 11, completed 5 days **before** it was reported. It is one row, so it barely moves the overall figures (average 16.0 days with it, 16.1 without). But it counts as "completed within target", because -5 is less than 7, and it pulls July 2025's average down by a full day (12.5 to 11.4). A bad row hides in a big total and shows in a small one, and the small ones are where a manager looks.

## Data

- Database: HousingPractice, built by [`../sql/01_setup_housingpractice.sql`](../sql/01_setup_housingpractice.sql). Runs on SQL Server 2019 or later, including the free Express edition.
- Tables used: `Repairs` (430 rows: `contractor_id` allows NULL, `cost` is filled in only once a repair is completed), `Contractors` (8 rows), and `Properties` for one check.
- `stg_Contractors` is a messy staging copy of the contractor list. It is deliberately left out of the model.

## Model (Power BI)

- Two tables: `Repairs` and `Contractors`.
- `Contractors[contractor_id]` to `Repairs[contractor_id]`: one to many, single direction.
- A calculated column, `Contractor = COALESCE(RELATED(Contractors[name]), "(No contractor)")`, gives the blank a name so it shows as a bar of its own instead of a "(Blank)" that invites filtering.

## Queries and measures

[`data_quality.sql`](data_quality.sql) runs in order, in one query window. Each step states the result you should get.

| Step | What it does | Expected result |
|---|---|---|
| 0 | Can a repair be saved with no contractor? | `contractor_id` and `cost` both allow NULL |
| 1 | Profile | 430 repairs, 18 no contractor (15 completed, 3 open), 1 bad-order row, spend £210,885.55, of which £9,332.30 has no contractor |
| 2 | The usual report: spend by contractor, inner join | 8 rows, 412 repairs, £201,553.25 |
| 3 | Reconcile back to the source | 18 repairs and £9,332.30 missing |
| 4 | The fix: left join, name the gap | 9 rows; "(No contractor)" is 8th of 9, bigger than Contractor 08 (£6,354.86) |
| 5 | Repair 11 and what it does | -5 days; counts as on time; July 2025 average 11.4 with it, 12.5 without |
| 6 | Every check at once | 10 rules, 4 fail, 21 repairs |
| 7 | The rows behind it | 21 rows, the 3 open unassigned repairs first |

[`data_quality_measures.dax`](data_quality_measures.dax) has the same logic in Power BI: `Total Spend`, `Spend (Usual Report)`, `Spend No Contractor`, `Repairs No Contractor`, `Open No Contractor`, `Oldest Unassigned Days`, `Bad Order Repairs`, two versions of `Within Target` and of the average, plus four DAX queries to check them against the SQL.

## Result

![Power BI page. Headline: £9,332 of repair spend has no contractor; the usual report shows £0. Cards: spend with no contractor £9,332 vs £0 in the usual report; 778 days open with nobody assigned. Bar chart of spend by contractor, Apr 2024 to Oct 2026, with '(No contractor)' highlighted at £9,332, above Contractor 08 at £6,355. Synthetic data.](images/data_quality_dashboard.png)

*Built in Power BI Desktop with the measures in this folder. Synthetic data.*

![Table titled '10 checks. 4 failed. 2 nobody knew about.' Rows: completed before reported 1 repair, £490, -5 days; negative cost 1, -£150; no contractor 15, £9,332, 20.13 days; no contractor still open 3; passes all checks 410, £201,213, 15.92 days. Notes: repair 11 counts as on time; open repairs have no cost yet; 1 duplicate found only in SQL. Synthetic data.](images/data_quality_checks.png)

*The repairs behind the headline, grouped by the check they fail. Same logic as SQL steps 6 and 7.*


- **18 of 430 repairs (4.2%) have no contractor.** 15 are finished and cost £9,332.30 between them. If this were a real landlord, nobody could say who did the work, check the invoice, or call anyone back if the fix failed.
- **The usual report drops all 18 without an error.** It shows £201,553.25 against a true £210,885.55. As a "contractor", the gap would rank 8th of 9, ahead of Contractor 08 (£6,354.86).
- **3 are still open with nobody assigned.** Repair 204, an urgent electrical hazard with a 7-day target, has been open 778 days at 31 Oct 2026. Repair 127, an emergency with a 1-day target, 614 days.
- **Repair 11 was completed 5 days before it was reported.** It passes the target test and pulls July 2025's average from 12.5 to 11.4 days.
- **Running every check found two more.** Repair 21 has a cost of -£150.00. Repair 430 is an exact copy of repair 31 (same property, dates, contractor and £495.19 cost). Neither was on the list of known issues.

Step 6 output:

| Rule | Repairs failing | Spend on those rows |
|---|---|---|
| 01 No contractor | 18 | £9,332.30 |
| 02 Contractor ID not in Contractors | 0 | |
| 03 Property ID not in Properties | 0 | |
| 04 Completed before reported | 1 | £490.15 |
| 05 Cost zero or negative | 1 | -£150.00 |
| 06 Duplicate of another repair | 1 | £495.19 |
| 07 Completed but no cost | 0 | |
| 08 Open but has a cost | 0 | |
| 09 Target days do not match priority | 0 | |
| 10 Completed after 31 Oct 2026 | 0 | |

## What to do with a failing row

Fixing it in the report is the wrong move. Each failing row is a question for whoever owns the source system:

- **No contractor:** who did the work? The invoice will usually say. For the 3 open ones, assign someone today.
- **Completed before reported:** which date is wrong? Keep the row as completed, but leave it out of turnaround times until it is fixed.
- **Negative cost:** a credit note, or a typo for £150? Only finance can say.
- **Duplicate:** one job entered twice, or two real visits? If it is a copy, its £495.19 is counted twice.

Run step 6 before every refresh. A rule that goes from 0 to 1 is news.

## Spot the same problem elsewhere

- **Ecommerce:** orders with no customer ID or no product match. An inner join to the product table quietly drops sales, so revenue by category does not add up to total revenue.
- **Warehouse:** picks with no picker ID. Picks per hour by person leaves them out, so everyone looks slightly slower or faster than they are, and nobody can say who picked the wrong item.
- **Finance:** transactions with no cost centre. Spend by department adds up to less than the ledger.

The test is the same everywhere: after any join, check the total still matches the source.

## Limitations

- **Synthetic data.** The issues were planted when the data was generated (except that two of them were not on anyone's list). The method transfers; the £9,332 does not describe any real organisation.
- **Earlier parts include these rows.** Parts 1 and 2 count the duplicate (repair 430) and the -£150 cost as they are. Neither changes their October 2026 headlines: repair 430 was reported in March 2026 and closed in May 2026. Removing it would make the total 429 repairs and 395 completed.
- **The duplicate rule is strict.** It only catches exact copies. A copy with a typo in the cost would get through.
- **Averages are pulled by long jobs.** Turnaround is shown as a mean so the effect of repair 11 is easy to see. A real report should show the median or the share done within a set number of days alongside it.
- **Calendar days.** Target tests use calendar days. Real repair targets are often in working days.
- **The checks only find what they look for.** Ten rules is a start, not a guarantee.

## How to reproduce

1. Run `sql/01_setup_housingpractice.sql` in SSMS (F5). Check `SELECT COUNT(*) FROM dbo.Repairs;` returns 430.
2. Run `data_quality.sql` step by step in one window and compare each result to its EXPECT comment.
3. Optional: open [`data_quality.pbix`](data_quality.pbix) (Repairs and Contractors only, connects to `localhost\SQLEXPRESS`, needs a recent Power BI Desktop because it is saved in the enhanced report format, PBIR). A hidden third page holds the check visuals. Or build it yourself: load `Repairs` and `Contractors`, check the relationship above, add the columns and measures, and run the DAX queries at the bottom of the measures file in DAX query view.
