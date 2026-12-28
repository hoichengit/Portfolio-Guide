# Working notes and monthly handover

**Decision.** Choose the first store to investigate and decide whether the three-month trend improves monthly sales forecasts. The audience is the operations manager. This is an independent replay of 2015 trading. The dates below are data cutoffs.

## Evidence trail

| Stage | Work and outcome | Evidence |
|---|---|---|
| Import | Extracted train.csv and store.csv from the [Kaggle mirror](https://www.kaggle.com/datasets/pratyushakar/rossmann-store-sales) of the [competition](https://www.kaggle.com/competitions/rossmann-store-sales). No changes to raw files. | [Loader](run.py), [SQL](review.sql) |
| Validation | Unique daily and store keys. No unmatched stores or sales on closed days. The 54 open days with zero sales remain under review. | [Checks](audit.csv) |
| May close | Removed 182 locations from comparison for coverage or trading requirements. Ranked 933 by euro change and kept the same three for both updates. | [Ranking](ranking.csv), [context](context.csv) |
| Diagnosis | The decline at 971 was concentrated in fewer days open. Customer counts per day drove the largest negative effect at 57 and 169. | [Breakdown](bridge.csv), [calendar](closures.csv) |
| Promotion review | Compared like weekdays within stores and months. Omitted holiday dates and groups lacking both promotional and ordinary observations. Campaign selection remains uncontrolled. | [Matched means](promo.csv) |
| May forecast | Recorded two estimates per site for June and July using data through May. | [Dated forecasts](forecasts.csv), [May report](May.pdf) |
| June close | All three stores beat forecast. Replaced March with June in the growth calculation, retaining the May vintage. | [June report](June.pdf) |
| July check | Store 169 missed the June estimate by −€22,106. At 57 and 971 the model underforecast by €60,209 and €36,307. | [Errors](errors.csv), [WAPE](score.csv) |
| Sign-off checks | Source days, open flags, customers, sales and promotion splits reconcile. All bridge residuals round to zero cents. | [Controls](controls.csv), [monthly inputs](monthly.csv) |

## Unresolved questions

| Evidence | Priority and next action | Status |
|---|---|---|
| Store 169 recorded 14,070 customers over 27 open days in July against 18,847 over 26 last July. | First priority. Ask the manager to compare till counts and local events by weekday. | Cause unknown |
| Store 57 traded on only 17 days in June 2014. On 1 July 2014 it was flagged open with no sales. | Ask operations to verify the prior-year calendar before extrapolating. | Kept as reported |
| Store 971 shows zero customers and sales on 15 May after 12 dates marked closed. | Check reopening and till status. It counts as one of 14 open days. Excluding it would change the driver split. | [Flagged rows](exceptions.csv) |
| No gross margin, campaign expense or customer-level identifiers. | Ask finance for cost records before assessing profit. Daily counts cannot identify unique shoppers across dates. | Outside this dataset |

## How to repeat the close

1. Keep the original [workbook](Rossmann.xlsx) and the prior forecast export. Use a copy for the replay. Run the [importer](run.py) as described in the [project guide](README.md). It regenerates the twelve result files for this historical period.
2. Match each store and month in [monthly.csv](monthly.csv) to Actuals. Columns B and C identify the store and month. D through J contain calendar rows, open days, customers, sales, promotional days, promotional sales and ordinary sales, in that order. Paste values only. Never sort the inputs independently.
3. To replay the close, clear D through J for June and July on the copy (rows 25–26, 44–45 and 63–64). Restore June values first, then July. Keep the May forecast for comparison. Recheck the three store IDs and the monthly totals after each load.
4. On Review select Rolling or Prior year in C5. The July total in D21 should switch between €565,618 and €673,452. Actual sales should stay at €640,027. Verify the checks and compare forecast errors to the CSV.
5. Archive the old report and record new evidence separately. This workbook covers the specified months. Extending beyond July requires new observed sales, new period rows, a shifted SQL horizon and revised checks. Competition test dates lack sales.

## Reading the calculations

The denominator for average spend is total customers. Divide customers by open days for daily traffic. Every bridge changes days first, then traffic, then spend. Forecast variance is actual less forecast. The comparison uses absolute error at each store before aggregation. Figures in the briefs are rounded for readability. The model and SQL retain precision.

For example, the 16 May record at 971 contributes €10,009 and 1,177 customers to €143,153 and 14,944 customers for the month. May sales enter the March–May total of €592,578. Dividing by €605,312 last year and multiplying by June 2014 sales of €198,301 gives a June forecast of €194,129. The observed €218,376 leaves a positive variance of €24,247.

## Source fingerprints

- train.csv SHA-256 `f6e4597c142d7d909a13d53b68a8e85c00b9a4c7b5ff40adbb37d6829cc1f4cc`
- store.csv SHA-256 `f56bd124a2849489e6bbb5c000f5fc9640204355e316475c918ae4d089afb344`

Only derived results are distributed. The source archive is available from Kaggle. [Watch the walkthrough](walkthrough.mp4) or read the [timed transcript](transcript.txt).
