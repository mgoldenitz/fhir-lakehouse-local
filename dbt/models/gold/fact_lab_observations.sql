-- Same as fact_lab_observations in 03_gold_and_checks.py.
SELECT o.observation_key, o.component_index, o.patient_key, o.encounter_key,
       p.gender,
       date_sub('year', p.birth_date_shifted, CAST(o.observation_ts AS DATE)) AS age_at_obs,
       o.category, o.loinc_code, o.test_name, o.numeric_value, o.unit, o.observation_ts
FROM {{ source('silver', 'observations') }} o JOIN {{ source('silver', 'patients') }} p USING (patient_key)
WHERE o.numeric_value IS NOT NULL AND o.loinc_code IS NOT NULL
