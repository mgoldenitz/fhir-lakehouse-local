-- One row per source patient id: its key and its date shift (-30 to +30 days, from the salted id).
SELECT resource_id AS patient_id,
       {{ pkey('patient', 'resource_id') }} AS patient_key,
       ({{ hex_to_bigint('substr(' ~ pkey('shift', 'resource_id') ~ ', 1, 8)') }} % 61 - 30)::INTEGER AS shift_days
FROM {{ ref('bronze_latest') }}
WHERE resource_type = 'Patient'
