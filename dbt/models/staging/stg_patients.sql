-- Silver patients, as in legacy/02_silver_transform.py.
WITH bronze AS (SELECT * FROM {{ ref('bronze_latest') }}),
-- Synthea simulates every living patient up to the export date, so the
-- latest encounter timestamp in the extract marks the end of follow-up.
extract_end AS (
    SELECT max(greatest({{ ts(json_text('j', '$.period.start')) }}, {{ ts(json_text('j', '$.period.end')) }})) AS end_ts
    FROM bronze WHERE resource_type = 'Encounter'
)
SELECT m.patient_key,
       {{ json_text('j', '$.gender') }} AS gender,
       TRY_CAST({{ json_text('j', '$.birthDate') }} AS DATE) + m.shift_days AS birth_date_shifted,
       {{ add_days(ts(json_text('j', '$.deceasedDateTime')), 'm.shift_days') }} AS deceased_ts_shifted,
       {{ json_text('j', '$.address[0].state') }} AS state,
       {{ us_core_text(json_node('j', '$.extension'), 'us-core-race') }} AS race,
       {{ us_core_text(json_node('j', '$.extension'), 'us-core-ethnicity') }} AS ethnicity,
       {{ add_days("coalesce(" ~ ts(json_text('j', '$.deceasedDateTime')) ~ ", (SELECT end_ts FROM extract_end))", 'm.shift_days') }} AS followup_end_ts_shifted
FROM bronze b
JOIN {{ ref('stg_patient_map') }} m ON b.resource_id = m.patient_id
WHERE b.resource_type = 'Patient'
