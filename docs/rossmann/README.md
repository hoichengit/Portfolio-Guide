# Rossmann store performance and rolling sales forecast

[Open the interactive case study](https://hoichengit.github.io/Portfolio-Guide/rossmann/) · [Excel model](Rossmann.xlsx) · [May review](May.pdf) · [June update](June.pdf) · [Video](walkthrough.mp4) · [Transcript](transcript.txt)

**Which stores should operations investigate first?** Three locations recorded a combined €204,782 year-on-year sales decline in May 2015. Investigate daily customer counts at 57 and 169. At 971, confirm the closure dates before changing the demand forecast.

![May sales bridge for three Rossmann stores](preview.png)

Independent analysis by Hoi Chun Chen. This retrospective uses the [Rossmann competition](https://www.kaggle.com/competitions/rossmann-store-sales/data) data from a [public Kaggle copy](https://www.kaggle.com/datasets/pratyushakar/rossmann-store-sales). No simulated transactions, budget, margin or campaign response. All sales amounts are treated as EUR. The reports are independent reconstructions, not company-issued documents.

## What the update changed

| Forecast made | Target | Forecast | Actual | Rolling WAPE | Prior year WAPE |
|---|---|---:|---:|---:|---:|
| May | June | €554,773 | €610,902 | 9.19% | 15.59% |
| May | July | €560,707 | €640,027 | 19.25% | 20.55% |
| June | July | €565,618 | €640,027 | 18.53% | 20.55% |

[Absolute and signed errors by store](errors.csv) · [Issue log and refresh procedure](Log.md) · [Complete SQL](review.sql) · [Import and checks](run.py)

## Reproduce the analysis

Download the Kaggle files above and extract train.csv and store.csv into a separate folder. Download this project or clone the repository. In docs/rossmann, use Python 3.10+ with SQLite 3.25+.

```sh
python3 run.py /path/to/extracted/files
```

The script loads the source into memory and rebuilds the twelve CSV outputs in this directory. It leaves the workbook, reports and site unchanged. Use a working copy for a new run. The competition test file has no actual sales and is excluded.

## Analysis log and executable SQL

### 1. Check the daily records

I joined the 1,017,209 observations to 1,115 store IDs. Both unique indexes succeeded, every store matched and the join preserved total sales of €5,873,180,623. All 54 open days with zero sales remain in the data. Ask the data owner to verify them before treating zero as a closure.

[View audit.csv](audit.csv)

```sql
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
```

### 2. Build one row per store and month

I kept closed dates to distinguish missing reporting from zero trading. Days records the number of calendar rows. Open days counts the rows flagged open. Customers is the sum of reported daily counts. A shopper may appear on multiple days. The selected extract contains 57 store-months.

[View monthly.csv](monthly.csv)

```sql
-- 02. Keep closed days in the calendar. Count promotions only on open days.
CREATE TABLE months AS
SELECT store, substr(date,1,7) AS month, count(*) AS days,
       sum(open) AS open_days, sum(customers) AS customers, sum(sales) AS sales,
       sum(open*promo) AS promo_days, sum(sales*promo) AS promo_sales,
       sum(sales*(1-promo)) AS nonpromo_sales
FROM daily WHERE date>='2014-01-01'
GROUP BY store, substr(date,1,7);
```

### 3. Choose sites before checking June

I required all 516 dates from January 2014 through May 2015, with trading and customers in each month. I ranked the 933 eligible sites by the largest euro decline against May 2014. The three selected sites are exceptions and cannot represent the chain. June and July play no part in the ranking.

[View ranking.csv](ranking.csv)

```sql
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
```

### 4. Explain the sales gap

Sales equals days open × customers per open day × spend per customer. I changed each factor in that order, holding the remaining factors at last year’s rates. The sequence assigns interactions to the later steps. All nine comparisons reconcile to within one cent. The effects explain the arithmetic, not the underlying cause.

[View bridge.csv](bridge.csv)

```sql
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
```

### 5. Compare similar promotion days

For January to May 2015 I paired open days in the same store, month and weekday, excluding state and school holidays. I retained only groups with both types of day and weighted both means by promotional days. At 57, 52 matched promotion days averaged €11,224 against €7,385 on comparable ordinary days. Timing and product mix could explain some of that gap. No campaign costs or causal return can be inferred.

[View promo.csv](promo.csv)

```sql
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
```

### 6. Save two dated forecasts

At the May close I multiplied last year’s June and July sales by March–May 2015 sales divided by March–May 2014 sales, separately for each site. At the June close I switched to April–June to revise July. I kept both forecasts and the same-month prior-year benchmark. Future customer counts, promotions and opening status never enter these estimates.

[View forecasts.csv](forecasts.csv)

```sql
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
```

### 7. Compare forecasts with recorded sales

I measured weighted absolute percentage error (WAPE) by summing the absolute store misses and dividing by total observed sales. In June the forecast fell short at all three sites. In July the update cut WAPE from 19.25% to 18.53%. The improvement over the 20.55% benchmark came from 169 alone. More periods and a broader sample are needed before changing the forecasting method across the chain.

[View score.csv](score.csv)

```sql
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
```

### 8. Reconcile the export

I independently totalled source days, sales, customers and open flags for each selected store. All differences against the monthly export are zero. Sales on promotion and ordinary days also add back to total sales. The workbook uses these monthly records as inputs.

[View controls.csv](controls.csv)

```sql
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
```

### 9. Investigate the closure at 971

A second pass over the daily records found 12 consecutive dates marked closed from 3 to 14 May, including weekends. Ask operations for the closure log. This explains the calendar difference without assuming a refurbishment or attributing the decline to customers leaving.

[View closures.csv](closures.csv)

```sql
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
```

### 10. Check the broader context

Of the 933 eligible stores, 680 reported lower sales. Combined sales fell from €164,450,752 to €159,560,512, down 2.97%. The three selected stores fell 29.13% together. Ranking by euros gives larger stores more weight. A percentage ranking would answer a different question.

[View context.csv](context.csv)

```sql
-- 10. Compare the cohort with all eligible stores, including stores with gains.
CREATE TABLE context AS
SELECT count(*) AS eligible,sum(change_eur<0) AS declining,
       sum(current_sales) AS may_sales,sum(prior_sales) AS last_may,
       sum(change_eur) AS net_change FROM ranking;
```

### 11. Trace the first day marked open

On 15 May 2015 store 971 was marked open with no sales and no customers. On 16 May it recorded €10,009 from 1,177 customers. Retaining the 15th puts 14 days in the May denominator, so the 14,944 customers average 1,067 per open day. Verify the trading log before changing this rate. Store 57 also has a flagged day on 1 July 2014, in the benchmark period.

[View exceptions.csv](exceptions.csv)

```sql
-- 11. Trace open days with zero sales to the source and inspect the next day.
CREATE TABLE exceptions AS
SELECT d.store,d.date,d.open,d.sales,d.customers,n.date AS next_date,
       n.open AS next_open,n.sales AS next_sales,n.customers AS next_customers
FROM daily d JOIN selected s ON d.store=s.store
LEFT JOIN daily n ON n.store=d.store AND n.date=date(d.date,'+1 day')
WHERE d.open=1 AND d.sales=0 AND d.date>='2014-01-01'
ORDER BY d.date;
```
