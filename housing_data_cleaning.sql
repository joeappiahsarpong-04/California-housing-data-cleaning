/* ==================================================================
   Project:   California Housing - Data Cleaning
   Database:  HOUSING_DC          Table: dbo.housing
   Purpose:   Auditing and cleaning the data before any analysis.

   Approach:  - Original data is preserved in dbo.housing_backup.
              - Problem rows are FLAGGED, never deleted, so every
                change is traceable and can be reversed.
              
Results on the 20,640-row dataset:
     Missing total_bedrooms ....... 207 (imputed, flagged)
     Duplicate rows ............... 0
     Capped house values .......... 965 (flagged)
     Capped ages .................. 1,273 (flagged)
     Inconsistent rows ............ 5 (flagged)
     Outliers ..................... 105 (flagged)
   ================================================================== */

/* ------------------------------------------------------------------
   1. DATASET OVERVIEW
   ------------------------------------------------------------------ */
-- Row count
SELECT COUNT(*) AS total_records
FROM dbo.housing;

-- Column count (TABLE_NAME lives in INFORMATION_SCHEMA.COLUMNS,
-- not in the housing table itself)
SELECT COUNT(*) AS total_columns
FROM INFORMATION_SCHEMA.COLUMNS
WHERE TABLE_SCHEMA = 'dbo'
  AND TABLE_NAME   = 'housing';
GO

/* ------------------------------------------------------------------
   --2. Any Missing Values?
   Only total_bedrooms is nullable. COUNT(col) skips NULLs, so
   COUNT(*) - COUNT(col) gives the NULL count for each column.
   ------------------------------------------------------------------ */
SELECT
    COUNT(*) - COUNT(longitude)          AS null_longitude,
    COUNT(*) - COUNT(latitude)           AS null_latitude,
    COUNT(*) - COUNT(housing_median_age) AS null_age,
    COUNT(*) - COUNT(total_rooms)        AS null_rooms,
    COUNT(*) - COUNT(total_bedrooms)     AS null_bedrooms,
    COUNT(*) - COUNT(population)         AS null_population,
    COUNT(*) - COUNT(households)         AS null_households,
    COUNT(*) - COUNT(median_income)      AS null_income,
    COUNT(*) - COUNT(median_house_value) AS null_house_value,
    COUNT(*) - COUNT(ocean_proximity)    AS null_proximity
FROM dbo.housing;

-- Hidden "missing" values: zeros or negatives in total_rooms
SELECT
    SUM(CASE WHEN total_rooms = 0 THEN 1 ELSE 0 END) AS zero_rooms,
    SUM(CASE WHEN total_rooms < 0 THEN 1 ELSE 0 END) AS negative_rooms
FROM dbo.housing;
GO

/* ------------------------------------------------------------------
   3. Total Bedrooms 
   Method: bedrooms = total_rooms x (bedroom-to-room ratio of the
   row's ocean_proximity group).
   Why a ratio and not a flat median: a flat group median gave small
   neighborhoods more bedrooms than rooms. The ratio scales with size.
   Flag: bedrooms_imputed (1 = filled in, 0 = original value).
   ------------------------------------------------------------------ */
IF COL_LENGTH('dbo.housing', 'bedrooms_imputed') IS NULL
    ALTER TABLE dbo.housing ADD bedrooms_imputed BIT NOT NULL DEFAULT 0;
GO  -- GO so the new column exists before the UPDATE below

-- Mark the rows that are about to be filled
UPDATE dbo.housing
SET bedrooms_imputed = 1
WHERE total_bedrooms IS NULL;

-- Ratio per group, computed from original (non-imputed) rows only
SELECT ocean_proximity,
       SUM(total_bedrooms) * 1.0 / SUM(total_rooms) AS bedroom_ratio
INTO #ratio
FROM dbo.housing
WHERE total_bedrooms IS NOT NULL
GROUP BY ocean_proximity;

UPDATE h
SET h.total_bedrooms = ROUND(h.total_rooms * r.bedroom_ratio, 0)
FROM dbo.housing AS h
JOIN #ratio AS r ON h.ocean_proximity = r.ocean_proximity
WHERE h.total_bedrooms IS NULL;

DROP TABLE #ratio;
GO

-- Verify: expect 0 missing and 207 imputed
SELECT
    COUNT(*) - COUNT(total_bedrooms)                        AS missing_after,
    SUM(CASE WHEN bedrooms_imputed = 1 THEN 1 ELSE 0 END)   AS rows_imputed
FROM dbo.housing;
GO

/* ------------------------------------------------------------------
   4. DUPLICATES
   Compare all data columns (flag columns excluded on purpose).
   Result: 0 duplicates, nothing removed.
   ------------------------------------------------------------------ */
SELECT
    COUNT(*) AS total_rows,
    COUNT(*) - COUNT(DISTINCT CONCAT_WS('|', longitude, latitude, housing_median_age,
        total_rooms, total_bedrooms, population, households,
        median_income, median_house_value, ocean_proximity)) AS duplicate_rows
FROM dbo.housing;

/* If duplicates are ever found, keep one copy of each:
WITH numbered AS (
    SELECT ROW_NUMBER() OVER (
               PARTITION BY longitude, latitude, housing_median_age, total_rooms,
                            total_bedrooms, population, households,
                            median_income, median_house_value, ocean_proximity
               ORDER BY (SELECT NULL)) AS rn
    FROM dbo.housing
)
DELETE FROM numbered WHERE rn > 1;
*/
GO

/* ------------------------------------------------------------------
   5. CAPPED VALUES
   median_house_value = 500001 and housing_median_age = 52 pile up at
   the maximum and look like ceilings, not real values.
   Basis: pile-up in the data plus the public documentation of this
   dataset. NOT confirmed by the data owner, so treat as "likely capped".
   Flags: is_value_capped, is_age_capped. Rows are kept.
   ------------------------------------------------------------------ */
-- Evidence: the cap value should top the frequency list
SELECT TOP 5 median_house_value, COUNT(*) AS rows_count
FROM dbo.housing
GROUP BY median_house_value
ORDER BY rows_count DESC;

IF COL_LENGTH('dbo.housing', 'is_value_capped') IS NULL
    ALTER TABLE dbo.housing ADD is_value_capped BIT NOT NULL DEFAULT 0;
IF COL_LENGTH('dbo.housing', 'is_age_capped') IS NULL
    ALTER TABLE dbo.housing ADD is_age_capped BIT NOT NULL DEFAULT 0;
GO

UPDATE dbo.housing
SET is_value_capped = CASE WHEN median_house_value >= 500001 THEN 1 ELSE 0 END,
    is_age_capped   = CASE WHEN housing_median_age = 52      THEN 1 ELSE 0 END;
GO

-- Verify: expect 965 and 1,273
SELECT SUM(CAST(is_value_capped AS INT)) AS value_flagged,
       SUM(CAST(is_age_capped   AS INT)) AS age_flagged
FROM dbo.housing;
GO

/* ------------------------------------------------------------------
   6. IMPOSSIBLE / INCONSISTENT VALUES
   Checks: bedrooms > rooms, rooms < households, population < households.
   5 rows remain after the ratio imputation. They come from the
   original data, so they are kept and flagged in is_suspect.
   ------------------------------------------------------------------ */
IF COL_LENGTH('dbo.housing', 'is_suspect') IS NULL
    ALTER TABLE dbo.housing ADD is_suspect BIT NOT NULL DEFAULT 0;
GO

UPDATE dbo.housing
SET is_suspect = CASE WHEN total_bedrooms > total_rooms
                        OR total_rooms     < households
                        OR population      < households
                      THEN 1 ELSE 0 END;
GO

-- Range checks on the remaining columns: expect all zeros
SELECT
    SUM(CASE WHEN households   <= 0 THEN 1 ELSE 0 END)          AS bad_households,
    SUM(CASE WHEN population   <= 0 THEN 1 ELSE 0 END)          AS bad_population,
    SUM(CASE WHEN median_income <= 0 THEN 1 ELSE 0 END)         AS bad_income,
    SUM(CASE WHEN longitude NOT BETWEEN -125 AND -114 THEN 1 ELSE 0 END) AS bad_longitude,
    SUM(CASE WHEN latitude  NOT BETWEEN 32 AND 43     THEN 1 ELSE 0 END) AS bad_latitude
FROM dbo.housing;

-- Verify: expect 5 suspect rows and 0 rows with bedrooms > rooms
SELECT SUM(CAST(is_suspect AS INT)) AS suspect_rows,
       SUM(CASE WHEN total_bedrooms > total_rooms THEN 1 ELSE 0 END) AS bedrooms_more_than_rooms
FROM dbo.housing;
GO

/* ------------------------------------------------------------------
   7. OUTLIERS
   Cutoffs (judgment calls): > 20 rooms per household, or
   > 10 people per household.
   Many rooms with few people suggests holiday-home areas (probable,
   not confirmed). 10+ people per household may be group housing.
   Rows are kept and flagged in is_outlier (105 rows, about 0.5%).
   ------------------------------------------------------------------ */
IF COL_LENGTH('dbo.housing', 'is_outlier') IS NULL
    ALTER TABLE dbo.housing ADD is_outlier BIT NOT NULL DEFAULT 0;
GO

UPDATE dbo.housing
SET is_outlier = CASE WHEN total_rooms * 1.0 / households > 20   -- many rooms per home
                        OR population * 1.0 / households > 10    -- crowded or group housing
                      THEN 1 ELSE 0 END;
GO

SELECT SUM(CAST(is_outlier AS INT)) AS outlier_rows,
       COUNT(*)                     AS total_rows
FROM dbo.housing;
GO

/* ------------------------------------------------------------------
   8. HOW TO USE THE FLAGS IN ANALYSIS
   Average price on uncapped rows only (premium areas are understated
   in this data because prices above 500k are recorded as 500,001).
   ------------------------------------------------------------------ */
SELECT ocean_proximity,
       COUNT(*)                AS neighborhoods,
       AVG(median_house_value) AS avg_value_uncapped
FROM dbo.housing
WHERE is_value_capped = 0
GROUP BY ocean_proximity
ORDER BY avg_value_uncapped DESC;

