-- Regression: the chemo patient (Synthea id 0d9e9fc8-..., key d49b23deb8 with the default salt) has no
-- unplanned readmissions. The key comes from the pkey macro, so any salt works.
-- Checks nothing (and passes) when the patient is not in the source data. Fails if the patient is there but has no stays.
SELECT count(*) AS stays, sum(readmitted_30d::INT) AS unplanned
FROM {{ ref('gold_readmission_30d') }}
WHERE patient_key = {{ pkey('patient', "'0d9e9fc8-2c6f-266e-c0cd-b85aebeca9c5'") }}
HAVING (count(*) = 0 OR sum(readmitted_30d::INT) > 0)
   AND EXISTS (SELECT 1 FROM {{ ref('stg_patient_map') }} WHERE patient_id = '0d9e9fc8-2c6f-266e-c0cd-b85aebeca9c5')
