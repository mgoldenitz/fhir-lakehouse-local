-- Same as fact_encounters in 03_gold_and_checks.py.
SELECT e.encounter_key, e.patient_key, e.class_code, e.type_snomed_code, e.type_display,
       e.reason_snomed_code, e.reason_display, e.start_ts, e.end_ts,
       round(date_diff('minute', e.start_ts, e.end_ts) / 1440.0, 2) AS length_of_stay_days,
       date_sub('year', p.birth_date_shifted, CAST(e.start_ts AS DATE)) AS age_at_start
FROM {{ source('silver', 'encounters') }} e JOIN {{ source('silver', 'patients') }} p USING (patient_key)
