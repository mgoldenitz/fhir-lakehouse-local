-- Organization per encounter. Silver encounters do not carry it.
SELECT {{ pkey('encounter', 'resource_id') }} AS encounter_key,
       {{ json_text('j', '$.serviceProvider.display') }} AS organization
FROM {{ ref('bronze_latest') }}
WHERE resource_type = 'Encounter'
