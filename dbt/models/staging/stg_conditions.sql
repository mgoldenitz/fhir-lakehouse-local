-- Silver conditions, as in legacy/02_silver_transform.py.
SELECT {{ pkey('condition', 'b.resource_id') }} AS condition_key,
       m.patient_key,
       {{ pkey('encounter', ref_id(json_text('j', '$.encounter.reference'))) }} AS encounter_key,
       {{ json_text('j', '$.clinicalStatus.coding[0].code') }} AS clinical_status,
       {{ json_text('j', '$.verificationStatus.coding[0].code') }} AS verification_status,
       {{ json_text('j', '$.category[0].coding[0].code') }} AS category,
       {{ coding_for(json_node('j', '$.code.coding'), 'http://snomed.info/sct', 'code') }} AS snomed_code,
       {{ coding_for(json_node('j', '$.code.coding'), 'http://snomed.info/sct', 'display') }} AS condition_display,
       {{ add_days(ts(json_text('j', '$.onsetDateTime')), 'm.shift_days') }} AS onset_ts,
       {{ add_days(ts(json_text('j', '$.abatementDateTime')), 'm.shift_days') }} AS abatement_ts
FROM {{ ref('bronze_latest') }} b
LEFT JOIN {{ ref('stg_patient_map') }} m ON {{ ref_id(json_text('j', '$.subject.reference')) }} = m.patient_id
WHERE b.resource_type = 'Condition'
