-- Same as fact_lab_observations in legacy/03_gold_and_checks.py.
SELECT o.observation_key, o.component_index, o.patient_key, o.encounter_key,
       p.gender,
       {{ full_years('p.birth_date_shifted', 'CAST(o.observation_ts AS DATE)') }} AS age_at_obs,
       o.category, o.loinc_code, o.test_name, o.numeric_value, o.unit, o.observation_ts
FROM {{ ref('stg_observations') }} o JOIN {{ ref('stg_patients') }} p USING (patient_key)
WHERE o.numeric_value IS NOT NULL AND o.loinc_code IS NOT NULL
