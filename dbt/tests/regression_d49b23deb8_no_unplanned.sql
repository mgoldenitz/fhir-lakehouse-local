-- Regression: the chemo patient d49b23deb8 has no unplanned readmissions. Fails also if the patient is missing.
-- shortcut: the key prefix depends on FHIR_HASH_SALT (default salt), update it if the salt changes.
SELECT count(*) AS stays, sum(readmitted_30d::INT) AS unplanned
FROM {{ ref('gold_readmission_30d') }}
WHERE left(patient_key, 10) = 'd49b23deb8'
HAVING count(*) = 0 OR sum(readmitted_30d::INT) > 0
