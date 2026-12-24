-- Regression: for Synthea id ad9e91e7-... (key f767b0a089 with the default salt), the NSCLC stay followed by an
-- NSTEMI (401314000) stays an unplanned readmission. The key comes from the pkey macro, so any salt works.
-- Checks nothing (and passes) when the patient is not in the source data.
SELECT count(*) AS n
FROM {{ ref('gold_readmission_30d') }} g
JOIN {{ ref('int_inpatient_stays') }} r ON r.encounter_key = g.readmit_encounter_key
WHERE g.patient_key = {{ pkey('patient', "'ad9e91e7-2bdc-eeae-7052-65d3aeb811da'") }}
  AND g.readmitted_30d
  AND r.reason_snomed_code = '401314000'
HAVING count(*) = 0
   AND EXISTS (SELECT 1 FROM {{ ref('stg_patient_map') }} WHERE patient_id = 'ad9e91e7-2bdc-eeae-7052-65d3aeb811da')
