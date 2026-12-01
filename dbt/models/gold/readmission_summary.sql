-- One row per stage of the readmission rules (docs/decisions.md).
-- "original" repeats the pre-rule logic on single IMP encounters, so the effect of each rule stays visible.
WITH imp AS (
    SELECT e.patient_key, e.start_ts, e.end_ts, p.deceased_ts_shifted, p.followup_end_ts_shifted
    FROM {{ source('silver', 'encounters') }} e JOIN {{ source('silver', 'patients') }} p USING (patient_key)
    WHERE e.class_code = 'IMP' AND e.end_ts IS NOT NULL
),
original AS (
    SELECT i.patient_key,
           coalesce((SELECT min(n.start_ts) FROM imp n WHERE n.patient_key = i.patient_key AND n.start_ts > i.end_ts)
                    <= i.end_ts + INTERVAL 30 DAY, false) AS readmitted
    FROM imp i
    WHERE (i.deceased_ts_shifted IS NULL OR i.deceased_ts_shifted > i.end_ts)
      AND i.end_ts + INTERVAL 30 DAY <= i.followup_end_ts_shifted
),
stages AS (
    SELECT 1 AS stage_order, 'original' AS stage, patient_key, readmitted FROM original
    UNION ALL
    SELECT 2, 'after transfer merge (rule b)', patient_key, readmitted_30d_any FROM {{ ref('gold_readmission_30d') }}
    UNION ALL
    SELECT 3, 'after planned rule (rule a1)', patient_key, readmitted_30d FROM {{ ref('gold_readmission_30d') }}
)
SELECT stage_order, stage,
       count(*) AS stays,
       sum(readmitted::INT) AS readmitted,
       round(100.0 * avg(readmitted::INT), 1) AS rate_pct,
       count(DISTINCT patient_key) AS patients
FROM stages
GROUP BY stage_order, stage
ORDER BY stage_order
