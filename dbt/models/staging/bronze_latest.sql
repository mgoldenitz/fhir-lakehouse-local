-- Latest Bronze row per resource id, as in 02_silver_transform.py. Only the types the readmission rules need.
SELECT resource_type, resource_id, resource_json::JSON AS j
FROM {{ source('bronze', 'fhir_resources') }}
WHERE resource_type IN ('Encounter', 'Procedure', 'MedicationAdministration')
QUALIFY row_number() OVER (PARTITION BY resource_type, resource_id ORDER BY ingested_at DESC) = 1
