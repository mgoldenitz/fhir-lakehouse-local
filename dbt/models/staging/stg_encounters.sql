-- Silver encounters, as in legacy/02_silver_transform.py.
SELECT {{ pkey('encounter', 'b.resource_id') }} AS encounter_key,
       m.patient_key,
       j->>'$.status' AS status,
       j->>'$.class.code' AS class_code,
       {{ coding_for("j->'$.type[0].coding'", 'http://snomed.info/sct', 'code') }} AS type_snomed_code,
       {{ coding_for("j->'$.type[0].coding'", 'http://snomed.info/sct', 'display') }} AS type_display,
       {{ coding_for("j->'$.reasonCode[0].coding'", 'http://snomed.info/sct', 'code') }} AS reason_snomed_code,
       {{ coding_for("j->'$.reasonCode[0].coding'", 'http://snomed.info/sct', 'display') }} AS reason_display,
       {{ ts("j->>'$.period.start'") }} + to_days(m.shift_days) AS start_ts,
       {{ ts("j->>'$.period.end'") }} + to_days(m.shift_days) AS end_ts
FROM {{ ref('bronze_latest') }} b
LEFT JOIN {{ ref('stg_patient_map') }} m ON {{ ref_id("j->>'$.subject.reference'") }} = m.patient_id
WHERE b.resource_type = 'Encounter'
