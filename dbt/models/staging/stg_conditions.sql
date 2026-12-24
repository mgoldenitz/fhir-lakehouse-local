-- Silver conditions, as in legacy/02_silver_transform.py.
SELECT {{ pkey('condition', 'b.resource_id') }} AS condition_key,
       m.patient_key,
       {{ pkey('encounter', ref_id("j->>'$.encounter.reference'")) }} AS encounter_key,
       j->>'$.clinicalStatus.coding[0].code' AS clinical_status,
       j->>'$.verificationStatus.coding[0].code' AS verification_status,
       j->>'$.category[0].coding[0].code' AS category,
       {{ coding_for("j->'$.code.coding'", 'http://snomed.info/sct', 'code') }} AS snomed_code,
       {{ coding_for("j->'$.code.coding'", 'http://snomed.info/sct', 'display') }} AS condition_display,
       {{ ts("j->>'$.onsetDateTime'") }} + to_days(m.shift_days) AS onset_ts,
       {{ ts("j->>'$.abatementDateTime'") }} + to_days(m.shift_days) AS abatement_ts
FROM {{ ref('bronze_latest') }} b
LEFT JOIN {{ ref('stg_patient_map') }} m ON {{ ref_id("j->>'$.subject.reference'") }} = m.patient_id
WHERE b.resource_type = 'Condition'
