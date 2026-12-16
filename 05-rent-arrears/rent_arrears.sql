/* =====================================================================
   Money. How much do tenants really owe at month end?
   Database: HousingPractice (SYNTHETIC data, built for practice; not a real landlord).
   Build it first with sql/01_setup_housingpractice.sql.
   Run each step in order, in ONE query window. Each step says what result to expect.
   STATUS: every EXPECT below was worked out by loading the setup script into another
   database engine. Not yet run on SQL Server. Run it and compare before trusting it.
   ===================================================================== */
USE HousingPractice;
GO

/* ---------- STEP 0. Profile the rent ledger ----------
   EXPECT: 1 row.
     txn_rows 2223, tenancies 61, first_txn 2025-04-01, last_txn 2026-10-26,
     charges 1138, payments 1085, total_charged 531792.81, total_paid -478771.30.
   One row per charge or payment. Charges are positive, payments negative.
   [balance] is a RUNNING balance: what the tenancy owes straight after that row. */
SELECT
    COUNT(*)                                                     AS txn_rows,
    COUNT(DISTINCT tenancy_id)                                   AS tenancies,
    MIN(txn_date)                                                AS first_txn,
    MAX(txn_date)                                                AS last_txn,
    SUM(CASE WHEN txn_type = 'CHARGE'  THEN 1 ELSE 0 END)        AS charges,
    SUM(CASE WHEN txn_type = 'PAYMENT' THEN 1 ELSE 0 END)        AS payments,
    SUM(CASE WHEN txn_type = 'CHARGE'  THEN amount END)          AS total_charged,
    SUM(CASE WHEN txn_type = 'PAYMENT' THEN amount END)          AS total_paid
FROM dbo.RentTransactions;

/* ---------- STEP 1. Prove [balance] is a running balance ----------
   EXPECT: 1 row. rows_checked 2162, rows_that_break 0.
   For every row after a tenancy's first, previous balance + amount = this balance.
   That makes [balance] a snapshot, like a bank balance. You can read it at a point
   in time. You cannot add it up over time. */
WITH ordered AS (
    SELECT
        balance,
        amount,
        LAG(balance) OVER (PARTITION BY tenancy_id ORDER BY txn_date, txn_id) AS prev_balance
    FROM dbo.RentTransactions
)
SELECT
    COUNT(*)                                                                AS rows_checked,
    SUM(CASE WHEN ABS(prev_balance + amount - balance) > 0.01 THEN 1 ELSE 0 END) AS rows_that_break
FROM ordered
WHERE prev_balance IS NOT NULL;

/* ---------- STEP 2. The USUAL report: SUM(balance) by month ----------
   This is what a matrix gives you when you drag [balance] in next to a month.
   EXPECT: 19 rows, Apr 2025 to Oct 2026. Selected rows:
     2025-04   117 rows   40669.30
     2026-05   119 rows  113644.35
     2026-06   116 rows  108471.20   <- the report says arrears FELL by 5,173.15
     2026-10   118 rows  136816.40
   Every row adds that tenancy's whole balance again. A tenancy with a charge and a
   payment in the month is counted twice. */
SELECT
    FORMAT(txn_date, 'yyyy-MM') AS txn_month,
    COUNT(*)                    AS txn_rows,
    SUM(balance)                AS usual_arrears
FROM dbo.RentTransactions
GROUP BY FORMAT(txn_date, 'yyyy-MM')
ORDER BY txn_month;

/* ---------- STEP 3. Why: one tenancy in October 2026 ----------
   EXPECT: 2 rows.
     277  2026-10-01  CHARGE    545.44  6190.74
     278  2026-10-23  PAYMENT  -381.81  5808.93
   Tenancy 10 owes 5,808.93 at the end of October (its last row).
   The usual report adds both rows: 6,190.74 + 5,808.93 = 11,999.67. */
SELECT txn_id, txn_date, txn_type, amount, balance
FROM dbo.RentTransactions
WHERE tenancy_id = 10
  AND txn_date >= '2026-10-01' AND txn_date < '2026-11-01'
ORDER BY txn_date, txn_id;

/* ---------- STEP 4. The fix: each tenancy's LAST balance on or before month end ----------
   For every month end, take the latest row per tenancy (on or before that date,
   in ANY earlier month), then add up only the positive balances.
   Credit (negative balance) is money the landlord owes back. It is shown
   separately, not netted off arrears.
   EXPECT: 19 rows. Selected rows:
     month_end   tenancies  in_arrears  arrears   in_credit  credit     net
     2025-04-30  60         40           9520.35  2           -348.37    9171.98
     2026-05-31  61         46          45758.11  2           -659.07   45099.04
     2026-06-30  61         45          49238.66  3           -583.11   48655.55
     2026-10-31  61         45          60171.40  4          -1209.89   58961.51
   Arrears rise in every one of the 19 months. */
WITH month_ends AS (
    SELECT DISTINCT EOMONTH([date]) AS month_end
    FROM dbo.DimDate
    WHERE [date] BETWEEN '2025-04-01' AND '2026-10-31'
),
last_balance AS (
    SELECT m.month_end, t.tenancy_id, t.balance
    FROM month_ends AS m
    CROSS APPLY (
        SELECT r.tenancy_id, r.balance,
               ROW_NUMBER() OVER (PARTITION BY r.tenancy_id ORDER BY r.txn_date DESC, r.txn_id DESC) AS rn
        FROM dbo.RentTransactions AS r
        WHERE r.txn_date <= m.month_end
    ) AS t
    WHERE t.rn = 1
)
SELECT
    month_end,
    COUNT(*)                                                AS tenancies,
    SUM(CASE WHEN balance > 0 THEN 1 ELSE 0 END)            AS in_arrears,
    SUM(CASE WHEN balance > 0 THEN balance ELSE 0 END)      AS arrears,
    SUM(CASE WHEN balance < 0 THEN 1 ELSE 0 END)            AS in_credit,
    SUM(CASE WHEN balance < 0 THEN balance ELSE 0 END)      AS credit,
    SUM(balance)                                            AS net
FROM last_balance
GROUP BY month_end
ORDER BY month_end;

/* ---------- STEP 5. Side by side: usual vs real, and the change each month ----------
   EXPECT: 19 rows. Selected rows:
     month    usual       real      usual_change  real_change  times_overstated
     2025-04   40669.30   9520.35   NULL          NULL         4.27
     2026-04  104761.60  43879.73     124.19      2203.10      2.39
     2026-06  108471.20  49238.66   -5173.15      3480.55      2.20
     2026-10  136816.40  60171.40   10022.31      2196.85      2.27
   Two lessons. The usual figure is 2.1 to 4.3 times too high, and NOT by a fixed
   amount, so you cannot correct it by dividing. And in June 2026 it shows arrears
   falling by 5,173.15 when they really rose by 3,480.55. */
WITH usual AS (
    SELECT EOMONTH(MIN(txn_date)) AS month_end, SUM(balance) AS usual
    FROM dbo.RentTransactions
    GROUP BY YEAR(txn_date), MONTH(txn_date)
),
month_ends AS (
    SELECT DISTINCT EOMONTH([date]) AS month_end
    FROM dbo.DimDate
    WHERE [date] BETWEEN '2025-04-01' AND '2026-10-31'
),
real_arrears AS (
    SELECT m.month_end, SUM(CASE WHEN t.balance > 0 THEN t.balance ELSE 0 END) AS real_arrears
    FROM month_ends AS m
    CROSS APPLY (
        SELECT r.balance,
               ROW_NUMBER() OVER (PARTITION BY r.tenancy_id ORDER BY r.txn_date DESC, r.txn_id DESC) AS rn
        FROM dbo.RentTransactions AS r
        WHERE r.txn_date <= m.month_end
    ) AS t
    WHERE t.rn = 1
    GROUP BY m.month_end
)
SELECT
    FORMAT(u.month_end, 'yyyy-MM')                                   AS [month],
    u.usual,
    r.real_arrears                                                   AS [real],
    u.usual - LAG(u.usual) OVER (ORDER BY u.month_end)               AS usual_change,
    r.real_arrears - LAG(r.real_arrears) OVER (ORDER BY u.month_end) AS real_change,
    CAST(u.usual / r.real_arrears AS decimal(5, 2))                  AS times_overstated
FROM usual AS u
JOIN real_arrears AS r ON r.month_end = u.month_end
ORDER BY u.month_end;

/* ---------- STEP 6. Who owes it at 31 Oct 2026: current vs former tenancies ----------
   EXPECT: 2 rows.
     Current  60 tenancies  44 in arrears  59871.40  4 in credit  -1209.89  12 at zero
     Former    1 tenancy     1 in arrears    300.00  0 in credit      0.00   0 at zero
   The one former tenancy is 61 (ended 25 Apr 2025, eviction). Its 300.00 has not
   moved since 9 Apr 2025. Social landlords commonly report current and former
   tenant arrears as separate measures (see README, sources), so split them. */
WITH last_balance AS (
    SELECT r.tenancy_id, r.balance,
           ROW_NUMBER() OVER (PARTITION BY r.tenancy_id ORDER BY r.txn_date DESC, r.txn_id DESC) AS rn
    FROM dbo.RentTransactions AS r
    WHERE r.txn_date <= '2026-10-31'
)
SELECT
    CASE WHEN t.end_date IS NULL THEN 'Current' ELSE 'Former' END AS tenancy_status,
    COUNT(*)                                                      AS tenancies,
    SUM(CASE WHEN lb.balance > 0 THEN 1 ELSE 0 END)               AS in_arrears,
    SUM(CASE WHEN lb.balance > 0 THEN lb.balance ELSE 0 END)      AS arrears,
    SUM(CASE WHEN lb.balance < 0 THEN 1 ELSE 0 END)               AS in_credit,
    SUM(CASE WHEN lb.balance < 0 THEN lb.balance ELSE 0 END)      AS credit,
    SUM(CASE WHEN lb.balance = 0 THEN 1 ELSE 0 END)               AS at_zero
FROM last_balance AS lb
JOIN dbo.Tenancies AS t ON t.tenancy_id = lb.tenancy_id
WHERE lb.rn = 1
GROUP BY CASE WHEN t.end_date IS NULL THEN 'Current' ELSE 'Former' END
ORDER BY tenancy_status;

/* ---------- STEP 7. Reconcile: opening balance + every charge and payment = net balance ----------
   EXPECT: 1 row. opening 5940.00, movements 53021.51, opening_plus_movements 58961.51,
           net_from_last_rows 58961.51, difference 0.00.
   If the fix is right, the net from step 4 must equal what you get by adding every
   amount to the opening balances. Two routes, one answer. */
WITH firsts AS (
    SELECT tenancy_id, balance - amount AS opening,
           ROW_NUMBER() OVER (PARTITION BY tenancy_id ORDER BY txn_date, txn_id) AS rn
    FROM dbo.RentTransactions
),
lasts AS (
    SELECT tenancy_id, balance,
           ROW_NUMBER() OVER (PARTITION BY tenancy_id ORDER BY txn_date DESC, txn_id DESC) AS rn
    FROM dbo.RentTransactions
    WHERE txn_date <= '2026-10-31'
)
SELECT
    o.opening,
    m.movements,
    o.opening + m.movements           AS opening_plus_movements,
    l.net_from_last_rows,
    o.opening + m.movements - l.net_from_last_rows AS difference
FROM      (SELECT SUM(opening) AS opening FROM firsts WHERE rn = 1) AS o
CROSS JOIN (SELECT SUM(amount) AS movements FROM dbo.RentTransactions WHERE txn_date <= '2026-10-31') AS m
CROSS JOIN (SELECT SUM(balance) AS net_from_last_rows FROM lasts WHERE rn = 1) AS l;

/* ---------- STEP 8. Top 5 tenancies at 31 Oct 2026, usual vs real ----------
   EXPECT: 5 rows.
     tenancy  oct_rows  usual      real      weeks_of_rent
     10       2         11999.67   5808.93   46.2
     4        2          9304.91   4474.49   38.1
     6        2          9015.31   4376.98   36.3
     8        2          8901.30   4330.14   38.9
     35       2          8680.54   4181.20   39.9
   weeks_of_rent = real balance / weekly_rent from Properties. */
WITH oct AS (
    SELECT tenancy_id, COUNT(*) AS oct_rows, SUM(balance) AS usual
    FROM dbo.RentTransactions
    WHERE txn_date >= '2026-10-01' AND txn_date < '2026-11-01'
    GROUP BY tenancy_id
),
last_balance AS (
    SELECT tenancy_id, balance,
           ROW_NUMBER() OVER (PARTITION BY tenancy_id ORDER BY txn_date DESC, txn_id DESC) AS rn
    FROM dbo.RentTransactions
    WHERE txn_date <= '2026-10-31'
)
SELECT TOP 5
    o.tenancy_id,
    o.oct_rows,
    o.usual,
    lb.balance                                         AS [real],
    CAST(lb.balance / p.weekly_rent AS decimal(5, 1))  AS weeks_of_rent
FROM oct AS o
JOIN last_balance AS lb ON lb.tenancy_id = o.tenancy_id AND lb.rn = 1
JOIN dbo.Tenancies  AS t ON t.tenancy_id = o.tenancy_id
JOIN dbo.Properties AS p ON p.property_id = t.property_id
ORDER BY lb.balance DESC;
