-- Regression: for f767b0a089, the NSCLC stay followed by an NSTEMI (401314000) stays an unplanned readmission.
-- shortcut: the key prefix depends on FHIR_HASH_SALT (default salt), update it if the salt changes.
SELECT count(*) AS n
FROM {{ ref('gold_readmission_30d') }} g
JOIN {{ ref('int_inpatient_stays') }} r ON r.encounter_key = g.readmit_encounter_key
WHERE left(g.patient_key, 10) = 'f767b0a089'
  AND g.readmitted_30d
  AND r.reason_snomed_code = '401314000'
HAVING count(*) = 0
