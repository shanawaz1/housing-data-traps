# Who is behind the number? Contractors on emergency repairs

**Question:** How many contractors stand behind each type of emergency repair, and what does the usual Power BI count say?
**Data:** HousingPractice, a synthetic housing repairs database (430 repairs, 38 of them emergencies, 8 contractors, Apr 2024 to Oct 2026). Not a real landlord.
**Result:** The usual count says **8 contractors** behind every type of emergency. In fact every type rests on **1 active contractor**. For plumbing, one question gets four answers (8, 3, 2 and 1), and **3 of the 6** assigned plumbing emergencies went to a contractor marked inactive.

> **Synthetic data.** Every number here comes from a database generated for practice. None of it describes a real landlord, tenant or contractor.

> **Checked:** every SQL result below was confirmed on SQL Server, and the Power BI measures match it in Power BI Desktop (10 Dec 2026).

## The question

A repairs manager wants to know who stands behind emergency repairs. If one contractor goes bust, stops answering the phone or is taken off the list, which types of emergency have no one else? The obvious Power BI build is a matrix with the repair type on rows and a count of contractors as the value.

## Why the usual count is wrong

`Repairs[category]` and `Repairs[priority]` live on the repairs table. The relationship runs one way, from `Contractors` to `Repairs`. So a filter on the repair type never reaches the contractor list, and `COUNTROWS(Contractors)` returns the whole list, 8, on every row.

It survives testing because it is right at the top. Every contractor has done at least one repair of every priority, so "contractors on emergency repairs" really is 8. It only breaks one level down, and one level down is where the decision is made.

The common fix is to count IDs on the repairs table instead: `DISTINCTCOUNT(Repairs[contractor_id])`. Filters now apply, but `DISTINCTCOUNT` counts a blank as a value. Repair 127, a plumbing emergency with no contractor (from [part 3](../03-data-quality/)), becomes a third plumbing contractor. Across all emergencies the count is 9, from a list of 8.

## Data

- Database: HousingPractice, built by [`../sql/01_setup_housingpractice.sql`](../sql/01_setup_housingpractice.sql). Runs on SQL Server 2019 or later, including the free Express edition. `STRING_AGG` in step 2 needs SQL Server 2017 or later.
- Tables used: `Repairs` (430 rows, 38 with priority Emergency and a 1-day target) and `Contractors` (8 rows: one per trade, two for plumbing, one marked `is_active = 0`).
- `Contractors` has no start or end date. `is_active` is a flag with no history.

## Model (Power BI)

- Same as part 3: `Repairs` and `Contractors` only.
- `Contractors[contractor_id]` to `Repairs[contractor_id]`: one to many, **single direction. Leave it that way.** Setting it to "Both" in the model would change every measure, and in a bigger model (with a date table and more fact tables) it creates more than one filter path and ambiguous results.
- `CROSSFILTER` turns on the other direction inside one measure only.

## Queries and measures

[`who_is_behind.sql`](who_is_behind.sql) runs in order, in one query window. Each step states the result you should get.

| Step | What it does | Expected result |
|---|---|---|
| 0 | The contractor list | 8 contractors, 7 trades, Contractor 08 (Plumbing) marked inactive |
| 1 | Four counts by priority | Usual 8, repairs table 9, did the work 8, still active 7, on every priority |
| 2 | Four counts by emergency type, with names | Usual 8 on every row; did the work 1 everywhere except plumbing (2); still active 1 everywhere |
| 3 | The 7 plumbing emergencies | 3 to Contractor 08 (inactive), 3 to Contractor 02, 1 with no contractor (open 614 days) |
| 4 | Who did the 38 emergencies | Contractor 01 (Heating) 13, a third of them |
| 5 | Last job per contractor | Contractor 08's last job, 17 Aug 2026, is a week older than active Contractor 05's |

[`who_is_behind_measures.dax`](who_is_behind_measures.dax) has the measures and four DAX queries to check them against the SQL:

| Measure | How it counts | Plumbing emergencies |
|---|---|---|
| `Contractors (Usual)` | `COUNTROWS(Contractors)` | 8 |
| `Contractors (Repairs Table)` | `DISTINCTCOUNT(Repairs[contractor_id])` | 3 |
| `Contractors Used (No Blank)` | `DISTINCTCOUNTNOBLANK(Repairs[contractor_id])` | 2 |
| `Contractors Used` | `COUNTROWS(Contractors)` with `CROSSFILTER(..., BOTH)` | 2 |
| `Active Contractors Used` | the above, keeping only `is_active = TRUE` | 1 |
| `Contractors Behind` | the names, with `CROSSFILTER` | Contractor 02 (Plumbing), Contractor 08 (Plumbing) (inactive) |

### CROSSFILTER or count on the fact table?

For a plain count, counting on the fact table with `DISTINCTCOUNTNOBLANK` is simpler and gives the same answer. `CROSSFILTER` earns its place when the question needs something only the contractor table has: whether they are still active, their names, their hourly rate. "How many contractors did plumbing emergencies" is a fact-table question. "Who are they, and are they still on our books" is a contractor-table question, and that is the one a manager actually asks.

## Result

![Power BI page. Headline: Plumbing emergencies: the report says 8 contractors. Only 1 active one is behind them. Cards: 1 active contractor vs 8 in the usual Power BI count; 3 of 6 emergencies sent to a contractor now inactive. Bar chart of four ways to count the contractors behind 7 plumbing emergencies: count the contractor list 8, count IDs on the repairs table 3, CROSSFILTER did the work 2, still marked active 1. Synthetic data.](images/who_is_behind_dashboard.png)

*Built in Power BI Desktop with the measures in this folder. The four bars use a small disconnected label table and one SWITCH measure. Synthetic data.*

![Power BI table titled 'Every type of emergency rests on one active contractor. The usual count says 8 for all of them.' One row per emergency type with repairs, usual count, did the work, still active and who did the work. The usual count is 8 on every row; still active is 1 on every row. Plumbing shaded: 7 repairs, 8, 2, 1, Contractor 02 and Contractor 08 (inactive). All emergencies: 38, 8, 8, 7. Notes: the usual count never moves; counting IDs on the repairs table gives 9 out of 8; Contractor 08, now marked inactive, took 3 of 6 plumbing emergencies. Synthetic data.](images/who_is_behind_by_type.png)

*The counts for every emergency type. Same logic as SQL step 2.*

- **The usual count says 8 contractors stand behind every type of emergency.** Every type actually rests on one active contractor.
- **Plumbing gets four answers to one question.** 8 (the whole list), 3 (two contractors plus a blank), 2 (who did the work), 1 (who is still marked active).
- **3 of the 6 assigned plumbing emergencies went to Contractor 08, now marked inactive.** That includes the two most recent, in March and August 2026. The active plumbing contractor's last emergency was August 2025.
- **The blank fooled the count twice.** `DISTINCTCOUNT` counted repair 127's blank ID as a third plumbing contractor. Then `Contractors[is_active] = FALSE()` counted it as inactive, because in DAX `BLANK() = FALSE()` is true: the card showed 4 of 6 until the measure used `==`, which treats blank and FALSE as different.
- **One contractor did a third of all emergencies.** Contractor 01 (Heating) did all 13 heating emergencies, 13 of 38 overall.
- **The flag cannot be checked.** Contractor 08's last job (17 Aug 2026) is a week older than active Contractor 05's (24 Aug 2026). Either it left in the last 10 weeks of the data or the flag is wrong. With no end date, the data cannot say which.
- **A question, not a verdict.** On plumbing emergencies, the active contractor averaged 20.3 days against a 1-day target (1 of 3 within target), the inactive one 4.3 days (2 of 3). Three jobs each is far too few to judge a contractor on. It is the question to ask before relying on one firm for every plumbing emergency.

## What to do with it

- **Ask the contract owner** whether Contractor 08 is really off the list. If it is, plumbing emergencies rest on one contractor whose recent emergency record is the weaker of the two.
- **Ask for dates, not flags.** A start and end date on the contractor table would answer "who was on the list when this repair was raised" instead of "who is on it today".
- **Check cover for the trade with the most emergencies.** Heating had 13 of 38, all to one contractor.

## Spot the same problem elsewhere

- **Ecommerce:** "suppliers per product category", with category on the sales table. Every category shows the full supplier list. Counting supplier IDs on the sales table instead counts the orders with no supplier as one more supplier.
- **Warehouse:** "pickers per shift", with shift on the picks table. Every shift shows the whole staff list. The picker flagged as a leaver may still be the one doing the night shift.
- **Finance:** "cost centres per project". Same shape: a dimension count sliced by a column on the fact table.

The test is the same everywhere: if a count of a dimension never changes when you slice it, the filter is not reaching it.

## Limitations

- **Synthetic data.** The data has one contractor per trade (two for plumbing), so "one active contractor per type" is partly how it was built. The method transfers; the numbers do not describe any real organisation.
- **Small numbers.** 38 emergencies over 31 months, 7 of them plumbing. Enough to show the trap, not enough to rank contractors.
- **Calendar days.** Targets are stored as whole days and tested in calendar days. Real emergency targets may be set differently.
- **`is_active` is today's flag.** It is applied to repairs from 2024, when the contractor may well have been active.
- **Earlier parts' issues are not touched.** The duplicate (repair 430), negative cost (repair 21) and completed-before-reported (repair 11) rows from part 3 are all routine or urgent, so none of them is in the emergency figures.

## How to reproduce

1. Run `sql/01_setup_housingpractice.sql` in SSMS (F5). Check `SELECT COUNT(*) FROM dbo.Repairs;` returns 430.
2. Run `who_is_behind.sql` step by step in one window and compare each result to its EXPECT comment.
3. Optional: open [`who_is_behind.pbix`](who_is_behind.pbix) (Repairs and Contractors only, connects to `localhost\SQLEXPRESS`, needs a recent Power BI Desktop because it is saved in the enhanced report format, PBIR). Or build it yourself: open the part 3 model, add the measures, and run the four DAX queries at the bottom of the measures file in DAX query view. The bar chart on page 1 also needs the `Count Method` label table and the `Contractor Count by Method` measure (a `SWITCH` over the four counts).
