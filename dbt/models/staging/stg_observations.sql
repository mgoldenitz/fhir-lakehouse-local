-- Silver observations, as in legacy/02_silver_transform.py.
-- Top-level observations plus one row per component (for example the
-- systolic and diastolic parts of a blood pressure panel).
WITH obs_base AS (
    SELECT b.resource_id, j, m.patient_key, m.shift_days
    FROM {{ ref('bronze_latest') }} b
    LEFT JOIN {{ ref('stg_patient_map') }} m ON {{ ref_id(json_text('j', '$.subject.reference')) }} = m.patient_id
    WHERE b.resource_type = 'Observation'
      AND {{ json_text('j', '$.status') }} IN ('final', 'amended', 'corrected')
)
SELECT {{ pkey('observation', 'resource_id') }} AS observation_key,
       CAST(NULL AS INTEGER) AS component_index,
       patient_key,
       {{ pkey('encounter', ref_id(json_text('j', '$.encounter.reference'))) }} AS encounter_key,
       {{ json_text('j', '$.status') }} AS status,
       {{ json_text('j', '$.category[0].coding[0].code') }} AS category,
       {{ coding_for(json_node('j', '$.code.coding'), 'http://loinc.org', 'code') }} AS loinc_code,
       coalesce({{ coding_for(json_node('j', '$.code.coding'), 'http://loinc.org', 'display') }}, {{ json_text('j', '$.code.text') }}) AS test_name,
       {{ json_text('j', '$.code.coding[0].system') }} AS first_code_system,
       TRY_CAST({{ json_text('j', '$.valueQuantity.value') }} AS DOUBLE) AS numeric_value,
       {{ json_text('j', '$.valueQuantity.unit') }} AS unit,
       {{ json_text('j', '$.valueCodeableConcept.coding[0].display') }} AS coded_value,
       {{ add_days(ts(json_text('j', '$.effectiveDateTime')), 'shift_days') }} AS observation_ts
FROM obs_base
UNION ALL
SELECT {{ pkey('observation', 'resource_id') }},
       CAST(c.idx AS INTEGER),
       patient_key,
       {{ pkey('encounter', ref_id(json_text('j', '$.encounter.reference'))) }},
       {{ json_text('j', '$.status') }},
       {{ json_text('j', '$.category[0].coding[0].code') }},
       {{ coding_for(json_node('c.comp', '$.code.coding'), 'http://loinc.org', 'code') }},
       {{ coding_for(json_node('c.comp', '$.code.coding'), 'http://loinc.org', 'display') }},
       {{ json_text('c.comp', '$.code.coding[0].system') }},
       TRY_CAST({{ json_text('c.comp', '$.valueQuantity.value') }} AS DOUBLE),
       {{ json_text('c.comp', '$.valueQuantity.unit') }},
       {{ json_text('c.comp', '$.valueCodeableConcept.coding[0].display') }},
       {{ add_days(ts(json_text('j', '$.effectiveDateTime')), 'shift_days') }}
FROM obs_base,
     {{ json_elements("j", "$.component", "c") }}
