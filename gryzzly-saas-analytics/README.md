# Gryzzly SaaS Product Usage and Subscription Analytics

End-to-end product analytics on real, anonymised production data from Gryzzly, a time-tracking SaaS product.

## Business questions
- How actively is the product used, and how has that changed?
- What goes with trial conversion?
- What happens before a subscriber is disabled?
- How do teams use projects, tasks and budgets?

## Dataset
[Gryzzly dataset on figshare](https://doi.org/10.6084/m9.figshare.28114247.v2), described in [this paper](https://doi.org/10.1038/s41597-025-04903-2). See the figshare record for licence terms. Data runs to 10 October 2024.

| Table | Rows |
|---|---|
| teams / subscriptions | 2,838 each |
| users | 20,556 |
| projects | 71,792 |
| tasks | 717,470 |
| declarations (time entries) | 4,446,669 |

## Tools
MySQL 8, Python (pandas, NumPy, Matplotlib), Power BI (Power Query, DAX).

## Method
1. Checked keys, relationships, missing values and inconsistent records.
2. Kept time entries dated 4 July 2017 to 10 October 2024 with more than 0 and less than 24 hours. This excluded 30,557 entries (0.69%).
3. Analysed engagement, subscriptions, cohorts and projects with SQL.
4. Repeated key totals in Python and added survival, comparison-group and funnel analysis.
5. Designed a five-page Power BI dashboard.

**Active** means at least one valid time entry. It is not a login.

## Key findings
| Area | Finding |
|---|---|
| Growth | Active users in Q3 2024 were 1.5% below Q3 2023. |
| Funnel | In their first 14 days, 85.7% of new teams created a task, but only 55.2% also logged time. |
| Activation | Trials with 3+ logged days in week one converted at 51.6%, against 5.2% for the rest (freemium and early subscribers excluded). |
| Churn signal | 38.6% of lost `time` and `budget` subscriber teams were silent in the 30 days before disablement, against 5.3% of surviving subscribers on the same dates. |
| Retention | About 31% of `time` and `budget` subscribers were disabled by month 12. |
| Projects | 27.6% of budgeted projects exceeded 110% of budget. |

These are associations, not proven causes.

## Recommendations to test
1. Guide teams from first task to first time entry, then to 3 logged days.
2. Alert customer success when a paying team goes quiet.
3. Prompt new users to invite teammates in week one.

## Limitations
No revenue, login, click, cancellation-reason or plan-change data. The meaning of `pending` status is not documented. The comparison group in the churn analysis consists of survivors.

## Repository
```
sql/        01_setup_and_load.sql, 02_analysis.sql (19 queries)
notebooks/  01_data_understanding.ipynb, 02_python_analysis.ipynb
scripts/    product_analytics.py (funnel, adoption, churn patterns)
data/       put the downloaded CSVs here
images/     dashboard screenshots
```

## How to run
```bash
pip install -r requirements.txt
cd data
mysql --local-infile=1 -u root -p < ../sql/01_setup_and_load.sql
mysql -u root -p -t < ../sql/02_analysis.sql
cd ..
jupyter notebook            # run the two notebooks in order
python scripts/product_analytics.py
```
The Python steps need about 4 GB of free memory.
