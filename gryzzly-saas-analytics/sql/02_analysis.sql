-- Gryzzly SaaS Analytics | 02: business queries  (MySQL 8.0)
-- "Active" = at least one valid time entry. Data ends 2024-10-10; Sep 2024 is the last full month.
USE gryzzly;

-- Q01 Monthly active users/teams, frequency and hours. Why: the core engagement trend.
SELECT DATE_FORMAT(work_date,'%Y-%m') month, COUNT(DISTINCT user_id) mau, COUNT(DISTINCT team_id) active_teams,
  ROUND(COUNT(*)/COUNT(DISTINCT user_id),1) active_days_per_user, ROUND(SUM(hours)/COUNT(*),2) hours_per_active_day
FROM user_day WHERE work_date BETWEEN '2023-01-01' AND '2024-09-30' GROUP BY month ORDER BY month;

-- Q02 Quarterly usage with quarter-on-quarter and year-on-year change. Why: growth without monthly noise.
WITH q AS (
  SELECT YEAR(work_date) yr, QUARTER(work_date) qtr, COUNT(DISTINCT user_id) active_users, SUM(hours) hrs
  FROM user_day WHERE work_date BETWEEN '2019-01-01' AND '2024-09-30' GROUP BY yr, qtr)
SELECT yr, qtr, active_users, ROUND(hrs) hours,
  ROUND(100*(active_users/LAG(active_users) OVER (ORDER BY yr,qtr)-1),1) qoq_pct,
  ROUND(100*(active_users/LAG(active_users,4) OVER (ORDER BY yr,qtr)-1),1) yoy_pct
FROM q ORDER BY yr, qtr;

-- Q03 Stickiness (average weekday DAU / MAU). Why: how habitual the product is within a month.
WITH dau AS (SELECT work_date, COUNT(*) dau FROM user_day
   WHERE work_date BETWEEN '2024-01-01' AND '2024-09-30' AND WEEKDAY(work_date) < 5 GROUP BY work_date),
 mau AS (SELECT DATE_FORMAT(work_date,'%Y-%m') month, COUNT(DISTINCT user_id) mau FROM user_day
   WHERE work_date BETWEEN '2024-01-01' AND '2024-09-30' GROUP BY month)
SELECT m.month, ROUND(AVG(d.dau)) avg_weekday_dau, m.mau, ROUND(100*AVG(d.dau)/m.mau,1) stickiness_pct
FROM dau d JOIN mau m ON m.month = DATE_FORMAT(d.work_date,'%Y-%m') GROUP BY m.month, m.mau ORDER BY m.month;

-- Q04 User engagement segments, last 90 days, non-deleted users of active subscriber teams. Why: find who needs activation.
-- The thresholds (40 and 13 days) are analyst choices: about 3+ and 1+ days a week.
WITH a AS (
  SELECT u.id, COUNT(d.work_date) days FROM users u
  JOIN subscriptions s ON s.team_id=u.team_id AND s.status='active'
  LEFT JOIN user_day d ON d.user_id=u.id AND d.work_date BETWEEN '2024-07-13' AND '2024-10-10'
  WHERE u.deleted_at IS NULL AND u.created_at < '2024-07-13' GROUP BY u.id)
SELECT CASE WHEN days>=40 THEN '1 High (40+ days)' WHEN days>=13 THEN '2 Medium (13-39)'
            WHEN days>=1 THEN '3 Low (1-12)' ELSE '4 Inactive (0)' END segment,
  COUNT(*) users, ROUND(100*COUNT(*)/SUM(COUNT(*)) OVER (),1) pct
FROM a GROUP BY segment ORDER BY segment;

-- Q05 Engagement by team size (users active in last 90 days). Why: which customer size engages more.
WITH t AS (
  SELECT team_id, COUNT(DISTINCT user_id) active_users, COUNT(*) active_days, SUM(hours) hrs
  FROM user_day WHERE work_date BETWEEN '2024-07-13' AND '2024-10-10' GROUP BY team_id)
SELECT CASE WHEN active_users=1 THEN '1: 1 user' WHEN active_users<=5 THEN '2: 2-5'
            WHEN active_users<=20 THEN '3: 6-20' ELSE '4: 21+' END team_size,
  COUNT(*) teams, ROUND(SUM(active_days)/SUM(active_users),1) days_per_user,
  ROUND(SUM(hrs)/SUM(active_days),2) hours_per_active_day
FROM t GROUP BY team_size ORDER BY team_size;

-- Q06 Top 10 teams by activity, last 90 days. Why: account-management priority list.
SELECT RANK() OVER (ORDER BY COUNT(*) DESC) rnk, d.team_id, s.offer, s.status,
  COUNT(DISTINCT d.user_id) active_users, COUNT(*) user_days
FROM user_day d JOIN subscriptions s ON s.team_id=d.team_id
WHERE d.work_date BETWEEN '2024-07-13' AND '2024-10-10'
GROUP BY d.team_id, s.offer, s.status ORDER BY rnk LIMIT 10;

-- Q07 Subscription lifecycle. Why: separates trials that never subscribed from lost subscribers.
SELECT CASE WHEN status='trialing' THEN '1 In trial'
            WHEN status='pending' THEN '2 Pending'
            WHEN status='active' THEN '3 Active subscriber'
            WHEN subscribe_at IS NOT NULL THEN '4 Subscribed, later disabled'
            ELSE '5 Disabled, never subscribed' END stage,
  COUNT(*) teams, ROUND(100*COUNT(*)/SUM(COUNT(*)) OVER (),1) pct
FROM subscriptions GROUP BY stage ORDER BY stage;

-- Q08 Conversion and disablement by offer. Why: which plan keeps customers.
-- Assumption: subscribe_at present = converted to a subscriber.
SELECT offer, COUNT(*) teams, SUM(subscribe_at IS NOT NULL) subscribed,
  ROUND(100*AVG(subscribe_at IS NOT NULL),1) conversion_pct,
  ROUND(100*SUM(subscribe_at IS NOT NULL AND status='disabled')/NULLIF(SUM(subscribe_at IS NOT NULL),0),1) lost_pct
FROM subscriptions WHERE status<>'trialing' GROUP BY offer;

-- Q09 Usage by offer for currently active subscribers, last 90 days. Why: plan adoption depth.
WITH t AS (
  SELECT s.team_id, s.offer, COUNT(DISTINCT d.user_id) users, COUNT(d.work_date) days
  FROM subscriptions s LEFT JOIN user_day d ON d.team_id=s.team_id AND d.work_date BETWEEN '2024-07-13' AND '2024-10-10'
  WHERE s.status='active' GROUP BY s.team_id, s.offer)
SELECT offer, COUNT(*) teams, SUM(users=0) teams_with_no_activity, ROUND(AVG(users),1) avg_active_users,
  ROUND(SUM(days)/NULLIF(SUM(users),0),1) days_per_user
FROM t GROUP BY offer;

-- Q10 Conversion by trial-start quarter. Why: is acquisition quality changing?
-- Recent quarters have had less time to convert.
SELECT YEAR(trial_start_at) yr, QUARTER(trial_start_at) qtr, COUNT(*) trials,
  ROUND(100*AVG(subscribe_at IS NOT NULL),1) conversion_pct
FROM subscriptions WHERE trial_end_at <= '2024-10-10' GROUP BY yr, qtr ORDER BY yr, qtr;

-- Q11 First-7-day activity vs conversion. Why: looks for an early activation signal (association, not cause).
-- Teams that subscribed inside those 7 days are excluded so payment cannot precede the behaviour.
WITH t AS (
  SELECT s.team_id, s.subscribe_at IS NOT NULL converted, COUNT(DISTINCT d.user_id) users,
         COUNT(DISTINCT d.work_date) days
  FROM subscriptions s LEFT JOIN user_day d ON d.team_id=s.team_id
       AND d.work_date >= DATE(s.trial_start_at) AND d.work_date < DATE(s.trial_start_at) + INTERVAL 7 DAY
  WHERE s.trial_end_at <= '2024-10-10'
    AND (s.subscribe_at IS NULL OR s.subscribe_at >= s.trial_start_at + INTERVAL 7 DAY)
  GROUP BY s.team_id, converted)
SELECT CASE WHEN days=0 THEN '1: no logged days' WHEN days<=2 THEN '2: 1-2 days'
            WHEN days<=4 THEN '3: 3-4 days' ELSE '4: 5+ days' END first_week,
  COUNT(*) teams, ROUND(100*AVG(converted),1) conversion_pct, ROUND(AVG(users),1) avg_users
FROM t GROUP BY first_week ORDER BY first_week;

-- Q12 Time from subscribing to disablement. Why: when retention effort is most needed.
-- Raw distribution only: newer subscribers have had less time to reach later bands.
SELECT CASE WHEN m<3 THEN '1: <3 months' WHEN m<6 THEN '2: 3-5' WHEN m<12 THEN '3: 6-11' ELSE '4: 12+' END lifetime,
  COUNT(*) teams
FROM (SELECT TIMESTAMPDIFF(MONTH,subscribe_at,disabled_at) m FROM subscriptions
      WHERE status='disabled' AND subscribe_at IS NOT NULL AND disabled_at IS NOT NULL) x
GROUP BY lifetime ORDER BY lifetime;

-- Q13 Activity before disablement. Why: does usage fall early enough to act as a warning?
WITH c AS (SELECT team_id, DATE(disabled_at) off_date FROM subscriptions
           WHERE status='disabled' AND subscribe_at IS NOT NULL AND disabled_at IS NOT NULL
             AND subscribe_at <= disabled_at - INTERVAL 180 DAY AND offer IN ('time','budget')),
w AS (SELECT 1 w, '180-151 days before' label, 180 a, 151 b UNION ALL SELECT 2,'90-61',90,61
      UNION ALL SELECT 3,'60-31',60,31 UNION ALL SELECT 4,'30-1',30,1),
t AS (SELECT w.w, w.label, c.team_id, COUNT(d.work_date) user_days
      FROM c CROSS JOIN w LEFT JOIN user_day d ON d.team_id=c.team_id
        AND d.work_date BETWEEN c.off_date - INTERVAL w.a DAY AND c.off_date - INTERVAL w.b DAY
      GROUP BY w.w, w.label, c.team_id)
SELECT label, COUNT(*) teams, ROUND(AVG(user_days),1) avg_user_days,
  ROUND(100*AVG(user_days=0),1) pct_teams_silent
FROM t GROUP BY w, label ORDER BY w;

-- Q14 Monthly user retention cohorts (cohort = month of first valid entry). Why: do users keep coming back?
-- A cell is NULL when that month has not been fully observed.
WITH m AS (SELECT DISTINCT user_id, PERIOD_DIFF(DATE_FORMAT(work_date,'%Y%m'),'200001') mi
           FROM user_day WHERE work_date < '2024-10-01'),
f AS (SELECT user_id, MIN(mi) c FROM m GROUP BY user_id),
r AS (SELECT f.c, m.mi - f.c k, COUNT(*) users FROM m JOIN f USING (user_id) GROUP BY f.c, k),
s AS (SELECT c, MAX(IF(k=0,users,0)) n, MAX(IF(k=1,users,0)) m1, MAX(IF(k=3,users,0)) m3,
             MAX(IF(k=6,users,0)) m6, MAX(IF(k=12,users,0)) m12 FROM r GROUP BY c),
e AS (SELECT PERIOD_DIFF('202409','200001') last_mi)
SELECT DATE_FORMAT('2000-01-01' + INTERVAL c MONTH,'%Y-%m') cohort, n users,
  IF(c+1<=last_mi, ROUND(100*m1/n,1), NULL) m1_pct, IF(c+3<=last_mi, ROUND(100*m3/n,1), NULL) m3_pct,
  IF(c+6<=last_mi, ROUND(100*m6/n,1), NULL) m6_pct, IF(c+12<=last_mi, ROUND(100*m12/n,1), NULL) m12_pct
FROM s CROSS JOIN e WHERE c >= PERIOD_DIFF('202301','200001') ORDER BY c;

-- Q15 Monthly new, retained, reactivated and lapsed users. Why: explains why MAU moves.
WITH m AS (SELECT DISTINCT user_id, PERIOD_DIFF(DATE_FORMAT(work_date,'%Y%m'),'200001') mi
           FROM user_day WHERE work_date < '2024-10-01'),
x AS (SELECT user_id, mi, LAG(mi) OVER (PARTITION BY user_id ORDER BY mi) prev,
             LEAD(mi) OVER (PARTITION BY user_id ORDER BY mi) nxt FROM m),
a AS (SELECT mi, SUM(prev IS NULL) new_u, SUM(IFNULL(prev=mi-1,0)) retained,
             SUM(IFNULL(prev<mi-1,0)) reactivated FROM x GROUP BY mi),
l AS (SELECT mi+1 mi, SUM(nxt IS NULL OR nxt>mi+1) lapsed FROM x GROUP BY mi+1)
SELECT DATE_FORMAT('2000-01-01' + INTERVAL a.mi MONTH,'%Y-%m') month, new_u, retained, reactivated, lapsed
FROM a JOIN l USING (mi) WHERE a.mi >= PERIOD_DIFF('202401','200001') ORDER BY a.mi;

-- Q16 Entry source adoption by year. Why: the only feature-usage signal in the data.
SELECT YEAR(work_date) yr, source, COUNT(*) entries, COUNT(DISTINCT user_id) users,
  ROUND(100*COUNT(*)/SUM(COUNT(*)) OVER (PARTITION BY YEAR(work_date)),1) pct_entries
FROM declarations WHERE work_date BETWEEN '2020-01-01' AND '2024-10-10'
  AND duration_ns>0 AND duration_ns<86400000000000
GROUP BY yr, source ORDER BY yr, entries DESC;

-- Q17 Project budget performance. Why: how often customers overrun budgets.
-- Only projects with a budget and time; negatives drop out. Median ratio resists outliers.
WITH p AS (SELECT elapsed_h/planned_h ratio FROM project_hours WHERE planned_h>0 AND elapsed_h>0),
r AS (SELECT ratio, ROW_NUMBER() OVER (ORDER BY ratio) rn, COUNT(*) OVER () n FROM p)
SELECT CASE WHEN ratio<0.9 THEN '1 Under 90% of budget' WHEN ratio<=1.1 THEN '2 Within 90-110%'
            ELSE '3 Over 110%' END band, COUNT(*) projects, ROUND(100*COUNT(*)/MAX(n),1) pct,
  (SELECT ROUND(AVG(ratio),2) FROM r WHERE rn IN (FLOOR((n+1)/2), CEIL((n+1)/2))) overall_median_ratio
FROM r GROUP BY band ORDER BY band;

-- Q18 Task budget performance (leaf tasks only, to avoid double counting containers).
SELECT CASE WHEN h.planned_h<=4 THEN '1: <=4h' WHEN h.planned_h<=16 THEN '2: 4-16h'
            WHEN h.planned_h<=80 THEN '3: 16-80h' ELSE '4: >80h' END budget_size,
  COUNT(*) tasks, ROUND(100*AVG(h.elapsed_h > 1.1*h.planned_h),1) pct_over_110
FROM task_hours h JOIN tasks t ON t.id=h.id
WHERE t.is_container=0 AND h.planned_h>0 AND h.elapsed_h>0 GROUP BY budget_size ORDER BY budget_size;

-- Q19 Do teams that set budgets engage more? Why: tests the value of the budgeting feature (association only).
WITH b AS (SELECT p.team_id, MAX(h.planned_h>0) has_budget
           FROM projects p JOIN project_hours h ON h.id=p.id GROUP BY p.team_id),
a AS (SELECT team_id, COUNT(DISTINCT user_id) users, COUNT(*) days FROM user_day
      WHERE work_date BETWEEN '2024-07-13' AND '2024-10-10' GROUP BY team_id)
SELECT b.has_budget, COUNT(*) teams, ROUND(100*AVG(a.team_id IS NOT NULL),1) pct_active_last_90d,
  ROUND(SUM(a.days)/SUM(a.users),1) days_per_active_user
FROM b LEFT JOIN a ON a.team_id=b.team_id GROUP BY b.has_budget;
