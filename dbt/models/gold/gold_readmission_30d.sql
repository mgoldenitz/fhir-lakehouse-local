-- Same as gold_readmission_30d in 03_gold_and_checks.py.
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

WITH s_encounters AS (SELECT * FROM {{ source('silver', 'encounters') }}),
s_patients AS (SELECT * FROM {{ source('silver', 'patients') }}),
s_conditions AS (SELECT * FROM {{ source('silver', 'conditions') }}),
s_observations AS (SELECT * FROM {{ source('silver', 'observations') }}),
inpatient AS (
    SELECT e.*, p.birth_date_shifted, p.gender, p.deceased_ts_shifted, p.followup_end_ts_shifted
    FROM s_encounters e JOIN s_patients p USING (patient_key)
    WHERE e.class_code = 'IMP' AND e.end_ts IS NOT NULL
),
labelled AS (
    SELECT i.*,
           -- next inpatient admission that starts after this discharge
           (SELECT min(n.start_ts) FROM inpatient n
             WHERE n.patient_key = i.patient_key AND n.start_ts > i.end_ts) AS next_admit_ts
    FROM inpatient i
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
    SELECT encounter_key, count(*) AS diagnoses_this_stay
    FROM s_conditions GROUP BY encounter_key
),
last_bmi AS (
    SELECT i.encounter_key, arg_max(o.numeric_value, o.observation_ts) AS last_bmi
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
       date_sub('year', e.birth_date_shifted, CAST(e.start_ts AS DATE)) AS age_at_admit,
       round(date_diff('minute', e.start_ts, e.end_ts) / 1440.0, 2) AS length_of_stay_days,
       coalesce(pu.prior_inpatient_365d, 0) AS prior_inpatient_365d,
       coalesce(pu.prior_ed_180d, 0) AS prior_ed_180d,
       coalesce(pu.prior_encounters_365d, 0) AS prior_encounters_365d,
       coalesce(ac.active_disorder_count, 0) AS active_disorder_count,
       {%- for name in comorbidities %}
       coalesce(ac.{{ name }}, false) AS {{ name }},
       {%- endfor %}
       coalesce(sd.diagnoses_this_stay, 0) AS diagnoses_this_stay,
       lb.last_bmi,
       round(date_diff('minute', e.end_ts, e.next_admit_ts) / 1440.0, 2) AS days_to_next_admit,
       coalesce(e.next_admit_ts <= e.end_ts + INTERVAL {{ readmit_window_days }} DAY, false) AS readmitted_30d
FROM eligible e
LEFT JOIN prior_use pu USING (encounter_key)
LEFT JOIN active_conditions ac USING (encounter_key)
LEFT JOIN stay_dx sd USING (encounter_key)
LEFT JOIN last_bmi lb USING (encounter_key)
ORDER BY e.patient_key, e.start_ts
