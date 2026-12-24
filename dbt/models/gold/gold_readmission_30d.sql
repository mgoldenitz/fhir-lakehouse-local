-- Started as gold_readmission_30d in legacy/03_gold_and_checks.py. Since the readmission rules (docs/decisions.md):
-- index stays come from int_inpatient_stays (rule b), and readmitted_30d is unplanned only (rules a1 and a3).
-- SNOMED CT codes Synthea uses for common chronic conditions.
{%- set comorbidities = {
    "has_diabetes": ["44054006"],
    "has_hypertension": ["59621000"],
    "has_heart_failure": ["88805009", "84114007"],
    "has_copd": ["185086009", "87433001"],
    "has_ckd": ["431855005", "431856006", "433144002", "431857002", "46177005", "127013003"],
    "has_ischemic_heart_disease": ["53741008", "414545008", "22298006", "399211009"],
} %}
{%- set readmit_window_days = 30 %}

WITH s_encounters AS (SELECT * FROM {{ ref('stg_encounters') }}),
s_patients AS (SELECT * FROM {{ ref('stg_patients') }}),
s_conditions AS (SELECT * FROM {{ ref('stg_conditions') }}),
s_observations AS (SELECT * FROM {{ ref('stg_observations') }}),
stays AS (SELECT * FROM {{ ref('int_inpatient_stays') }}),
codes AS (SELECT * FROM {{ ref('planned_readmission_codes') }}),
inpatient AS (
    SELECT s.*, p.birth_date_shifted, p.gender, p.deceased_ts_shifted, p.followup_end_ts_shifted
    FROM stays s JOIN s_patients p USING (patient_key)
),
labelled AS (
    -- merged stays do not overlap, so the next stay is the next inpatient admission after this discharge
    SELECT i.*,
           lead(encounter_key) OVER w AS next_encounter_key,
           lead(start_ts) OVER w AS next_admit_ts
    FROM inpatient i
    WINDOW w AS (PARTITION BY patient_key ORDER BY start_ts)
),
stay_parts AS (
    SELECT encounter_key AS stay_key, {{ unnest_list('encounter_keys') }} AS part_key FROM stays
),
planned AS (
    -- Rule a1 (CMS PRA v4 "always planned" maintenance chemotherapy): a stay is planned when its reason is a
    -- seeded a1_reason and a part has a seeded procedure or medication. Any other reason, such as an acute
    -- NSTEMI, leaves it unplanned.
    -- Rule a3 (CMS PRA v4 "always planned" transplants): a stay is planned when a part has a seeded transplant
    -- procedure, whatever its reason is.
    SELECT sp.stay_key,
           CASE WHEN bool_or(c.rule = 'a3_procedure') THEN 'a3 transplant: ' ELSE 'a1 maintenance chemotherapy: ' END
               || {{ distinct_codes('c.code') }} AS planned_reason
    FROM stay_parts sp
    JOIN stays st ON st.encounter_key = sp.stay_key
    JOIN (SELECT encounter_key, code_system, code FROM {{ ref('stg_procedures') }}
          UNION ALL
          SELECT encounter_key, code_system, code FROM {{ ref('stg_medication_administrations') }}) x
      ON x.encounter_key = sp.part_key
    JOIN codes c ON c.code = x.code AND c.code_system = x.code_system AND c.rule IN ('a1_procedure', 'a1_medication', 'a3_procedure')
    WHERE c.rule = 'a3_procedure'
       OR st.reason_snomed_code IN (SELECT code FROM codes WHERE rule = 'a1_reason')
    GROUP BY sp.stay_key
),
eligible AS (
    -- drop stays that end in death and stays without 30 days of follow-up
    SELECT * FROM labelled
    WHERE (deceased_ts_shifted IS NULL OR deceased_ts_shifted > end_ts)
      AND end_ts + INTERVAL {{ readmit_window_days }} DAY <= followup_end_ts_shifted
),
prior_use AS (
    SELECT i.encounter_key,
           count(*) FILTER (WHERE x.class_code = 'IMP' AND x.start_ts >= i.start_ts - INTERVAL 365 DAY) AS prior_inpatient_365d,
           count(*) FILTER (WHERE x.class_code = 'EMER' AND x.start_ts >= i.start_ts - INTERVAL 180 DAY) AS prior_ed_180d,
           count(*) FILTER (WHERE x.start_ts >= i.start_ts - INTERVAL 365 DAY) AS prior_encounters_365d
    FROM eligible i JOIN s_encounters x
      ON x.patient_key = i.patient_key AND x.start_ts < i.start_ts
    GROUP BY i.encounter_key
),
active_conditions AS (
    -- disorders diagnosed before discharge and not resolved before admission
    SELECT i.encounter_key,
           count(DISTINCT c.snomed_code) FILTER (WHERE c.condition_display LIKE '%(disorder)') AS active_disorder_count,
           {%- for name, codes in comorbidities.items() %}
           bool_or(c.snomed_code IN ('{{ codes | join("', '") }}')) AS {{ name }}{{ "," if not loop.last }}
           {%- endfor %}
    FROM eligible i JOIN s_conditions c
      ON c.patient_key = i.patient_key
     AND c.onset_ts <= i.end_ts
     AND (c.abatement_ts IS NULL OR c.abatement_ts >= i.start_ts)
    GROUP BY i.encounter_key
),
stay_dx AS (
    -- diagnoses in every part of the merged stay
    SELECT sp.stay_key AS encounter_key, count(*) AS diagnoses_this_stay
    FROM stay_parts sp JOIN s_conditions c ON c.encounter_key = sp.part_key
    GROUP BY sp.stay_key
),
last_bmi AS (
    SELECT i.encounter_key, max_by(o.numeric_value, o.observation_ts) AS last_bmi
    FROM eligible i JOIN s_observations o
      ON o.patient_key = i.patient_key AND o.loinc_code = '39156-5' AND o.observation_ts <= i.end_ts
    GROUP BY i.encounter_key
)
SELECT e.encounter_key AS index_encounter_key,
       e.patient_key,
       e.start_ts AS admit_ts,
       e.end_ts AS discharge_ts,
       e.type_display AS admission_type,
       e.reason_display AS admission_reason,
       e.gender,
       {{ full_years('e.birth_date_shifted', 'CAST(e.start_ts AS DATE)') }} AS age_at_admit,
       round({{ minutes_between('e.start_ts', 'e.end_ts') }} / 1440.0, 2) AS length_of_stay_days,
       coalesce(pu.prior_inpatient_365d, 0) AS prior_inpatient_365d,
       coalesce(pu.prior_ed_180d, 0) AS prior_ed_180d,
       coalesce(pu.prior_encounters_365d, 0) AS prior_encounters_365d,
       coalesce(ac.active_disorder_count, 0) AS active_disorder_count,
       {%- for name in comorbidities %}
       coalesce(ac.{{ name }}, false) AS {{ name }},
       {%- endfor %}
       coalesce(sd.diagnoses_this_stay, 0) AS diagnoses_this_stay,
       lb.last_bmi,
       round({{ minutes_between('e.end_ts', 'e.next_admit_ts') }} / 1440.0, 2) AS days_to_next_admit,
       coalesce(r.readmitted_30d_any AND pl.stay_key IS NULL, false) AS readmitted_30d,
       CASE WHEN r.readmitted_30d_any THEN e.next_encounter_key END AS readmit_encounter_key,
       r.readmitted_30d_any,
       coalesce(r.readmitted_30d_any AND pl.stay_key IS NOT NULL, false) AS readmit_is_planned,
       CASE WHEN r.readmitted_30d_any THEN pl.planned_reason END AS planned_reason
FROM eligible e
-- CMS: only the first readmission after each index stay is judged
CROSS JOIN LATERAL (SELECT coalesce(e.next_admit_ts <= e.end_ts + INTERVAL {{ readmit_window_days }} DAY, false) AS readmitted_30d_any) r
LEFT JOIN planned pl ON pl.stay_key = e.next_encounter_key
LEFT JOIN prior_use pu USING (encounter_key)
LEFT JOIN active_conditions ac USING (encounter_key)
LEFT JOIN stay_dx sd USING (encounter_key)
LEFT JOIN last_bmi lb USING (encounter_key)
ORDER BY e.patient_key, e.start_ts
