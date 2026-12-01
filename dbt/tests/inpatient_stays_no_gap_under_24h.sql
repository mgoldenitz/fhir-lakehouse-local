-- Rule b: after the merge, no two stays of one patient may be less than 24 hours apart (or overlap).
SELECT * FROM (
    SELECT patient_key, encounter_key, start_ts,
           lag(end_ts) OVER (PARTITION BY patient_key ORDER BY start_ts) AS prev_end
    FROM {{ ref('int_inpatient_stays') }}
) WHERE start_ts - prev_end < INTERVAL 24 HOUR
