/* =====================================================================
   Two dates, one fact. How many repairs were completed this month?
   Database: HousingPractice (SYNTHETIC data, built for practice; not a real landlord).
   Build it first with sql/01_setup_housingpractice.sql.
   Run each step in order, in ONE query window (steps 4 to 6 share a temp table).
   Each step says what result to expect, and every EXPECT below is the real
   result from SQL Server 2022 on 10 Dec 2026.
   ===================================================================== */
USE HousingPractice;
GO

/* ---------- STEP 0. Confirm the two dates ----------
   EXPECT: 2 rows. reported_date DATE, IS_NULLABLE NO. completed_date DATE, IS_NULLABLE YES
   (NULL means the repair is still open). */
SELECT COLUMN_NAME, DATA_TYPE, IS_NULLABLE
FROM INFORMATION_SCHEMA.COLUMNS
WHERE TABLE_NAME = 'Repairs'
  AND COLUMN_NAME IN ('reported_date', 'completed_date')
ORDER BY ORDINAL_POSITION;

/* ---------- STEP 1. Profile both dates ----------
   EXPECT: total_repairs 430, completed 396, still_open 34, bad_order 1,
   closed_same_month 225, closed_later_month 171,
   first_completed 2024-04-17, last_completed 2026-10-30.
   171 of 396 completed repairs (43%) close in a LATER calendar month than the one
   they were reported in. That is why the choice of date matters.
   The 1 bad_order row (completed 5 days before it was reported) is a deliberate data
   quality issue. It is counted as completed below, but kept out of every average,
   because a negative number of days is not a real turnaround time. */
SELECT
    COUNT(*)                                                         AS total_repairs,
    COUNT(completed_date)                                            AS completed,
    SUM(CASE WHEN completed_date IS NULL THEN 1 ELSE 0 END)          AS still_open,
    SUM(CASE WHEN completed_date < reported_date THEN 1 ELSE 0 END)  AS bad_order,
    SUM(CASE WHEN EOMONTH(completed_date) =  EOMONTH(reported_date) THEN 1 ELSE 0 END) AS closed_same_month,
    SUM(CASE WHEN EOMONTH(completed_date) <> EOMONTH(reported_date) THEN 1 ELSE 0 END) AS closed_later_month,
    MIN(completed_date)                                              AS first_completed,
    MAX(completed_date)                                              AS last_completed
FROM dbo.Repairs;

/* ---------- STEP 2. The WRONG query ----------
   "Completed this month", grouped by the month the repair was REPORTED.
   This is what happens in Power BI when the only active relationship is
   DimDate -> Repairs[reported_date] and you count rows with a completed_date.
   It answers "of the repairs reported in this month, how many are closed by now?",
   which is a cohort question, not "how much work did we finish this month?".
   EXPECT: 31 rows. Last row 2026-10-31: completed_wrong 4, avg_days_wrong 5.5. */
SELECT
    EOMONTH(reported_date)        AS month_end,
    COUNT(completed_date)         AS completed_wrong,
    CAST(ROUND(AVG(CASE WHEN completed_date >= reported_date
                        THEN CAST(DATEDIFF(DAY, reported_date, completed_date) AS DECIMAL(9, 2)) END), 1)
         AS DECIMAL(5, 1))        AS avg_days_wrong
FROM dbo.Repairs
GROUP BY EOMONTH(reported_date)
ORDER BY month_end;

/* ---------- STEP 3. The RIGHT query ----------
   Group completions by the month they were COMPLETED.
   EXPECT: 31 rows, Apr 2024 to Oct 2026. Last row 2026-10-31: completed_right 12, avg_days_right 23.7. */
SELECT
    EOMONTH(completed_date)       AS month_end,
    COUNT(*)                      AS completed_right,
    CAST(ROUND(AVG(CASE WHEN completed_date >= reported_date
                        THEN CAST(DATEDIFF(DAY, reported_date, completed_date) AS DECIMAL(9, 2)) END), 1)
         AS DECIMAL(5, 1))        AS avg_days_right
FROM dbo.Repairs
WHERE completed_date IS NOT NULL
GROUP BY EOMONTH(completed_date)
ORDER BY month_end;

/* ---------- STEP 4. Side by side, one row per month ----------
   Builds #Monthly from DimDate so a month with no activity would still show as 0.
   You will see "Warning: Null value is eliminated by an aggregate". That is the
   bad_order row being kept out of the averages, as intended.
   EXPECT: 31 rows, 2024-04-30 to 2026-10-31.
     completed_wrong and completed_right differ in 28 of the 31 months
     (wrong is lower in 13, higher in 15).
     Last row 2026-10-31: reported 7, completed_wrong 4, completed_right 12,
     avg_days_wrong 5.5, avg_days_right 23.7.
     5.5 is the LOWEST avg_days_wrong of all 31 months (looks like the fastest month ever).
     23.7 is joint SECOND HIGHEST avg_days_right at one decimal place
     (Jan 2025 is also 23.7; only Mar 2025, 25.6, is higher).
   This is the result table and chart in the README. */
IF OBJECT_ID('tempdb..#Monthly') IS NOT NULL DROP TABLE #Monthly;

WITH MonthEnds AS (
    SELECT d.[date] AS month_end
    FROM dbo.DimDate AS d
    WHERE d.[date] = EOMONTH(d.[date])
      AND d.[date] >= (SELECT EOMONTH(MIN(reported_date)) FROM dbo.Repairs)
      AND d.[date] <= (SELECT EOMONTH(MAX(reported_date)) FROM dbo.Repairs)
),
ByReported AS (
    SELECT EOMONTH(reported_date) AS month_end,
           COUNT(*)               AS reported,
           COUNT(completed_date)  AS completed_wrong,
           AVG(CASE WHEN completed_date >= reported_date
                    THEN CAST(DATEDIFF(DAY, reported_date, completed_date) AS DECIMAL(9, 2)) END) AS avg_days_wrong
    FROM dbo.Repairs
    GROUP BY EOMONTH(reported_date)
),
ByCompleted AS (
    SELECT EOMONTH(completed_date) AS month_end,
           COUNT(*)                AS completed_right,
           AVG(CASE WHEN completed_date >= reported_date
                    THEN CAST(DATEDIFF(DAY, reported_date, completed_date) AS DECIMAL(9, 2)) END) AS avg_days_right
    FROM dbo.Repairs
    WHERE completed_date IS NOT NULL
    GROUP BY EOMONTH(completed_date)
)
SELECT
    m.month_end,
    ISNULL(r.reported, 0)                                  AS reported,
    ISNULL(r.completed_wrong, 0)                           AS completed_wrong,
    ISNULL(c.completed_right, 0)                           AS completed_right,
    CAST(ROUND(r.avg_days_wrong, 1) AS DECIMAL(5, 1))      AS avg_days_wrong,
    CAST(ROUND(c.avg_days_right, 1) AS DECIMAL(5, 1))      AS avg_days_right
INTO #Monthly
FROM MonthEnds AS m
LEFT JOIN ByReported  AS r ON r.month_end = m.month_end
LEFT JOIN ByCompleted AS c ON c.month_end = m.month_end;

SELECT * FROM #Monthly ORDER BY month_end;

/* ---------- STEP 5. The check that PASSES and hides the problem ----------
   Both methods count the same 396 repairs in total. A grand-total check says the
   wrong measure is fine. It only moves repairs into the wrong month.
   EXPECT: 1 row. total_wrong 396, total_right 396, months_different 28,
           months_wrong_lower 13, months_wrong_higher 15. */
SELECT
    SUM(completed_wrong)                                               AS total_wrong,
    SUM(completed_right)                                               AS total_right,
    SUM(CASE WHEN completed_wrong <> completed_right THEN 1 ELSE 0 END) AS months_different,
    SUM(CASE WHEN completed_wrong <  completed_right THEN 1 ELSE 0 END) AS months_wrong_lower,
    SUM(CASE WHEN completed_wrong >  completed_right THEN 1 ELSE 0 END) AS months_wrong_higher
FROM #Monthly;

/* ---------- STEP 6. The check that PROVES which one is right ----------
   Flow check: open at start of month + reported - completed = open at end of month.
   "Open at end" uses the point-in-time test from the backlog trap (part 1).
   The right completions balance in every month. The wrong ones do not.
   EXPECT (first SELECT): 1 row. months_right_balances 31, months_wrong_balances 3.
   EXPECT (second SELECT): 2026-10-31: open_start 39, reported 7, completed_right 12,
          open_end 34, open_end_implied_by_wrong 42.
   So the wrong report implies the backlog GREW from 39 to 42 in October.
   It actually FELL from 39 to 34. */
IF OBJECT_ID('tempdb..#Flow') IS NOT NULL DROP TABLE #Flow;

WITH OpenEnd AS (
    SELECT m.month_end,
           (SELECT COUNT(*) FROM dbo.Repairs AS r
             WHERE r.reported_date < DATEADD(DAY, 1, m.month_end)
               AND (r.completed_date IS NULL OR r.completed_date >= DATEADD(DAY, 1, m.month_end))) AS open_end
    FROM #Monthly AS m
)
SELECT
    m.month_end,
    LAG(o.open_end, 1, 0) OVER (ORDER BY m.month_end)                               AS open_start,
    m.reported,
    m.completed_wrong,
    m.completed_right,
    o.open_end,
    LAG(o.open_end, 1, 0) OVER (ORDER BY m.month_end) + m.reported - m.completed_wrong AS open_end_implied_by_wrong,
    LAG(o.open_end, 1, 0) OVER (ORDER BY m.month_end) + m.reported - m.completed_right AS open_end_implied_by_right
INTO #Flow
FROM #Monthly AS m
JOIN OpenEnd  AS o ON o.month_end = m.month_end;

SELECT
    SUM(CASE WHEN open_end_implied_by_right = open_end THEN 1 ELSE 0 END) AS months_right_balances,
    SUM(CASE WHEN open_end_implied_by_wrong = open_end THEN 1 ELSE 0 END) AS months_wrong_balances
FROM #Flow;

SELECT month_end, open_start, reported, completed_right, open_end, open_end_implied_by_wrong
FROM #Flow
WHERE month_end = '2026-10-31';

/* ---------- STEP 7. Look inside October 2026 ----------
   Why does the wrong average say 5.5 days when the right one says 23.7?
   EXPECT (first SELECT): 12 rows, the repairs completed in October 2026.
     Reported in Aug 2026: 3, Sep 2026: 5, Oct 2026: 4. days_to_complete adds up to 284
     (284 / 12 = 23.7). The longest is repair 389, reported 2026-08-04, 67 days.
   EXPECT (second SELECT): 7 rows, the repairs reported in October 2026.
     4 completed (6, 6, 8 and 2 days: 22 / 4 = 5.5) and 3 still open (130, 250, 375).
   The wrong average only sees repairs that were both reported AND finished inside
   a few weeks, so the latest month always looks fast. The slow ones have not
   finished yet, so they are not in the average at all. */
SELECT repair_id, priority, reported_date, completed_date,
       DATEDIFF(DAY, reported_date, completed_date) AS days_to_complete
FROM dbo.Repairs
WHERE completed_date >= '2026-10-01' AND completed_date < '2026-11-01'
ORDER BY reported_date;

SELECT repair_id, priority, reported_date, completed_date,
       DATEDIFF(DAY, reported_date, completed_date) AS days_to_complete
FROM dbo.Repairs
WHERE reported_date >= '2026-10-01' AND reported_date < '2026-11-01'
ORDER BY reported_date;
