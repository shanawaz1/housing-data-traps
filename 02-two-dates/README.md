# Two dates, one fact: how many repairs were completed this month?

**Question:** How many repairs did the team complete each month, and how fast, when every repair has two dates (reported and completed)?
**Data:** HousingPractice, a synthetic housing repairs database (430 repairs, Apr 2024 to Oct 2026). Not a real landlord.
**Result:** In October 2026 the team completed **12** repairs at an average of **23.7** days. The usual report showed **4** completed at **5.5** days, the fastest month on record. The report is wrong in 28 of 31 months.

> **Synthetic data.** Every number here comes from a database generated for practice. None of it describes a real landlord, tenant or contractor.

> **Checked:** every SQL result below was confirmed on SQL Server 2022, and every measure matches it in all 31 months in Power BI Desktop (10 Dec 2026).

## The question

A repairs manager asks two things every month: how many repairs did we complete, and how long did they take? Both answers go into the board report.

Every repair has two dates: the day it was **reported** and the day it was **completed**. In this data, 171 of the 396 completed repairs (43%) were finished in a later month than the one they were reported in. So "this month" means something different depending on which date you group by.

## Why the usual report is wrong

In Power BI the date table can only have one active relationship to the repairs table, and it is usually `reported_date`. A measure that counts repairs with a completion date then gets grouped by the month each repair was **reported**, not the month it was finished. It answers "of the repairs reported in October, how many are closed by now?" That is a fair question, but it is not "how much work did we finish in October?"

It goes wrong in two ways:

- **Counts land in the wrong month.** A repair reported on 4 Aug and fixed on 10 Oct counts as August work.
- **The latest month always looks fast.** Only repairs that were reported *and* finished within a few weeks can be in it. The slow ones have not finished yet, so they are left out of the average. October looks like the fastest month on record for that reason alone.

The grand total does not catch it. Both methods count the same 396 completed repairs overall. The wrong one just puts them in the wrong months.

## Data

- Database: HousingPractice, built by [`../sql/01_setup_housingpractice.sql`](../sql/01_setup_housingpractice.sql). Runs on SQL Server 2019 or later, including the free Express edition.
- Table used: `Repairs` (430 rows): `reported_date` (never NULL) and `completed_date` (NULL while open, 34 open). Plus `DimDate` for the list of months.
- Completion dates run from 17 Apr 2024 to 30 Oct 2026.
- One repair was completed 5 days before it was reported. It is a deliberate data quality issue kept for a later part. It counts as completed, but it is kept out of every average, because a negative turnaround is not real.

## Model (Power BI)

- `DimDate[date]` to `Repairs[reported_date]`: **active**.
- `DimDate[date]` to `Repairs[completed_date]`: **inactive**.
- Completion measures switch on the inactive relationship with `USERELATIONSHIP`, only inside that calculation. Everything else keeps using the reported date.

Why not make the completed date relationship active instead? Then every "reported" measure breaks in the same way. One date table, one active path, and the measure chooses the date it needs.

## Queries and measures

[`two_dates.sql`](two_dates.sql) runs in order, in one query window. Each step states the result you should get.

| Step | What it does | Expected result |
|---|---|---|
| 0 | Confirms both date columns | Both `date`; only `completed_date` allows NULL |
| 1 | Profiles both dates | 430 repairs, 396 completed, 34 open, 1 bad-order row, 171 closed in a later month |
| 2 | The wrong query, grouped by month reported | Oct 2026: 4 completed, 5.5 days |
| 3 | The right query, grouped by month completed | Oct 2026: 12 completed, 23.7 days |
| 4 | Both side by side | 31 rows, table below; counts differ in 28 months |
| 5 | Grand-total check (passes, proves nothing) | 396 and 396 |
| 6 | Flow check: open at start + reported - completed = open at end | Right balances in 31 of 31 months, wrong in 3 |
| 7 | The repairs behind October's numbers | 12 completed in Oct (sum 284 days); 7 reported in Oct (4 done, 3 open) |

[`two_dates_measures.dax`](two_dates_measures.dax) has the same logic as Power BI measures: `Repairs Reported`, `Repairs Completed (Wrong)`, `Repairs Completed`, `Avg Days to Complete (Wrong)`, `Avg Days to Complete` and `Completed Gap`. Checked in Power BI Desktop on 10 Dec 2026: reported, both completed counts and both averages match SQL step 4 in every one of the 31 months.

## Result

![Power BI page. Headline: October: the team completed 12 repairs, the usual report said 4. Line chart of repairs completed per month, Apr 2024 to Oct 2026, counted by month completed and by month reported. Cards for October 2026: actually completed 12 vs 4 shown by the usual report; average days 23.7 vs 5.5; 7 reported; 8 missing from the report. Synthetic data.](images/two_dates_dashboard.png)

*Built in Power BI Desktop with the measures in this folder. Synthetic data.*

![Table of the 12 repairs completed in October 2026. 8 were reported in August or September and took 8 to 67 days; they are shaded as left out of the usual report. The 4 it counts took 2 to 8 days. Synthetic data.](images/two_dates_october_repairs.png)

*Why the usual report says 5.5 days: it only sees the 4 repairs reported and finished inside October. Same rows as SQL step 7.*

- **October 2026:** 12 repairs completed, not 4. Average 23.7 days, not 5.5.
- The wrong average made October look like the **fastest** of 31 months. By completion month it was one of the **three slowest**.
- The wrong count is off in **28 of 31** months: too low in 13, too high in 15. It is not a steady bias you can adjust for.
- **The flow check proves which is right.** The backlog was 39 at the end of September. 7 repairs were reported in October and 12 completed, leaving 34, which matches the month-end backlog from part 1. The wrong count implies the backlog grew to 42. It actually fell to 34.

Full step 4 and step 6 output (SQL Server 2022, 10 Dec 2026):

| Month | Reported | Completed (by month reported) | Completed (by month completed) | Avg days (by month reported) | Avg days (by month completed) | Open at start | Open at end | Open at end implied by the wrong count |
|---|---|---|---|---|---|---|---|---|
| Apr 2024 | 8 | 8 | 5 | 20.8 | 10.8 | 0 | 3 | 0 |
| May 2024 | 20 | 18 | 14 | 16.3 | 10.9 | 3 | 9 | 5 |
| Jun 2024 | 12 | 11 | 11 | 14.5 | 14.8 | 9 | 10 | 10 |
| Jul 2024 | 7 | 7 | 10 | 16.9 | 21.8 | 10 | 7 | 10 |
| Aug 2024 | 16 | 15 | 11 | 18.0 | 10.9 | 7 | 12 | 8 |
| Sep 2024 | 13 | 12 | 16 | 11.8 | 19.6 | 12 | 9 | 13 |
| Oct 2024 | 17 | 16 | 15 | 12.4 | 14.3 | 9 | 11 | 10 |
| Nov 2024 | 15 | 14 | 11 | 21.7 | 10.9 | 11 | 15 | 12 |
| Dec 2024 | 17 | 13 | 12 | 13.0 | 14.8 | 15 | 20 | 19 |
| Jan 2025 | 7 | 7 | 11 | 29.9 | 23.7 | 20 | 16 | 20 |
| Feb 2025 | 19 | 17 | 9 | 24.7 | 16.8 | 16 | 26 | 18 |
| Mar 2025 | 11 | 9 | 17 | 16.7 | 25.6 | 26 | 20 | 28 |
| Apr 2025 | 14 | 12 | 12 | 8.2 | 13.8 | 20 | 22 | 22 |
| May 2025 | 12 | 12 | 10 | 15.8 | 16.6 | 22 | 24 | 22 |
| Jun 2025 | 16 | 15 | 14 | 16.2 | 9.1 | 24 | 26 | 25 |
| Jul 2025 | 19 | 18 | 16 | 12.4 | 12.5 | 26 | 29 | 27 |
| Aug 2025 | 16 | 13 | 15 | 20.8 | 19.5 | 29 | 30 | 32 |
| Sep 2025 | 18 | 18 | 14 | 17.9 | 10.1 | 30 | 34 | 30 |
| Oct 2025 | 21 | 21 | 25 | 15.0 | 20.7 | 34 | 30 | 34 |
| Nov 2025 | 14 | 14 | 15 | 12.5 | 16.3 | 30 | 29 | 30 |
| Dec 2025 | 11 | 9 | 12 | 15.6 | 19.3 | 29 | 28 | 31 |
| Jan 2026 | 18 | 18 | 14 | 19.3 | 13.0 | 28 | 32 | 28 |
| Feb 2026 | 12 | 10 | 12 | 15.6 | 19.9 | 32 | 32 | 34 |
| Mar 2026 | 14 | 14 | 12 | 17.4 | 13.3 | 32 | 34 | 32 |
| Apr 2026 | 12 | 11 | 13 | 10.4 | 14.7 | 34 | 33 | 35 |
| May 2026 | 10 | 10 | 10 | 19.0 | 20.7 | 33 | 33 | 33 |
| Jun 2026 | 13 | 11 | 12 | 9.4 | 17.3 | 33 | 34 | 35 |
| Jul 2026 | 13 | 13 | 12 | 12.2 | 9.8 | 34 | 35 | 34 |
| Aug 2026 | 18 | 17 | 14 | 18.9 | 6.9 | 35 | 39 | 36 |
| Sep 2026 | 10 | 9 | 10 | 13.7 | 20.2 | 39 | 39 | 40 |
| Oct 2026 | 7 | 4 | 12 | 5.5 | 23.7 | 39 | 34 | 42 |

## Spot the same trap elsewhere

Any record with two dates has it:

- **Ecommerce:** orders placed vs orders shipped. Group "shipped" by order date and the latest week always looks like it shipped fast.
- **Warehouse:** orders received vs orders dispatched, or goods in vs put away.
- **Housing complaints:** received vs responded. "Responded on time this month" grouped by received date hides the slow responses still in progress.

The test: if a measure is about something that **happened** in a period (completed, shipped, paid, responded), group it by the date it happened.

## Limitations

- **Synthetic data.** The size of the gap depends on how this dataset was generated. The method transfers; the 12 vs 4 does not describe any real organisation.
- **The reported-month view is not useless.** Grouping by month reported is a valid cohort view ("how did the repairs reported in March get on?"), as long as it is labelled that way and recent months are marked as still in progress.
- **Averages are pulled by long jobs.** October's 23.7 days includes two routine repairs that took 67 and 51 days. The median of the 12 is 10.5 days (step 7 lists all 12). A real report should show the median or a time band alongside the mean.
- **Calendar days.** Days to complete are calendar days. Real repair targets are often in working days.

## How to reproduce

1. Run `sql/01_setup_housingpractice.sql` in SSMS (F5). Check `SELECT COUNT(*) FROM dbo.Repairs;` returns 430.
2. Run `two_dates.sql` step by step in one window and compare each result to its EXPECT comment.
3. Optional: open [`two_dates.pbix`](two_dates.pbix) (Repairs and DimDate only, connects to `localhost\SQLEXPRESS`, needs a recent Power BI Desktop because it is saved in the enhanced report format, PBIR). Or build it yourself: load `Repairs` and `DimDate`, set the two relationships above (one active, one inactive) and add the measures.
