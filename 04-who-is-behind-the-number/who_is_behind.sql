/* =====================================================================
   Who is behind the number? Contractors on emergency repairs.
   Database: HousingPractice (SYNTHETIC data, built for practice; not a real landlord).
   Build it first with sql/01_setup_housingpractice.sql.
   Run each step in order, in ONE query window. Each step says what result to expect.
   Expected results were worked out from the setup script on 10 Dec 2026 and are
   NOT YET confirmed on SQL Server. Some steps show the message
   "Null value is eliminated by an aggregate". That is expected and harmless.
   ===================================================================== */
USE HousingPractice;
GO

/* ---------- STEP 0. The contractor list ----------
   EXPECT: 8 rows. One contractor per trade, except Plumbing, which has two:
     Contractor 02 (Plumbing) is_active 1, Contractor 08 (Plumbing) is_active 0.
   Every other contractor is_active 1. So 8 contractors in total, 7 marked active.
   There is no start or end date on this table: is_active says nothing about WHEN
   a contractor stopped. Keep that in mind for step 5. */
SELECT contractor_id, name, trade, is_active
FROM dbo.Contractors
ORDER BY contractor_id;

/* ---------- STEP 1. Contractors by priority: why nobody notices ----------
   Four ways to answer "how many contractors work on each priority".
   contractors_usual   = what COUNTROWS(Contractors) shows in Power BI when you slice
                         by Repairs[priority]. The filter cannot reach the contractor
                         list, so it is the whole list every time.
   counted_on_repairs  = what DISTINCTCOUNT(Repairs[contractor_id]) shows. Power BI
                         counts a blank ID as one more "contractor". SQL's
                         COUNT(DISTINCT) ignores NULL, so the blank is added back here.
   contractors_used    = contractors who actually did at least one repair.
   active_used         = of those, how many are still marked active.
   EXPECT: 3 rows, in this order:
     Emergency   38 repairs  usual 8  counted_on_repairs 9  used 8  active_used 7  no_contractor 1
     Urgent     142 repairs  usual 8  counted_on_repairs 9  used 8  active_used 7  no_contractor 9
     Routine    250 repairs  usual 8  counted_on_repairs 9  used 8  active_used 7  no_contractor 8
   At this level the usual count (8) is RIGHT, because every contractor has done at
   least one repair of every priority. That is why the mistake survives testing.
   The repairs-table count says 9 contractors out of a list of 8. */
SELECT
    r.priority,
    COUNT(*)                                                             AS repairs,
    (SELECT COUNT(*) FROM dbo.Contractors)                               AS contractors_usual,
    COUNT(DISTINCT r.contractor_id)
      + MAX(CASE WHEN r.contractor_id IS NULL THEN 1 ELSE 0 END)         AS counted_on_repairs,
    COUNT(DISTINCT r.contractor_id)                                      AS contractors_used,
    COUNT(DISTINCT CASE WHEN c.is_active = 1 THEN r.contractor_id END)   AS active_used,
    SUM(CASE WHEN r.contractor_id IS NULL THEN 1 ELSE 0 END)             AS no_contractor
FROM dbo.Repairs AS r
LEFT JOIN dbo.Contractors AS c ON c.contractor_id = r.contractor_id
GROUP BY r.priority
ORDER BY MIN(r.target_days);

/* ---------- STEP 2. Emergency repairs by type: where it breaks ----------
   Same four counts, one level down, plus the names behind the number.
   EXPECT: 7 rows, most repairs first:
     category        repairs usual counted_on_repairs used active_used  contractors
     Heating            13     8          1           1       1        Contractor 01 (Heating)
     Plumbing            7     8          3           2       1        Contractor 02 (Plumbing), Contractor 08 (Plumbing) (inactive)
     Joinery             5     8          1           1       1        Contractor 06 (Joinery)
     Damp and Mould      4     8          1           1       1        Contractor 04 (Damp and Mould)
     Electrical          4     8          1           1       1        Contractor 03 (Electrical)
     Windows             3     8          1           1       1        Contractor 07 (Windows)
     Roofing             2     8          1           1       1        Contractor 05 (Roofing)
   The usual count says 8 contractors stand behind every type of emergency.
   In fact every type rests on ONE active contractor.
   Plumbing gets four different answers to one question: 8, 3, 2 and 1.
     8 = the whole list, 3 = two real contractors plus the blank (repair 127, no contractor),
     2 = who did the work, 1 = who is still marked active.
   Heating has the most emergencies (13 of 38) and one contractor did all of them. */
WITH e AS (
    SELECT r.repair_id, r.category, r.contractor_id, c.name, c.is_active
    FROM dbo.Repairs AS r
    LEFT JOIN dbo.Contractors AS c ON c.contractor_id = r.contractor_id
    WHERE r.priority = 'Emergency'
),
names AS (
    SELECT category,
           STRING_AGG(name + CASE WHEN is_active = 0 THEN ' (inactive)' ELSE '' END, ', ')
               WITHIN GROUP (ORDER BY name) AS contractors
    FROM (SELECT DISTINCT category, name, is_active FROM e WHERE name IS NOT NULL) AS d
    GROUP BY category
)
SELECT
    e.category,
    COUNT(*)                                                             AS repairs,
    (SELECT COUNT(*) FROM dbo.Contractors)                               AS contractors_usual,
    COUNT(DISTINCT e.contractor_id)
      + MAX(CASE WHEN e.contractor_id IS NULL THEN 1 ELSE 0 END)         AS counted_on_repairs,
    COUNT(DISTINCT e.contractor_id)                                      AS contractors_used,
    COUNT(DISTINCT CASE WHEN e.is_active = 1 THEN e.contractor_id END)   AS active_used,
    n.contractors
FROM e
JOIN names AS n ON n.category = e.category
GROUP BY e.category, n.contractors
ORDER BY repairs DESC, e.category;

/* ---------- STEP 3. The 7 plumbing emergencies, row by row ----------
   Emergency target is 1 day (target_days = 1). Calendar days.
   days = days to complete, or days open at 31 Oct 2026 if still open.
   EXPECT: 7 rows, oldest first:
     164  2024-05-28  2024-06-09   12  no   99.70  Contractor 08 (Plumbing)  inactive
     304  2024-12-20  2024-12-20    0  yes 278.74  Contractor 02 (Plumbing)  active
     127  2025-02-24  (open)      614  no   NULL   (No contractor)           NULL
      54  2025-05-25  2025-06-30   36  no  668.63  Contractor 02 (Plumbing)  active
     131  2025-08-30  2025-09-24   25  no  469.81  Contractor 02 (Plumbing)  active
     337  2026-03-04  2026-03-05    1  yes 172.40  Contractor 08 (Plumbing)  inactive
     347  2026-08-17  2026-08-17    0  yes 550.36  Contractor 08 (Plumbing)  inactive
   3 of the 6 assigned plumbing emergencies went to the contractor marked inactive,
   including the two most recent (March and August 2026).
   The active plumbing contractor's last emergency was August 2025.
   Repair 127 is the open emergency with nobody assigned from part 3 (Data quality). */
SELECT
    r.repair_id,
    r.reported_date,
    r.completed_date,
    DATEDIFF(DAY, r.reported_date, ISNULL(r.completed_date, '2026-10-31')) AS days,
    CASE WHEN r.completed_date IS NULL THEN 'open'
         WHEN DATEDIFF(DAY, r.reported_date, r.completed_date) <= r.target_days THEN 'yes'
         ELSE 'no' END                                                    AS within_target,
    r.cost,
    ISNULL(c.name, '(No contractor)')                                     AS contractor,
    CASE c.is_active WHEN 1 THEN 'active' WHEN 0 THEN 'inactive' END      AS status
FROM dbo.Repairs AS r
LEFT JOIN dbo.Contractors AS c ON c.contractor_id = r.contractor_id
WHERE r.priority = 'Emergency'
  AND r.category = 'Plumbing'
ORDER BY r.reported_date;

/* ---------- STEP 4. Who did the 38 emergency repairs ----------
   EXPECT: 9 rows, most repairs first:
     contractor                       repairs share completed within_target avg_days  spend
     Contractor 01 (Heating)             13    34.2     13         11          6.2   4365.28
     Contractor 06 (Joinery)              5    13.2      3          2         11.7   1482.67
     Contractor 03 (Electrical)           4    10.5      4          4          0.5   1644.89
     Contractor 04 (Damp and Mould)       4    10.5      3          2          8.7   3662.26
     Contractor 02 (Plumbing)             3     7.9      3          1         20.3   1417.18
     Contractor 07 (Windows)              3     7.9      3          2          4.7    773.18
     Contractor 08 (Plumbing)             3     7.9      3          2          4.3    822.46
     Contractor 05 (Roofing)              2     5.3      2          2          0.5   2023.64
     (No contractor)                      1     2.6      0          0         NULL     NULL
   Totals: 38 repairs, 34 completed, 26 within the 1-day target, spend 16191.56.
   One contractor did a third of all emergencies (13 of 38).
   The active plumbing contractor averaged 20.3 days on its 3 emergencies; the inactive
   one 4.3. Three jobs each is far too few to judge a contractor on. It is a question
   to ask, not a verdict. */
SELECT
    ISNULL(c.name, '(No contractor)')                                     AS contractor,
    COUNT(*)                                                              AS repairs,
    CAST(100.0 * COUNT(*) / SUM(COUNT(*)) OVER () AS DECIMAL(4, 1))       AS share_pct,
    SUM(CASE WHEN r.completed_date IS NOT NULL THEN 1 ELSE 0 END)         AS completed,
    SUM(CASE WHEN r.completed_date >= r.reported_date
              AND DATEDIFF(DAY, r.reported_date, r.completed_date) <= r.target_days
             THEN 1 ELSE 0 END)                                           AS within_target,
    CAST(ROUND(AVG(CAST(DATEDIFF(DAY, r.reported_date, r.completed_date) AS DECIMAL(9, 2))), 1)
         AS DECIMAL(5, 1))                                                AS avg_days,
    SUM(r.cost)                                                           AS spend
FROM dbo.Repairs AS r
LEFT JOIN dbo.Contractors AS c ON c.contractor_id = r.contractor_id
WHERE r.priority = 'Emergency'
GROUP BY ISNULL(c.name, '(No contractor)')
ORDER BY repairs DESC, contractor;

/* ---------- STEP 5. Is "inactive" true? ----------
   Last repair reported for each contractor, all priorities.
   EXPECT: 8 rows, most recent first:
     name                             status   repairs last_reported still_open
     Contractor 01 (Heating)          active     83     2026-10-25      9
     Contractor 07 (Windows)          active     32     2026-10-25      2
     Contractor 02 (Plumbing)         active     64     2026-10-22      5
     Contractor 03 (Electrical)       active     46     2026-10-16      3
     Contractor 04 (Damp and Mould)   active     79     2026-09-29      5
     Contractor 06 (Joinery)          active     64     2026-09-15      6
     Contractor 05 (Roofing)          active     29     2026-08-24      1
     Contractor 08 (Plumbing)         inactive   15     2026-08-17      0
   Contractor 08's last job is only a week older than Contractor 05's, who is active.
   Either Contractor 08 left in the last 10 weeks of the data, or the flag is wrong.
   The table has no end date, so the data cannot say which. Ask whoever owns it. */
SELECT
    c.name,
    CASE c.is_active WHEN 1 THEN 'active' ELSE 'inactive' END             AS status,
    COUNT(*)                                                              AS repairs,
    MAX(r.reported_date)                                                  AS last_reported,
    SUM(CASE WHEN r.completed_date IS NULL THEN 1 ELSE 0 END)             AS still_open
FROM dbo.Repairs AS r
INNER JOIN dbo.Contractors AS c ON c.contractor_id = r.contractor_id
GROUP BY c.name, c.is_active
ORDER BY last_reported DESC, c.name;
