-- Rule a1: every planned readmission must have a seeded chemo procedure or medication in one of its parts.
WITH chemo_stays AS (
    SELECT DISTINCT s.encounter_key
    FROM (SELECT encounter_key, unnest(encounter_keys) AS part_key FROM {{ ref('int_inpatient_stays') }}) s
    JOIN (SELECT encounter_key, code_system, code FROM {{ ref('stg_procedures') }}
          UNION ALL
          SELECT encounter_key, code_system, code FROM {{ ref('stg_medication_administrations') }}) x
      ON x.encounter_key = s.part_key
    JOIN {{ ref('planned_readmission_codes') }} c
      ON c.code = x.code AND c.code_system = x.code_system AND c.rule IN ('a1_procedure', 'a1_medication')
)
SELECT g.index_encounter_key, g.readmit_encounter_key
FROM {{ ref('gold_readmission_30d') }} g
WHERE g.readmit_is_planned
  AND g.readmit_encounter_key NOT IN (SELECT encounter_key FROM chemo_stays)
