-- Procedure codes per encounter. No dates, because Bronze dates are not shifted.
SELECT {{ pkey('procedure', 'resource_id') }} AS procedure_key,
       {{ pkey('encounter', ref_id("(j->>'$.encounter.reference')")) }} AS encounter_key,
       (j->>'$.code.coding[0].system') AS code_system,
       (j->>'$.code.coding[0].code') AS code,
       (j->>'$.code.coding[0].display') AS display
FROM {{ ref('bronze_latest') }}
WHERE resource_type = 'Procedure'
