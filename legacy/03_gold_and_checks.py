"""Gold: star-schema tables, a 30-day readmission feature table, and quality gates.

Reads only Silver Parquet, so run 01 and 02 first. If any gate fails the script
exits with code 1 before writing Gold files.
"""
from common import DATA, GOLD, SILVER, connect, ensure_dirs, sql_path

# SNOMED CT codes Synthea uses for common chronic conditions.
COMORBIDITIES = {
    "has_diabetes": ["44054006"],
    "has_hypertension": ["59621000"],
    "has_heart_failure": ["88805009", "84114007"],
    "has_copd": ["185086009", "87433001"],
    "has_ckd": ["431855005", "431856006", "433144002", "431857002", "46177005", "127013003"],
    "has_ischemic_heart_disease": ["53741008", "414545008", "22298006", "399211009"],
}

READMIT_WINDOW_DAYS = 30


def in_list(codes):
    return ", ".join(f"'{c}'" for c in codes)


def main():
    ensure_dirs()
    con = connect()
    for name in ("patients", "encounters", "conditions", "observations"):
        con.execute(f"CREATE VIEW s_{name} AS SELECT * FROM read_parquet({sql_path(SILVER / f'{name}.parquet')})")

    con.execute("""
        CREATE TABLE dim_patient AS
        SELECT patient_key, gender, birth_date_shifted, state, race, ethnicity,
               deceased_ts_shifted IS NOT NULL AS is_deceased
        FROM s_patients
    """)

    con.execute("""
        CREATE TABLE fact_encounters AS
        SELECT e.encounter_key, e.patient_key, e.class_code, e.type_snomed_code, e.type_display,
               e.reason_snomed_code, e.reason_display, e.start_ts, e.end_ts,
               round(date_diff('minute', e.start_ts, e.end_ts) / 1440.0, 2) AS length_of_stay_days,
               date_sub('year', p.birth_date_shifted, CAST(e.start_ts AS DATE)) AS age_at_start
        FROM s_encounters e JOIN s_patients p USING (patient_key)
    """)

    # Gemini's gold_patient_labs, with two fixes: LOINC is chosen by code system
    # in Silver, and age uses date_sub (whole years) instead of date_diff
    # (which counts calendar-year boundaries and overstates age).
    con.execute("""
        CREATE TABLE fact_lab_observations AS
        SELECT o.observation_key, o.component_index, o.patient_key, o.encounter_key,
               p.gender,
               date_sub('year', p.birth_date_shifted, CAST(o.observation_ts AS DATE)) AS age_at_obs,
               o.category, o.loinc_code, o.test_name, o.numeric_value, o.unit, o.observation_ts
        FROM s_observations o JOIN s_patients p USING (patient_key)
        WHERE o.numeric_value IS NOT NULL AND o.loinc_code IS NOT NULL
    """)

    flag_cols = ",\n".join(
        f"bool_or(c.snomed_code IN ({in_list(codes)})) AS {name}" for name, codes in COMORBIDITIES.items())

    con.execute(f"""
        CREATE TABLE gold_readmission_30d AS
        WITH inpatient AS (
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
              AND end_ts + INTERVAL {READMIT_WINDOW_DAYS} DAY <= followup_end_ts_shifted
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
                   {flag_cols}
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
               {", ".join(f"coalesce(ac.{n}, false) AS {n}" for n in COMORBIDITIES)},
               coalesce(sd.diagnoses_this_stay, 0) AS diagnoses_this_stay,
               lb.last_bmi,
               round(date_diff('minute', e.end_ts, e.next_admit_ts) / 1440.0, 2) AS days_to_next_admit,
               coalesce(e.next_admit_ts <= e.end_ts + INTERVAL {READMIT_WINDOW_DAYS} DAY, false) AS readmitted_30d
        FROM eligible e
        LEFT JOIN prior_use pu USING (encounter_key)
        LEFT JOIN active_conditions ac USING (encounter_key)
        LEFT JOIN stay_dx sd USING (encounter_key)
        LEFT JOIN last_bmi lb USING (encounter_key)
        ORDER BY e.patient_key, e.start_ts
    """)

    # Quality gates. Each query must return 0.
    gates = {
        "Silver rows with a NULL patient_key": """
            SELECT (SELECT count(*) FROM s_encounters WHERE patient_key IS NULL)
                 + (SELECT count(*) FROM s_conditions WHERE patient_key IS NULL)
                 + (SELECT count(*) FROM s_observations WHERE patient_key IS NULL)""",
        "duplicate patient_key in dim_patient":
            "SELECT count(*) - count(DISTINCT patient_key) FROM dim_patient",
        "duplicate encounter_key in fact_encounters":
            "SELECT count(*) - count(DISTINCT encounter_key) FROM fact_encounters",
        "lab rows whose patient is missing from dim_patient":
            "SELECT count(*) FROM fact_lab_observations l ANTI JOIN dim_patient USING (patient_key)",
        "lab rows whose encounter is missing from fact_encounters":
            "SELECT count(*) FROM fact_lab_observations l ANTI JOIN fact_encounters USING (encounter_key)",
        "lab rows missing a LOINC code":
            "SELECT count(*) FROM fact_lab_observations WHERE loinc_code IS NULL",
        "encounters that end before they start":
            "SELECT count(*) FROM fact_encounters WHERE end_ts < start_ts",
        "negative ages at observation":
            "SELECT count(*) FROM fact_lab_observations WHERE age_at_obs < 0",
        "readmission rows with no index encounter":
            "SELECT count(*) FROM gold_readmission_30d g ANTI JOIN fact_encounters f ON f.encounter_key = g.index_encounter_key",
    }
    failed = []
    print("Quality gates")
    for label, q in gates.items():
        bad = con.execute(q).fetchone()[0]
        print(f"  {'PASS' if bad == 0 else 'FAIL'}  {label}: {bad}")
        if bad:
            failed.append(label)
    if con.execute("SELECT count(*) FROM gold_readmission_30d").fetchone()[0] == 0:
        failed.append("readmission table is empty")
        print("  FAIL  readmission table is empty")
    if failed:
        raise SystemExit(f"Quality gate failed ({len(failed)}). Gold files were not written.")

    for name in ("dim_patient", "fact_encounters", "fact_lab_observations", "gold_readmission_30d"):
        con.execute(f"COPY {name} TO {sql_path(GOLD / f'{name}.parquet')} (FORMAT PARQUET, COMPRESSION ZSTD)")
        con.execute(f"COPY {name} TO {sql_path(GOLD / f'{name}.csv')} (HEADER)")
        n = con.execute(f"SELECT count(*) FROM {name}").fetchone()[0]
        print(f"Gold {name:<22} {n:>8,} rows -> {(GOLD / name).relative_to(DATA).as_posix()}.parquet and .csv")

    s = con.execute("""
        SELECT count(*), sum(readmitted_30d::INT), round(100.0 * avg(readmitted_30d::INT), 1),
               count(DISTINCT patient_key)
        FROM gold_readmission_30d""").fetchone()
    print(f"\n30-day readmission: {s[1]} of {s[0]} eligible inpatient stays ({s[2]}%), {s[3]} patients")
    print("\nPreview of gold_readmission_30d:")
    print(con.execute("""
        SELECT left(patient_key, 10) AS patient, CAST(admit_ts AS DATE) AS admit, age_at_admit AS age,
               length_of_stay_days AS los, prior_inpatient_365d AS prior_ip, active_disorder_count AS dx,
               days_to_next_admit, readmitted_30d
        FROM gold_readmission_30d ORDER BY readmitted_30d DESC, admit_ts LIMIT 8""").df().to_string(index=False))


if __name__ == "__main__":
    main()
