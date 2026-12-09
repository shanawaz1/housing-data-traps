/* =====================================================================
   The backlog trap. How many repairs are really open at month end?
   Database: HousingPractice (SYNTHETIC data, built for practice; not a real landlord).
   Build it first with sql/01_setup_housingpractice.sql.
   Run each step in order in SSMS. Each step says what result to expect, and
   every EXPECT below is the real result from SQL Server 2022 on 9 Dec 2026.
   ===================================================================== */
USE HousingPractice;
GO

/* ---------- STEP 0. Confirm the schema before writing any logic ----------
   EXPECT: 10 rows for Repairs (repair_id, property_id, contractor_id, category, priority,
   reported_date, completed_date, target_days, cost, is_hazard) and 7 for DimDate. Both repair dates are DATE.
   If you adapt this to a DATETIME column, the month-end comparisons below
   already use "< day after month end", so a time part cannot drop same-day rows. */
SELECT TABLE_NAME, COLUMN_NAME, DATA_TYPE, IS_NULLABLE
FROM INFORMATION_SCHEMA.COLUMNS
WHERE TABLE_NAME IN ('Repairs', 'DimDate')
ORDER BY TABLE_NAME, ORDINAL_POSITION;

/* ---------- STEP 1. Profile the dates before trusting any count ----------
   EXPECT: total_repairs 430, still_open_today 34, bad_order 1,
   first_reported 2024-04-05, last_reported 2026-10-25, last_completed 2026-10-30.
   The 1 bad_order row (completed before it was reported) is a deliberate data quality
   issue. It has a completed_date, so it is never open in either query and cannot
   change any backlog count. */
SELECT
    COUNT(*)                                                   AS total_repairs,
    SUM(CASE WHEN completed_date IS NULL THEN 1 ELSE 0 END)    AS still_open_today,
    SUM(CASE WHEN completed_date < reported_date THEN 1 ELSE 0 END) AS bad_order,
    MIN(reported_date)  AS first_reported,
    MAX(reported_date)  AS last_reported,
    MAX(completed_date) AS last_completed
FROM dbo.Repairs;

/* ---------- STEP 2. The WRONG query (the one most people write) ----------
   Groups open repairs by the month they were REPORTED.
   It answers "which months' repairs are still open TODAY", not
   "how many were open at the end of each month". */
SELECT
    EOMONTH(reported_date) AS month_end,
    COUNT(*)               AS open_wrong
FROM dbo.Repairs
WHERE completed_date IS NULL
GROUP BY EOMONTH(reported_date)
ORDER BY month_end;

/* ---------- STEP 3. The RIGHT query ----------
   A repair is open at month end if it was reported on or before that day
   AND it was not completed by that day (still open, or completed later). */
WITH MonthEnds AS (
    SELECT d.[date] AS month_end
    FROM dbo.DimDate AS d
    WHERE d.[date] = EOMONTH(d.[date])
      AND d.[date] >= (SELECT EOMONTH(MIN(reported_date)) FROM dbo.Repairs)
      AND d.[date] <= (SELECT EOMONTH(MAX(reported_date)) FROM dbo.Repairs)
)
SELECT
    m.month_end,
    COUNT(r.repair_id) AS open_right
FROM MonthEnds AS m
LEFT JOIN dbo.Repairs AS r
       ON r.reported_date < DATEADD(DAY, 1, m.month_end)
      AND (r.completed_date IS NULL OR r.completed_date >= DATEADD(DAY, 1, m.month_end))
GROUP BY m.month_end
ORDER BY m.month_end;

/* ---------- STEP 4. Side by side, plus WHERE the gap comes from ----------
   gap = open_right - open_wrong, split into two causes:
     closed_later  = reported in that month, open at month end, completed AFTER it
     carried_over  = reported in an EARLIER month, still open at month end
   EXPECT: open_wrong <= open_right on every row (the wrong query can only undercount,
           because every row it counts is also open at month end).
   EXPECT: 31 rows, 30 Apr 2024 to 31 Oct 2026. gap = gap_closed_later + gap_carried_over
           on every row. Last row: open_right 34, open_wrong 3, gap 31 (0 closed later,
           31 carried over). open_wrong is 0 to 4 in every month while open_right climbs
           from 3 to a peak of 39 (Aug and Sep 2026). open_wrong summed over all 31 rows
           is 34, the same as still_open_today in STEP 1.
   This is the result table and chart in the README. */
WITH MonthEnds AS (
    SELECT d.[date] AS month_end, DATEADD(DAY, 1, d.[date]) AS next_day,
           DATEFROMPARTS(YEAR(d.[date]), MONTH(d.[date]), 1) AS month_start
    FROM dbo.DimDate AS d
    WHERE d.[date] = EOMONTH(d.[date])
      AND d.[date] >= (SELECT EOMONTH(MIN(reported_date)) FROM dbo.Repairs)
      AND d.[date] <= (SELECT EOMONTH(MAX(reported_date)) FROM dbo.Repairs)
),
Classified AS (
    SELECT
        m.month_end,
        r.repair_id,
        CASE WHEN r.reported_date >= m.month_start AND r.completed_date IS NULL THEN 1 ELSE 0 END AS is_wrong_count,
        CASE WHEN r.reported_date >= m.month_start AND r.completed_date IS NOT NULL THEN 1 ELSE 0 END AS is_closed_later,
        CASE WHEN r.reported_date <  m.month_start THEN 1 ELSE 0 END AS is_carried_over
    FROM MonthEnds AS m
    LEFT JOIN dbo.Repairs AS r
           ON r.reported_date < m.next_day
          AND (r.completed_date IS NULL OR r.completed_date >= m.next_day)
)
SELECT
    month_end,
    COUNT(repair_id)          AS open_right,
    SUM(is_wrong_count)       AS open_wrong,
    COUNT(repair_id) - SUM(is_wrong_count) AS gap,
    SUM(is_closed_later)      AS gap_closed_later,
    SUM(is_carried_over)      AS gap_carried_over
FROM Classified
GROUP BY month_end
ORDER BY month_end;

/* ---------- STEP 5. Reconciliation: prove steps 2, 3 and 4 agree ----------
   EXPECT: 0 rows. Any row returned means one of the queries is wrong. */
WITH W AS (
    SELECT EOMONTH(reported_date) AS month_end, COUNT(*) AS open_wrong
    FROM dbo.Repairs WHERE completed_date IS NULL
    GROUP BY EOMONTH(reported_date)
),
MonthEnds AS (
    SELECT d.[date] AS month_end FROM dbo.DimDate AS d
    WHERE d.[date] = EOMONTH(d.[date])
      AND d.[date] >= (SELECT EOMONTH(MIN(reported_date)) FROM dbo.Repairs)
      AND d.[date] <= (SELECT EOMONTH(MAX(reported_date)) FROM dbo.Repairs)
),
R AS (
    SELECT m.month_end, COUNT(r.repair_id) AS open_right,
           SUM(CASE WHEN r.reported_date >= DATEFROMPARTS(YEAR(m.month_end), MONTH(m.month_end), 1)
                     AND r.completed_date IS NULL THEN 1 ELSE 0 END) AS wrong_inside_right
    FROM MonthEnds AS m
    LEFT JOIN dbo.Repairs AS r
           ON r.reported_date < DATEADD(DAY, 1, m.month_end)
          AND (r.completed_date IS NULL OR r.completed_date >= DATEADD(DAY, 1, m.month_end))
    GROUP BY m.month_end
)
SELECT R.month_end, ISNULL(W.open_wrong, 0) AS open_wrong, R.wrong_inside_right, R.open_right
FROM R LEFT JOIN W ON W.month_end = R.month_end
WHERE ISNULL(W.open_wrong, 0) <> R.wrong_inside_right
   OR ISNULL(W.open_wrong, 0) >  R.open_right;

/* ---------- STEP 6. Sanity check on the last month ----------
   If no repair was completed after the last month end, the right count for the
   last month must equal everything still open today.
   EXPECT: last_month_right = still_open_today from STEP 1,
           unless completed_after_last_month_end > 0 (then they differ by exactly that number). */
DECLARE @last_me DATE = (SELECT EOMONTH(MAX(reported_date)) FROM dbo.Repairs);
SELECT
    @last_me AS last_month_end,
    (SELECT COUNT(*) FROM dbo.Repairs
      WHERE reported_date < DATEADD(DAY, 1, @last_me)
        AND (completed_date IS NULL OR completed_date >= DATEADD(DAY, 1, @last_me))) AS last_month_right,
    (SELECT COUNT(*) FROM dbo.Repairs WHERE completed_date IS NULL)                  AS still_open_today,
    (SELECT COUNT(*) FROM dbo.Repairs WHERE completed_date >= DATEADD(DAY, 1, @last_me)) AS completed_after_last_month_end;

/* ---------- STEP 7 (optional). How much of the right backlog is overdue? ----------
   Uses target_days. ASSUMES target_days is calendar days from reported_date
   (1, 7 or 28 days for Emergency, Urgent and Routine in this dataset). A repair is overdue at month end if it is open then and
   reported_date + target_days is before the month end.
   EXPECT: 31 rows. open_right matches STEP 4 on every row and overdue_at_month_end
   never exceeds it. Last row (31 Oct 2026): open_right 34, overdue 32, hazards 4. */
WITH MonthEnds AS (
    SELECT d.[date] AS month_end, DATEADD(DAY, 1, d.[date]) AS next_day
    FROM dbo.DimDate AS d
    WHERE d.[date] = EOMONTH(d.[date])
      AND d.[date] >= (SELECT EOMONTH(MIN(reported_date)) FROM dbo.Repairs)
      AND d.[date] <= (SELECT EOMONTH(MAX(reported_date)) FROM dbo.Repairs)
)
SELECT
    m.month_end,
    COUNT(r.repair_id) AS open_right,
    SUM(CASE WHEN DATEADD(DAY, r.target_days, r.reported_date) < m.month_end THEN 1 ELSE 0 END) AS overdue_at_month_end,
    SUM(CASE WHEN r.is_hazard = 1 THEN 1 ELSE 0 END) AS hazard_open_at_month_end
FROM MonthEnds AS m
LEFT JOIN dbo.Repairs AS r
       ON r.reported_date < m.next_day
      AND (r.completed_date IS NULL OR r.completed_date >= m.next_day)
GROUP BY m.month_end
ORDER BY m.month_end;
