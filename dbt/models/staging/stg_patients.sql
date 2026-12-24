-- Silver patients, as in legacy/02_silver_transform.py.
WITH bronze AS (SELECT * FROM {{ ref('bronze_latest') }}),
-- Synthea simulates every living patient up to the export date, so the
-- latest encounter timestamp in the extract marks the end of follow-up.
extract_end AS (
    SELECT max(greatest({{ ts("j->>'$.period.start'") }}, {{ ts("j->>'$.period.end'") }})) AS end_ts
    FROM bronze WHERE resource_type = 'Encounter'
)
SELECT m.patient_key,
       j->>'$.gender' AS gender,
       TRY_CAST(j->>'$.birthDate' AS DATE) + m.shift_days AS birth_date_shifted,
       {{ ts("j->>'$.deceasedDateTime'") }} + to_days(m.shift_days) AS deceased_ts_shifted,
       j->>'$.address[0].state' AS state,
       (SELECT list_filter(from_json(j->'$.extension', '[{"url":"VARCHAR","extension":[{"url":"VARCHAR","valueString":"VARCHAR"}]}]'),
                           lambda e: e.url LIKE '%us-core-race')[1].extension[-1].valueString) AS race,
       (SELECT list_filter(from_json(j->'$.extension', '[{"url":"VARCHAR","extension":[{"url":"VARCHAR","valueString":"VARCHAR"}]}]'),
                           lambda e: e.url LIKE '%us-core-ethnicity')[1].extension[-1].valueString) AS ethnicity,
       coalesce({{ ts("j->>'$.deceasedDateTime'") }}, (SELECT end_ts FROM extract_end))
           + to_days(m.shift_days) AS followup_end_ts_shifted
FROM bronze b
JOIN {{ ref('stg_patient_map') }} m ON b.resource_id = m.patient_id
WHERE b.resource_type = 'Patient'
