

USE StreamFlix
----cleaned csv files imported
----check  row counts
SELECT COUNT(*) FROM subscribers;
SELECT COUNT(*) FROM titles;
SELECT COUNT(*) FROM watch_history;
SELECT COUNT(*) FROM ratings;
SELECT COUNT(*) FROM reviews;
SELECT COUNT(*) FROM watchlist;


----------KPI CALCULATIONS--------


------1. Total Watch Hours
SELECT ROUND(SUM(watch_duration_min)/60.0,1) AS total_watch_hours FROM watch_history;
--cross check:add up the per title hours from titles table
SELECT ROUND(SUM(total_watch_hours),1) AS total_from_titles_table FROM titles;

--Result: 3,333,467.7 hours (the per-title column in titles gives 3,333,473; the gap is rounding)
--meaning: the total size of the platform's viewing


------2. Active Rate
SELECT is_active, COUNT(*) AS subscribers 
FROM subscribers
GROUP BY is_active;

---count the active subscribers, divide by all subscribers, and turn it into percentage
SELECT COUNT(*) AS total_subscribers,
  SUM(CASE WHEN is_active = 1 THEN 1 ELSE 0 END) AS active_subscribers,
  ROUND( 100.0 * SUM(CASE WHEN is_active=1 THEN 1 ELSE 0 END) / COUNT(*),2) AS active_rate_pct
  FROM subscribers;

-- Result: 74.66% (11,199 of 15,000)
-- Meaning: target met. About 3 in 4 subscribers are still active.


-----3. Churn Rate
SELECT COUNT(*) AS total_subscribers,
       SUM(CASE WHEN is_active = 0 THEN 1 ELSE 0 END) AS inactive_subscribers,
       ROUND(100.0 * SUM(CASE WHEN is_active = 0 THEN 1 ELSE 0 END) /COUNT(*),2) AS churn_rate_pct
       FROM subscribers;

-- Result: 25.34% (3,801 of 15,000)
-- Meaning: target met. Active rate and churn rate add up to 100%.


-----4. Average completion rate
SELECT ROUND(AVG(completion_pct),2) AS avg_completion_rate FROM watch_history;
-- Result: 65.31% (target > 60%)
-- Meaning: target met. On average, viewers watch about two-thirds of a title.


----5. Monthly recurring revenue
---sum(monthly price) for active subscribers
SELECT SUM(monthly_price_usd) AS MRR
FROM subscribers
WHERE is_active='TRUE';

-- Result: $175,868.51
-- Meaning: the money earned each month from active subscribers.


-----6. Average Revenue per active user(ARPU)
SELECT ROUND(SUM(CASE WHEN is_active = 1 THEN monthly_price_usd ELSE 0 END)
            /SUM(CASE WHEN is_active = 1 THEN 1 ELSE 0 END),2) AS arpu_usd
FROM subscribers;

-- Result: $15.70
-- Meaning: the average monthly revenue per active subscriber.


-----7. Average watchtime per subscriber
--total watch hours / active subscribers
SELECT ROUND(
    (SELECT SUM(watch_duration_min)/60.0 FROM watch_history)
    /(SELECT COUNT(*) FROM subscribers WHERE is_active = 1),2) AS avg_watch_hours_subscriber;

-- Result: 297.66 hours
-- Note: the total includes hours watched by churned subscribers, but only active subscribers
--       are counted, so this overstates what an active subscriber watches.
--       On an active-only basis the figure is about 223 hours.
-- Meaning: shows how engaged the average subscriber is.


-----8. Watchlist Conversion(watch/watchlist entries * 100)
SELECT ROUND(100.00 *
            (SELECT COUNT(*) FROM watchlist WHERE watched = 'TRUE')
           /(SELECT COUNT(*) FROM watchlist),2) AS watchlist_conversion;

-- Result: 46.23%
-- Meaning: target met. Almost half of the titles subscribers save are later watched.


-----9. Hit Concentration	(Plays from top 10% titles ÷ Total × 100)
SELECT CAST(ROUND(100.0 * SUM(top_plays)/(SELECT SUM(total_plays) FROM titles),2) AS DECIMAL(5,2))
           AS hit_concentration_pct
FROM (
      SELECT TOP 10 PERCENT total_plays AS top_plays
      FROM titles
      ORDER BY total_plays DESC)AS top_titles;

-- Result: 30.99%
-- Meaning: the top 10% of titles earn about 31% of plays, and the other 90% carry about 69%,
--          so concentration risk is moderate.


-----10. Originals Share of Hours (Hours on Originals ÷ Total Hours × 100)
SELECT CAST(100.0 * SUM(CASE WHEN is_original = 'TRUE' THEN total_watch_hours ELSE 0 END)
           /SUM(total_watch_hours) AS DECIMAL(5,2)) AS original_share
FROM titles;

-- Result: 27.17%
-- Meaning: Originals are about 22% of titles but 27% of watch hours, so they get more viewing
--          than their share of the catalogue.
--          1,966 of 9,000 titles are Originals (from Phase 1)



-------Cohort Retention---
-- Set the dataset observation cutoff date
DECLARE @AsOfDate DATE = '2026-06-30';

WITH SubscriberCohorts AS (
    SELECT
        subscriber_id,
        signup_date,
        churn_date,
        DATEFROMPARTS(YEAR(signup_date),
            MONTH(signup_date),1) AS cohort_month
    FROM dbo.subscribers
    WHERE signup_date IS NOT NULL),

RetentionMilestones AS (
    SELECT
        s.subscriber_id,
        s.cohort_month,
        s.churn_date,
        s.signup_date,
        m.months,
        DATEADD(MONTH, m.months, s.signup_date) AS milestone_date
    FROM SubscriberCohorts s
    CROSS JOIN (VALUES (3), (6), (12)) m(months)),

RetentionStatus AS (
    SELECT
        subscriber_id,
        cohort_month,
        months,
        CASE
            WHEN churn_date IS NULL
                 OR churn_date > milestone_date
            THEN 1
            ELSE 0
        END AS still_active
    FROM RetentionMilestones
    WHERE milestone_date <= @AsOfDate)

    SELECT
    YEAR(cohort_month) AS cohort_year,
    months AS months_after_signup,
    COUNT(DISTINCT subscriber_id) AS eligible_subscribers,
    SUM(still_active) AS active_subscribers,
    CAST(100.0 * SUM(still_active) / NULLIF(COUNT(DISTINCT subscriber_id), 0) AS DECIMAL(5,2)) AS retention_percentage
FROM RetentionStatus
GROUP BY YEAR(cohort_month), months
ORDER BY cohort_year, months;

-- By signup year (3 / 6 / 12 months): 2016: 98.7 / 97.9 / 96.2     2025: 94.6 / 86.9 / 80.1
-- Meaning: most subscribers stay, but newer cohorts keep fewer than older ones. Retention
--          is falling, and the data does not show why.
-- Note: the earliest monthly cohorts are tiny (January 2016 has 4 subscribers), so use yearly figures.


-- ============================================================
-- SUMMARY OF THE 10 KPIs
-- Total Watch Hours 3,333,467.7 | Active Rate 74.66% (>70%, met) | Churn Rate 25.34% (<30%, met)
-- Avg Completion 65.31% (>60%, met) | MRR $175,868.51 | ARPU $15.70
-- Avg Watch Hours per Subscriber 297.66 | Watchlist Conversion 46.23% (>40%, met)
-- Hit Concentration 30.99% | Originals Share of Hours 27.17%




