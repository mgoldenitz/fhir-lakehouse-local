-- Procedure codes per encounter. No dates, because Bronze dates are not shifted.
SELECT {{ pkey('procedure', 'resource_id') }} AS procedure_key,
       {{ pkey('encounter', ref_id(json_text('j', '$.encounter.reference'))) }} AS encounter_key,
       {{ json_text('j', '$.code.coding[0].system') }} AS code_system,
       {{ json_text('j', '$.code.coding[0].code') }} AS code,
       {{ json_text('j', '$.code.coding[0].display') }} AS display
FROM {{ ref('bronze_latest') }}
WHERE resource_type = 'Procedure'
