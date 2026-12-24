-- Rule b (transfer merge, adapted from the CMS hospital-wide readmission measure):
-- consecutive IMP encounters of one patient are one stay when the next starts less than 24 hours
-- after the latest end so far (overlaps count as a gap below 24 hours).
{%- set merge_gap_hours = 24 %}

WITH imp AS (
    SELECT e.encounter_key, e.patient_key, e.start_ts, e.end_ts,
           e.type_display, e.reason_snomed_code, e.reason_display, o.organization
    FROM {{ ref('stg_encounters') }} e
    LEFT JOIN {{ ref('stg_encounter_organizations') }} o USING (encounter_key)
    WHERE e.class_code = 'IMP' AND e.end_ts IS NOT NULL
),
ordered AS (
    SELECT *, max(end_ts) OVER (PARTITION BY patient_key ORDER BY start_ts, encounter_key
                                ROWS BETWEEN UNBOUNDED PRECEDING AND 1 PRECEDING) AS prev_max_end
    FROM imp
),
numbered AS (
    SELECT *, sum(CASE WHEN prev_max_end IS NULL
                         OR start_ts - prev_max_end >= INTERVAL {{ merge_gap_hours }} HOUR THEN 1 ELSE 0 END)
                OVER (PARTITION BY patient_key ORDER BY start_ts, encounter_key ROWS UNBOUNDED PRECEDING) AS stay_no
    FROM ordered
)
-- The stay keeps the first part's key, start, type, reason and organization, and the latest end of any part.
SELECT {{ first_by('encounter_key', ['start_ts', 'encounter_key']) }} AS encounter_key,
       patient_key,
       min(start_ts) AS start_ts,
       max(end_ts) AS end_ts,
       {{ first_by('type_display', ['start_ts', 'encounter_key']) }} AS type_display,
       {{ first_by('reason_snomed_code', ['start_ts', 'encounter_key']) }} AS reason_snomed_code,
       {{ first_by('reason_display', ['start_ts', 'encounter_key']) }} AS reason_display,
       {{ first_by('organization', ['start_ts', 'encounter_key']) }} AS organization,
       count(*) AS part_count,
       {{ list_by('encounter_key', ['start_ts', 'encounter_key']) }} AS encounter_keys
FROM numbered
GROUP BY patient_key, stay_no
