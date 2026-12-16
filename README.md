# Housing data traps (Season 1)

**Question:** Where do common repairs, complaints and rent queries give a housing manager the wrong answer, and what is the fix?
**Data:** HousingPractice, a synthetic SQL Server database of a small housing provider (60 properties, 430 repairs, Apr 2024 to Oct 2026).
**Result so far:** The usual month-end backlog query showed 3 open repairs when the real figure was 34. [See the backlog trap.](01-backlog-trap/) The usual "completed this month" report showed 4 repairs when the team completed 12. [See two dates, one fact.](02-two-dates/)

> **Synthetic data.** Every row was generated for practice. None of it describes a real landlord, tenant, property or contractor, and none of it comes from any employer.

## Parts

| Part | Business problem | Finding | Folder |
|---|---|---|---|
| 1 | The backlog trap | Real month-end backlog 34, common query 3 | [01-backlog-trap](01-backlog-trap/) |
| 2 | Two dates, one fact | Oct 2026: 12 repairs completed in 23.7 days, usual report 4 in 5.5 | [02-two-dates](02-two-dates/) |
| 3 | Data quality | 18 repairs have no contractor; the usual report drops them and £9,332 of spend | [03-data-quality](03-data-quality/) |
| 4 | Who is behind the number | Usual count: 8 contractors behind every emergency type; really 1 active each | [04-who-is-behind-the-number](04-who-is-behind-the-number/) |
| 5 | Money | Arrears at 31 Oct 2026: £60,171 owed; summing the running balance says £136,816 | [05-rent-arrears](05-rent-arrears/) |

More parts are added as they are published.

## Build the database

1. Open [`sql/01_setup_housingpractice.sql`](sql/01_setup_housingpractice.sql) in SQL Server Management Studio.
2. Connect to any SQL Server 2019 or later instance, including the free Express edition.
3. Run the whole file (F5). It takes a few seconds.
4. Check the row counts:

| Table | Rows |
|---|---|
| Properties | 60 |
| Tenants | 81 |
| Tenancies | 80 |
| Contractors | 8 |
| stg_Contractors | 9 |
| Repairs | 430 |
| Complaints | 70 |
| RentTransactions | 2,223 |
| DimDate | 1,095 |

Tenant names, emails and phone numbers are placeholders (`Tenant`, `tenantNNN@example.com`, `07700 900NNN`). Addresses are `Property NNN` with only the postcode district kept.

Some data quality issues are deliberate, such as repairs with no contractor and one repair completed before it was reported. They are kept for later parts.

## Repo layout

```
sql/                 setup script that builds HousingPractice
01-backlog-trap/     queries, measures, README and chart for part 1
02-two-dates/        queries, measures, README and chart for part 2
03-data-quality/     checks, measures and README for part 3
04-who-is-behind-the-number/  contractor counts (CROSSFILTER), measures and README for part 4
05-rent-arrears/     month-end arrears from a running balance, measures and README for part 5
```

Each part has its own README with the question, data, model, queries and measures, result and limitations, and the result you should get from every query.
