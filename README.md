# Housing SQL Data Cleaning and Analysis

A data quality audit and analysis of 20,640 California neighborhood records, written in T-SQL for SQL Server.

Each row is a census block group (a neighborhood summary), not an individual home.

## Project goals

1. Audit the data for missing values, duplicates, impossible values, capped values and outliers.
2. Clean it without destroying information: problem rows are flagged, not deleted.
3. Answer practical questions about price, income, affordability and crowding.

## Cleaning summary

| Issue | Rows | Action |
|---|---|---|
| Missing `total_bedrooms` | 207 | Imputed using each area's bedroom-to-room ratio; flagged in `bedrooms_imputed` |
| Duplicate rows | 0 | None needed |
| Capped house values (500,001) | 965 | Flagged in `is_value_capped` |
| Capped ages (52) | 1,273 | Flagged in `is_age_capped` |
| Inconsistent rows (e.g. bedrooms > rooms) | 5 | Flagged in `is_suspect`, kept |
| Outliers (rooms or people per household) | 105 | Flagged in `is_outlier`, kept |

The raw data is preserved in `dbo.housing_backup`, so every change is traceable and reversible.

## Key decisions

- **Ratio imputation instead of a flat median.** A flat group median gave some small neighborhoods more bedrooms than rooms. Scaling by `total_rooms` removed those errors.
- **Flag, don't delete.** Capped values and outliers may be real, so analysts can include or exclude them.
- **Caps are likely, not confirmed.** They are based on the pile-up at the maximum and public descriptions of this dataset, not on confirmation from the data owner.
- **Outlier cutoffs are judgment calls.** I used more than 20 rooms or more than 10 people per household. These are my choices, not rules from the data.

## Analysis questions

`housing_analysis.sql` answers five questions:

1. How much more do coastal areas cost than inland areas?
2. How strongly does income track price?
3. Where is housing least affordable (price-to-income ratio)?
4. Where is housing most crowded?
5. Where are the premium (capped) neighborhoods?

## Findings

<!-- Replace this section with your own results from housing_analysis.sql, one or two sentences per question. Delete this comment when done. -->

## Limitations

- The data comes from the 1990 census, so it shows relationships, not current prices.
- Prices above 500k are capped, so premium areas are understated.
- `ISLAND` has about 5 rows, so its averages are unreliable.
- The price-to-income ratio assumes `median_income` is in tens of thousands of dollars, as documented for this dataset.

## Data source

Source: <link to where you downloaded the data>. This is a widely redistributed version of the Pace and Barry (1997) dataset, built from the 1990 US census. It has an added `ocean_proximity` column and may have had values removed before I received it, so it was not raw data.

Pace, R.K. and Barry, R. (1997). Sparse Spatial Autoregressions. Statistics & Probability Letters, 33, 291-297.

The dataset file is not included in this repository.

## Files

| File | Purpose |
|---|---|
| `housing_data_cleaning.sql` | Full cleaning script, in order |
| `housing_analysis.sql` | Analysis queries |

## How to run

1. Load the dataset into SQL Server as `HOUSING_DC.dbo.housing`.
2. Run `housing_data_cleaning.sql` in SSMS, section by section.
3. Run `housing_analysis.sql` to reproduce the analysis.

## Tools

SQL Server, T-SQL, SQL Server Management Studio.


