-- Silver encounters, as in legacy/02_silver_transform.py.
SELECT {{ pkey('encounter', 'b.resource_id') }} AS encounter_key,
       m.patient_key,
       {{ json_text('j', '$.status') }} AS status,
       {{ json_text('j', '$.class.code') }} AS class_code,
       {{ coding_for(json_node('j', '$.type[0].coding'), 'http://snomed.info/sct', 'code') }} AS type_snomed_code,
       {{ coding_for(json_node('j', '$.type[0].coding'), 'http://snomed.info/sct', 'display') }} AS type_display,
       {{ coding_for(json_node('j', '$.reasonCode[0].coding'), 'http://snomed.info/sct', 'code') }} AS reason_snomed_code,
       {{ coding_for(json_node('j', '$.reasonCode[0].coding'), 'http://snomed.info/sct', 'display') }} AS reason_display,
       {{ add_days(ts(json_text('j', '$.period.start')), 'm.shift_days') }} AS start_ts,
       {{ add_days(ts(json_text('j', '$.period.end')), 'm.shift_days') }} AS end_ts
FROM {{ ref('bronze_latest') }} b
LEFT JOIN {{ ref('stg_patient_map') }} m ON {{ ref_id(json_text('j', '$.subject.reference')) }} = m.patient_id
WHERE b.resource_type = 'Encounter'
