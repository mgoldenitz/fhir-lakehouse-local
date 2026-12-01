-- Same as dim_patient in 03_gold_and_checks.py, plus ORDER BY for a stable row order.
SELECT patient_key, gender, birth_date_shifted, state, race, ethnicity,
       deceased_ts_shifted IS NOT NULL AS is_deceased
FROM {{ source('silver', 'patients') }}
ORDER BY patient_key
