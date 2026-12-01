-- MedicationAdministration codes per encounter. R4 links the encounter with context, not encounter.
SELECT {{ pkey('medicationadministration', 'resource_id') }} AS medication_administration_key,
       {{ pkey('encounter', ref_id("(j->>'$.context.reference')")) }} AS encounter_key,
       (j->>'$.medicationCodeableConcept.coding[0].system') AS code_system,
       (j->>'$.medicationCodeableConcept.coding[0].code') AS code,
       (j->>'$.medicationCodeableConcept.coding[0].display') AS display
FROM {{ ref('bronze_latest') }}
WHERE resource_type = 'MedicationAdministration'
