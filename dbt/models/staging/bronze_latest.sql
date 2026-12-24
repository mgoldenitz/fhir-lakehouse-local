-- Latest Bronze row per resource id, as in legacy/02_silver_transform.py.
SELECT resource_type, resource_id, {{ json_column('resource_json') }} AS j
FROM {{ source('bronze', 'fhir_resources') }}
WHERE resource_type IN ('Patient', 'Encounter', 'Condition', 'Observation', 'Procedure', 'MedicationAdministration')
QUALIFY row_number() OVER (PARTITION BY resource_type, resource_id ORDER BY ingested_at DESC) = 1
