-- 01. Audit the import before joining it to the store dimension.
CREATE UNIQUE INDEX one_day ON daily(store, date);
CREATE UNIQUE INDEX one_store ON stores(store);
CREATE TABLE audit AS
SELECT count(*) AS rows_loaded, count(DISTINCT d.store) AS stores_seen,
       min(date) AS first_day, max(date) AS last_day,
       sum(s.store IS NULL) AS missing_store,
       sum(open=0 AND (sales<>0 OR customers<>0)) AS closed_activity,
       sum(open=1 AND sales=0) AS open_zero,
       sum(sales>0 AND customers=0) AS missing_traffic,
       sum(sales) AS total_sales
FROM daily d LEFT JOIN stores s USING(store);

-- 02. Keep closed days in the calendar. Count promotions only on open days.
CREATE TABLE months AS
SELECT store, substr(date,1,7) AS month, count(*) AS days,
       sum(open) AS open_days, sum(customers) AS customers, sum(sales) AS sales,
       sum(open*promo) AS promo_days, sum(sales*promo) AS promo_sales,
       sum(sales*(1-promo)) AS nonpromo_sales
FROM daily WHERE date>='2014-01-01'
GROUP BY store, substr(date,1,7);

-- 03. Require complete daily coverage and trading in every month through May.
CREATE TABLE ranking AS
WITH eligible AS (
  SELECT store FROM months WHERE month<='2015-05'
  GROUP BY store HAVING sum(days)=516 AND min(open_days)>0 AND min(customers)>0
)
SELECT a.store, s.StoreType, s.Assortment, b.sales AS prior_sales,
       a.sales AS current_sales, a.sales-b.sales AS change_eur
FROM eligible e JOIN stores s USING(store)
JOIN months a USING(store) JOIN months b USING(store)
WHERE a.month='2015-05' AND b.month='2014-05'
ORDER BY change_eur, a.store;
CREATE TABLE selected AS
SELECT store FROM ranking ORDER BY change_eur, store LIMIT 3;
CREATE TABLE monthly AS
SELECT m.* FROM months m JOIN selected USING(store) ORDER BY store, month;

-- 04. Sequential bridge in euros. Change days, then daily customers, then spend.
CREATE TABLE bridge AS
WITH pairs AS (
 SELECT a.store,a.month,a.sales-b.sales AS delta,
        (a.open_days-b.open_days)*1.0*b.sales/b.open_days AS calendar_effect,
        (a.customers-a.open_days*1.0*b.customers/b.open_days)
            *b.sales/b.customers AS traffic_effect,
        a.sales-a.customers*1.0*b.sales/b.customers AS spend_effect
 FROM monthly a JOIN monthly b
 ON a.store=b.store AND b.month=strftime('%Y-%m',a.month||'-01','-1 year')
 WHERE a.month>='2015-05'
)
SELECT *, delta-calendar_effect-traffic_effect-spend_effect AS residual
FROM pairs ORDER BY month,store;

-- 05. Pair promotion and ordinary days within store, month and weekday.
-- Drop school and state holidays. Weight matched cells by promotion days.
CREATE TABLE promo AS
WITH cells AS (
 SELECT store, substr(date,1,7) AS month, DayOfWeek,
        sum(promo) AS n, avg(CASE WHEN promo=1 THEN sales END) AS promoted,
        avg(CASE WHEN promo=0 THEN sales END) AS ordinary
 FROM daily JOIN selected USING(store)
 WHERE date BETWEEN '2015-01-01' AND '2015-05-31'
   AND open=1 AND StateHoliday='0' AND SchoolHoliday=0
 GROUP BY store,substr(date,1,7),DayOfWeek
 HAVING min(promo)=0 AND max(promo)=1
)
SELECT store,count(*) AS matched_groups,sum(n) AS promo_days,
       sum(n*promoted)/sum(n) AS promo_daily,
       sum(n*ordinary)/sum(n) AS comparable_daily
FROM cells GROUP BY store ORDER BY store;

-- 06. Fix each forecast before reading outcomes. The target month belongs to last year.
CREATE TABLE forecasts AS
WITH horizon(origin,target) AS (
 VALUES ('2015-05','2015-06'),('2015-05','2015-07'),('2015-06','2015-07')
), trend AS (
 SELECT a.store,h.origin,h.target,sum(a.sales) AS recent,sum(b.sales) AS prior
 FROM horizon h JOIN monthly a
   ON a.month BETWEEN strftime('%Y-%m',h.origin||'-01','-2 months') AND h.origin
 JOIN monthly b ON b.store=a.store
   AND b.month=strftime('%Y-%m',a.month||'-01','-1 year')
 GROUP BY a.store,h.origin,h.target HAVING count(*)=3 AND sum(b.sales)>0
)
SELECT t.*,p.sales AS baseline,p.sales*1.0*t.recent/t.prior AS rolling
FROM trend t JOIN monthly p ON p.store=t.store
 AND p.month=strftime('%Y-%m',t.target||'-01','-1 year')
ORDER BY t.origin,t.target,t.store;

-- 07. Score without letting positive and negative misses cancel each other.
CREATE TABLE errors AS
SELECT f.*,a.sales AS observed, a.sales-f.rolling AS variance,
       abs(a.sales-f.rolling) AS rolling_error,
       abs(a.sales-f.baseline) AS baseline_error
FROM forecasts f JOIN monthly a ON a.store=f.store AND a.month=f.target
ORDER BY f.origin,f.target,f.store;
CREATE TABLE score AS
SELECT origin,target,sum(observed) AS actual,sum(rolling) AS forecast,
       sum(rolling_error)/sum(observed) AS rolling_wape,
       sum(baseline_error)*1.0/sum(observed) AS baseline_wape
FROM errors GROUP BY origin,target ORDER BY origin,target;

-- 08. Reconcile the three-store totals independently to daily inputs.
CREATE TABLE controls AS
SELECT d.store,count(*)-m.days AS day_gap,sum(d.sales)-m.sales AS sales_gap,
       sum(d.customers)-m.customers AS customer_gap,
       sum(d.open)-m.open_days AS open_gap,
       m.sales-m.split AS promo_gap
FROM daily d JOIN (
 SELECT store,sum(days) AS days,sum(sales) AS sales,sum(customers) AS customers,
        sum(open_days) AS open_days,sum(promo_sales+nonpromo_sales) AS split
 FROM monthly GROUP BY store
) m USING(store)
WHERE d.date>='2014-01-01' GROUP BY d.store ORDER BY d.store;

-- 09. Find consecutive closure spells in May. The dates do not explain the reason.
CREATE TABLE closures AS
WITH shut AS (
 SELECT store,date,julianday(date)-row_number() OVER
        (PARTITION BY store ORDER BY date) AS spell
 FROM daily JOIN selected USING(store)
 WHERE date BETWEEN '2015-05-01' AND '2015-05-31' AND open=0
)
SELECT store,min(date) AS first_date,max(date) AS last_date,count(*) AS days_closed
FROM shut GROUP BY store,spell ORDER BY days_closed DESC,store,first_date;

-- 10. Compare the cohort with all eligible stores, including stores with gains.
CREATE TABLE context AS
SELECT count(*) AS eligible,sum(change_eur<0) AS declining,
       sum(current_sales) AS may_sales,sum(prior_sales) AS last_may,
       sum(change_eur) AS net_change FROM ranking;

-- 11. Trace open days with zero sales to the source and inspect the next day.
CREATE TABLE exceptions AS
SELECT d.store,d.date,d.open,d.sales,d.customers,n.date AS next_date,
       n.open AS next_open,n.sales AS next_sales,n.customers AS next_customers
FROM daily d JOIN selected s ON d.store=s.store
LEFT JOIN daily n ON n.store=d.store AND n.date=date(d.date,'+1 day')
WHERE d.open=1 AND d.sales=0 AND d.date>='2014-01-01'
ORDER BY d.date;
