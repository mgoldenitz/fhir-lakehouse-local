-- MedicationAdministration codes per encounter. R4 links the encounter with context, not encounter.
SELECT {{ pkey('medicationadministration', 'resource_id') }} AS medication_administration_key,
       {{ pkey('encounter', ref_id(json_text('j', '$.context.reference'))) }} AS encounter_key,
       {{ json_text('j', '$.medicationCodeableConcept.coding[0].system') }} AS code_system,
       {{ json_text('j', '$.medicationCodeableConcept.coding[0].code') }} AS code,
       {{ json_text('j', '$.medicationCodeableConcept.coding[0].display') }} AS display
FROM {{ ref('bronze_latest') }}
WHERE resource_type = 'MedicationAdministration'
