/* =====================================================================
   Data quality. Who did the work, and does the report know?
   Database: HousingPractice (SYNTHETIC data, built for practice; not a real landlord).
   Build it first with sql/01_setup_housingpractice.sql.
   Run each step in order, in ONE query window. Each step says what result to expect.
   Every EXPECT was computed from the setup script on 10 Dec 2026.
   STATUS: NOT YET RUN ON SQL SERVER. Replace this line once the results are confirmed.
   ===================================================================== */
USE HousingPractice;
GO

/* ---------- STEP 0. Can a repair exist without a contractor? ----------
   EXPECT: 2 rows. contractor_id int, IS_NULLABLE YES. cost decimal, IS_NULLABLE YES.
   contractor_id allows NULL, so the database itself does not stop a repair being
   saved with nobody against it. The foreign key only checks the IDs that are filled in. */
SELECT COLUMN_NAME, DATA_TYPE, IS_NULLABLE
FROM INFORMATION_SCHEMA.COLUMNS
WHERE TABLE_NAME = 'Repairs'
  AND COLUMN_NAME IN ('contractor_id', 'cost')
ORDER BY ORDINAL_POSITION;

/* ---------- STEP 1. Profile ----------
   EXPECT: 1 row.
     total_repairs 430, no_contractor 18, no_contractor_completed 15, no_contractor_open 3,
     bad_order 1, total_spend 210885.55, spend_no_contractor 9332.30.
   18 repairs (4.2%) have no contractor. 15 of them are finished and cost 9,332.30,
   so money was spent and nobody on record did the work. 3 are still open with nobody
   assigned. Cost is only filled in once a repair is completed, so open repairs add 0. */
SELECT
    COUNT(*)                                                                    AS total_repairs,
    SUM(CASE WHEN contractor_id IS NULL THEN 1 ELSE 0 END)                      AS no_contractor,
    SUM(CASE WHEN contractor_id IS NULL AND completed_date IS NOT NULL THEN 1 ELSE 0 END) AS no_contractor_completed,
    SUM(CASE WHEN contractor_id IS NULL AND completed_date IS NULL     THEN 1 ELSE 0 END) AS no_contractor_open,
    SUM(CASE WHEN completed_date < reported_date THEN 1 ELSE 0 END)             AS bad_order,
    SUM(cost)                                                                   AS total_spend,
    SUM(CASE WHEN contractor_id IS NULL THEN cost END)                          AS spend_no_contractor
FROM dbo.Repairs;

/* ---------- STEP 2. The USUAL report: spend by contractor ----------
   An INNER JOIN to get the contractor's name. It runs with no error and no warning.
   EXPECT: 8 rows, largest spend first:
     Contractor 04 (Damp and Mould)  79  67950.68
     Contractor 01 (Heating)         83  27742.02
     Contractor 06 (Joinery)         64  25227.43
     Contractor 02 (Plumbing)        64  24307.60
     Contractor 05 (Roofing)         29  24177.79
     Contractor 03 (Electrical)      46  14622.19
     Contractor 07 (Windows)         32  11170.68
     Contractor 08 (Plumbing)        15   6354.86
   Repairs add up to 412, spend to 201553.25. The 18 repairs with no contractor
   have nothing to join to, so INNER JOIN drops them. */
SELECT
    c.name           AS contractor,
    COUNT(*)         AS repairs,
    SUM(r.cost)      AS spend
FROM dbo.Repairs AS r
INNER JOIN dbo.Contractors AS c ON c.contractor_id = r.contractor_id
GROUP BY c.name
ORDER BY spend DESC;

/* ---------- STEP 3. The check that catches it: reconcile back to the source ----------
   Compare the report's totals with the Repairs table's own totals.
   EXPECT: 1 row. repairs_source 430, repairs_report 412, repairs_missing 18,
           spend_source 210885.55, spend_report 201553.25, spend_missing 9332.30.
   Any join can lose rows. The only way to know is to compare the total after the
   join with the total before it. Two numbers, one subtraction. */
SELECT
    s.repairs_source,
    j.repairs_report,
    s.repairs_source - j.repairs_report AS repairs_missing,
    s.spend_source,
    j.spend_report,
    s.spend_source - j.spend_report     AS spend_missing
FROM (SELECT COUNT(*) AS repairs_source, SUM(cost) AS spend_source FROM dbo.Repairs) AS s
CROSS JOIN (
    SELECT COUNT(*) AS repairs_report, SUM(r.cost) AS spend_report
    FROM dbo.Repairs AS r
    INNER JOIN dbo.Contractors AS c ON c.contractor_id = r.contractor_id
) AS j;

/* ---------- STEP 4. The fix: LEFT JOIN and name the gap ----------
   Keep every repair and label the missing ones, so the gap shows up in the report.
   EXPECT: 9 rows. Total repairs 430, total spend 210885.55.
     (No contractor): 18 repairs, 15 completed, spend 9332.30. It is 8th of 9 by spend,
     bigger than a real contractor: Contractor 08 (Plumbing), 6354.86.
   Contractor 08 is marked is_active = 0 in Contractors but still has 15 completed
   repairs. That is history, not an error: they were active when they did the work. */
SELECT
    ISNULL(c.name, '(No contractor)')                                 AS contractor,
    COUNT(*)                                                          AS repairs,
    SUM(CASE WHEN r.completed_date IS NOT NULL THEN 1 ELSE 0 END)     AS completed,
    SUM(r.cost)                                                       AS spend
FROM dbo.Repairs AS r
LEFT JOIN dbo.Contractors AS c ON c.contractor_id = r.contractor_id
GROUP BY ISNULL(c.name, '(No contractor)')
ORDER BY spend DESC;

/* ---------- STEP 5. Repair 11: completed 5 days before it was reported ----------
   EXPECT (first SELECT): 1 row. repair 11, Heating, Urgent, contractor 1,
     reported 2025-07-13, completed 2025-07-08, days_to_complete -5, target_days 7, cost 490.15.
   EXPECT (second SELECT): 1 row for July 2025 (by month completed).
     completed 16, within_target_all 13, within_target_clean 12,
     avg_days_all 11.4, avg_days_clean 12.5.
   EXPECT (third SELECT): 1 row for all completed repairs.
     completed 396, within_target_all 307, within_target_clean 306,
     avg_days_all 16.0, avg_days_clean 16.1.
   Two things go wrong if nobody checks:
   - It passes the target test. -5 is "within 7 days", so an impossible repair counts as on time.
   - It drags July 2025's average down by a full day (12.5 to 11.4) on its own.
   Over all 396 repairs it barely moves anything (16.0 vs 16.1). One bad row hides in a
   big total and shows up in a small one, which is where managers look.
   "clean" leaves out rows where completed_date < reported_date. It does NOT delete them:
   the row still counts as completed, it just has no believable turnaround time.
   Target test uses calendar days (target_days is 1, 7 or 28 by priority). */
SELECT repair_id, category, priority, contractor_id, reported_date, completed_date,
       DATEDIFF(DAY, reported_date, completed_date) AS days_to_complete,
       target_days, cost
FROM dbo.Repairs
WHERE completed_date < reported_date;

SELECT
    COUNT(*) AS completed,
    SUM(CASE WHEN DATEDIFF(DAY, reported_date, completed_date) <= target_days THEN 1 ELSE 0 END) AS within_target_all,
    SUM(CASE WHEN completed_date >= reported_date
              AND DATEDIFF(DAY, reported_date, completed_date) <= target_days THEN 1 ELSE 0 END) AS within_target_clean,
    CAST(ROUND(AVG(CAST(DATEDIFF(DAY, reported_date, completed_date) AS DECIMAL(9, 2))), 1) AS DECIMAL(5, 1)) AS avg_days_all,
    CAST(ROUND(AVG(CASE WHEN completed_date >= reported_date
                        THEN CAST(DATEDIFF(DAY, reported_date, completed_date) AS DECIMAL(9, 2)) END), 1) AS DECIMAL(5, 1)) AS avg_days_clean
FROM dbo.Repairs
WHERE completed_date >= '2025-07-01' AND completed_date < '2025-08-01';

SELECT
    COUNT(*) AS completed,
    SUM(CASE WHEN DATEDIFF(DAY, reported_date, completed_date) <= target_days THEN 1 ELSE 0 END) AS within_target_all,
    SUM(CASE WHEN completed_date >= reported_date
              AND DATEDIFF(DAY, reported_date, completed_date) <= target_days THEN 1 ELSE 0 END) AS within_target_clean,
    CAST(ROUND(AVG(CAST(DATEDIFF(DAY, reported_date, completed_date) AS DECIMAL(9, 2))), 1) AS DECIMAL(5, 1)) AS avg_days_all,
    CAST(ROUND(AVG(CASE WHEN completed_date >= reported_date
                        THEN CAST(DATEDIFF(DAY, reported_date, completed_date) AS DECIMAL(9, 2)) END), 1) AS DECIMAL(5, 1)) AS avg_days_clean
FROM dbo.Repairs
WHERE completed_date IS NOT NULL;

/* ---------- STEP 6. Run every check at once ----------
   One row per rule, with how many repairs fail it and the spend on those rows.
   This is the reusable part: run it before any repairs report is refreshed.
   EXPECT: 10 rows. 4 rules fail, 6 pass (0 rows):
     01 No contractor                          18   9332.30
     02 Contractor ID not in Contractors        0
     03 Property ID not in Properties           0
     04 Completed before reported               1    490.15   (repair 11)
     05 Cost zero or negative                   1   -150.00   (repair 21)
     06 Duplicate of another repair             1    495.19   (repair 430, a copy of repair 31)
     07 Completed but no cost                   0
     08 Open but has a cost                     0
     09 Target days do not match priority       0
     10 Completed after 31 Oct 2026             0
   Rules 05 and 06 were NOT on the list of known issues. Running every check found them.
   21 repairs fail at least one rule (18 + 1 + 1 + 1; no repair fails two).
   "spend" shows NULL where no rows fail. */
WITH Dupes AS (
    SELECT repair_id, cost,
           ROW_NUMBER() OVER (PARTITION BY property_id, category, priority, reported_date,
                                           completed_date, target_days, cost, contractor_id
                              ORDER BY repair_id) AS copy_number
    FROM dbo.Repairs
),
Checks AS (
    SELECT '01 No contractor' AS rule_name, repair_id, cost
    FROM dbo.Repairs WHERE contractor_id IS NULL
    UNION ALL
    SELECT '02 Contractor ID not in Contractors', r.repair_id, r.cost
    FROM dbo.Repairs AS r
    WHERE r.contractor_id IS NOT NULL
      AND NOT EXISTS (SELECT 1 FROM dbo.Contractors AS c WHERE c.contractor_id = r.contractor_id)
    UNION ALL
    SELECT '03 Property ID not in Properties', r.repair_id, r.cost
    FROM dbo.Repairs AS r
    WHERE NOT EXISTS (SELECT 1 FROM dbo.Properties AS p WHERE p.property_id = r.property_id)
    UNION ALL
    SELECT '04 Completed before reported', repair_id, cost
    FROM dbo.Repairs WHERE completed_date < reported_date
    UNION ALL
    SELECT '05 Cost zero or negative', repair_id, cost
    FROM dbo.Repairs WHERE cost <= 0
    UNION ALL
    SELECT '06 Duplicate of another repair', repair_id, cost
    FROM Dupes WHERE copy_number > 1
    UNION ALL
    SELECT '07 Completed but no cost', repair_id, cost
    FROM dbo.Repairs WHERE completed_date IS NOT NULL AND cost IS NULL
    UNION ALL
    SELECT '08 Open but has a cost', repair_id, cost
    FROM dbo.Repairs WHERE completed_date IS NULL AND cost IS NOT NULL
    UNION ALL
    SELECT '09 Target days do not match priority', repair_id, cost
    FROM dbo.Repairs
    WHERE NOT (   (priority = 'Emergency' AND target_days = 1)
               OR (priority = 'Urgent'    AND target_days = 7)
               OR (priority = 'Routine'   AND target_days = 28))
    UNION ALL
    SELECT '10 Completed after 31 Oct 2026', repair_id, cost
    FROM dbo.Repairs WHERE completed_date > '2026-10-31'
),
Rules AS (
    SELECT rule_name FROM (VALUES
        ('01 No contractor'), ('02 Contractor ID not in Contractors'), ('03 Property ID not in Properties'),
        ('04 Completed before reported'), ('05 Cost zero or negative'), ('06 Duplicate of another repair'),
        ('07 Completed but no cost'), ('08 Open but has a cost'), ('09 Target days do not match priority'),
        ('10 Completed after 31 Oct 2026')) AS v(rule_name)
)
SELECT
    ru.rule_name,
    COUNT(ch.repair_id) AS repairs_failing,
    SUM(ch.cost)        AS spend
FROM Rules AS ru
LEFT JOIN Checks AS ch ON ch.rule_name = ru.rule_name
GROUP BY ru.rule_name
ORDER BY ru.rule_name;

/* ---------- STEP 7. The rows behind it ----------
   Every repair that fails a rule, open unassigned ones first (oldest first).
   Days are counted to 31 Oct 2026 for open repairs (the end of the data),
   and reported to completed for the rest.
   EXPECT: 21 rows.
     First 3, open with no contractor:
       204  Electrical  Urgent     hazard 1  reported 2024-09-13  778 days open (target 7)
       127  Plumbing    Emergency  hazard 0  reported 2025-02-24  614 days open (target 1)
       371  Joinery     Urgent     hazard 0  reported 2025-08-27  430 days open (target 7)
     Then repair 11 (completed before reported, -5), repair 21 (cost -150.00),
     repair 430 (duplicate of 31, 42 days, 495.19),
     then the 15 completed repairs with no contractor, oldest first
     (185 first, 74 last), spend adding up to 9332.30.
   Repair 204 is a hazard with a 7-day target. Nobody is assigned to it and it has
   been open for over two years. That is the operational risk behind a blank field. */
WITH Dupes AS (
    SELECT repair_id,
           ROW_NUMBER() OVER (PARTITION BY property_id, category, priority, reported_date,
                                           completed_date, target_days, cost, contractor_id
                              ORDER BY repair_id) AS copy_number
    FROM dbo.Repairs
)
SELECT
    r.repair_id,
    CASE
        WHEN r.contractor_id IS NULL AND r.completed_date IS NULL THEN 'No contractor, still open'
        WHEN r.completed_date < r.reported_date                   THEN 'Completed before reported'
        WHEN r.cost <= 0                                          THEN 'Negative cost'
        WHEN d.copy_number > 1                                    THEN 'Duplicate of another repair'
        ELSE 'No contractor'
    END                                                           AS issue,
    r.category,
    r.priority,
    r.is_hazard,
    r.reported_date,
    r.completed_date,
    DATEDIFF(DAY, r.reported_date, ISNULL(r.completed_date, '2026-10-31')) AS days,
    r.target_days,
    r.cost
FROM dbo.Repairs AS r
JOIN Dupes AS d ON d.repair_id = r.repair_id
WHERE r.contractor_id IS NULL
   OR r.completed_date < r.reported_date
   OR r.cost <= 0
   OR d.copy_number > 1
ORDER BY
    CASE
        WHEN r.contractor_id IS NULL AND r.completed_date IS NULL THEN 1
        WHEN r.contractor_id IS NULL                              THEN 3
        ELSE 2
    END,
    CASE WHEN r.contractor_id IS NULL THEN r.reported_date END,
    r.repair_id;
