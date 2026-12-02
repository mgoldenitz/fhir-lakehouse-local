-- Silver observations, as in legacy/02_silver_transform.py.
-- Top-level observations plus one row per component (for example the
-- systolic and diastolic parts of a blood pressure panel).
WITH obs_base AS (
    SELECT b.resource_id, j, m.patient_key, m.shift_days
    FROM {{ ref('bronze_latest') }} b
    LEFT JOIN {{ ref('stg_patient_map') }} m ON {{ ref_id("j->>'$.subject.reference'") }} = m.patient_id
    WHERE b.resource_type = 'Observation'
      AND j->>'$.status' IN ('final', 'amended', 'corrected')
)
SELECT {{ pkey('observation', 'resource_id') }} AS observation_key,
       CAST(NULL AS INTEGER) AS component_index,
       patient_key,
       {{ pkey('encounter', ref_id("j->>'$.encounter.reference'")) }} AS encounter_key,
       j->>'$.status' AS status,
       j->>'$.category[0].coding[0].code' AS category,
       {{ coding_for("j->'$.code.coding'", 'http://loinc.org', 'code') }} AS loinc_code,
       coalesce({{ coding_for("j->'$.code.coding'", 'http://loinc.org', 'display') }}, j->>'$.code.text') AS test_name,
       j->>'$.code.coding[0].system' AS first_code_system,
       TRY_CAST(j->>'$.valueQuantity.value' AS DOUBLE) AS numeric_value,
       j->>'$.valueQuantity.unit' AS unit,
       j->>'$.valueCodeableConcept.coding[0].display' AS coded_value,
       {{ ts("j->>'$.effectiveDateTime'") }} + to_days(shift_days) AS observation_ts
FROM obs_base
UNION ALL
SELECT {{ pkey('observation', 'resource_id') }},
       CAST(c.idx AS INTEGER),
       patient_key,
       {{ pkey('encounter', ref_id("j->>'$.encounter.reference'")) }},
       j->>'$.status',
       j->>'$.category[0].coding[0].code',
       -- Written out (not coding_for) because the lambda name c would clash with the alias c.
       list_filter(from_json(c.comp->'$.code.coding', '[{"system":"VARCHAR","code":"VARCHAR","display":"VARCHAR"}]'), lambda x: x.system = 'http://loinc.org')[1].code,
       list_filter(from_json(c.comp->'$.code.coding', '[{"system":"VARCHAR","code":"VARCHAR","display":"VARCHAR"}]'), lambda x: x.system = 'http://loinc.org')[1].display,
       c.comp->>'$.code.coding[0].system',
       TRY_CAST(c.comp->>'$.valueQuantity.value' AS DOUBLE),
       c.comp->>'$.valueQuantity.unit',
       c.comp->>'$.valueCodeableConcept.coding[0].display',
       {{ ts("j->>'$.effectiveDateTime'") }} + to_days(shift_days)
FROM obs_base,
     LATERAL (SELECT unnest(range(json_array_length(j->'$.component')::BIGINT)) AS idx) r,
     LATERAL (SELECT r.idx AS idx, j->'$.component'->(r.idx::INTEGER) AS comp) c
WHERE json_array_length(j->'$.component') > 0
