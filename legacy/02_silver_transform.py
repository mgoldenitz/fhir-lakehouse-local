"""Silver: typed, pseudonymized Patient, Encounter, Condition and Observation tables.

What happens here:
- Bronze runs are de-duplicated (latest copy of each resource wins).
- Patient, encounter, condition and observation ids are replaced with salted
  SHA-256 keys. The same function builds patient_key everywhere, so joins match.
- Every date for a patient is shifted by the same random-looking offset
  (-30 to +30 days, derived from the salted id). Intervals such as length of
  stay and days to readmission are preserved.
- Codes are picked by code system (LOINC for observations, SNOMED CT for
  conditions and encounter types), not by position in the coding array.
- Timestamps with UTC offsets are converted to UTC.

This is pseudonymization for a prototype, not HIPAA Safe Harbor: Safe Harbor
would also require dropping all date elements except the year.
"""
from common import BRONZE, DATA, SILVER, connect, ensure_dirs, hash_salt, sql_path

CODING = """'[{"system":"VARCHAR","code":"VARCHAR","display":"VARCHAR"}]'"""


def coding_for(json_path: str, system: str, field: str) -> str:
    return (f"list_filter(from_json(j->'{json_path}', {CODING}), "
            f"lambda c: c.system = '{system}')[1].{field}")


def main():
    ensure_dirs()
    con = connect()
    salt = hash_salt().replace("'", "''")
    bronze_glob = sql_path(BRONZE / "fhir_resources" / "*.parquet")

    con.execute(f"CREATE MACRO pkey(kind, id) AS sha256('{salt}' || '|' || kind || '|' || id)")
    con.execute("CREATE MACRO ref_id(r) AS regexp_extract(r, '([^/:]+)$', 1)")
    con.execute("CREATE MACRO ts(s) AS TRY_CAST(s AS TIMESTAMPTZ)::TIMESTAMP")

    con.execute(f"""
        CREATE TEMP TABLE bronze AS
        SELECT resource_type, resource_id, resource_json::JSON AS j
        FROM read_parquet({bronze_glob})
        WHERE resource_type IN ('Patient', 'Encounter', 'Condition', 'Observation')
        QUALIFY row_number() OVER (PARTITION BY resource_type, resource_id
                                   ORDER BY ingested_at DESC) = 1
    """)

    # One row per source patient id: its key and its date shift.
    con.execute("""
        CREATE TEMP TABLE patient_map AS
        SELECT resource_id AS patient_id,
               pkey('patient', resource_id) AS patient_key,
               (('0x' || substr(pkey('shift', resource_id), 1, 8))::BIGINT % 61 - 30)::INTEGER AS shift_days
        FROM bronze WHERE resource_type = 'Patient'
    """)

    # Synthea simulates every living patient up to the export date, so the
    # latest encounter timestamp in the extract marks the end of follow-up.
    con.execute("""
        CREATE TEMP TABLE extract_end AS
        SELECT max(greatest(ts(j->>'$.period.start'), ts(j->>'$.period.end'))) AS end_ts
        FROM bronze WHERE resource_type = 'Encounter'
    """)

    con.execute("""
        CREATE TEMP TABLE silver_patients AS
        SELECT m.patient_key,
               j->>'$.gender' AS gender,
               TRY_CAST(j->>'$.birthDate' AS DATE) + m.shift_days AS birth_date_shifted,
               ts(j->>'$.deceasedDateTime') + to_days(m.shift_days) AS deceased_ts_shifted,
               j->>'$.address[0].state' AS state,
               (SELECT list_filter(from_json(j->'$.extension', '[{"url":"VARCHAR","extension":[{"url":"VARCHAR","valueString":"VARCHAR"}]}]'),
                                   lambda e: e.url LIKE '%us-core-race')[1].extension[-1].valueString) AS race,
               (SELECT list_filter(from_json(j->'$.extension', '[{"url":"VARCHAR","extension":[{"url":"VARCHAR","valueString":"VARCHAR"}]}]'),
                                   lambda e: e.url LIKE '%us-core-ethnicity')[1].extension[-1].valueString) AS ethnicity,
               coalesce(ts(j->>'$.deceasedDateTime'), (SELECT end_ts FROM extract_end))
                   + to_days(m.shift_days) AS followup_end_ts_shifted
        FROM bronze b JOIN patient_map m ON b.resource_id = m.patient_id
        WHERE b.resource_type = 'Patient'
    """)

    con.execute(f"""
        CREATE TEMP TABLE silver_encounters AS
        SELECT pkey('encounter', b.resource_id) AS encounter_key,
               m.patient_key,
               j->>'$.status' AS status,
               j->>'$.class.code' AS class_code,
               {coding_for('$.type[0].coding', 'http://snomed.info/sct', 'code')} AS type_snomed_code,
               {coding_for('$.type[0].coding', 'http://snomed.info/sct', 'display')} AS type_display,
               {coding_for('$.reasonCode[0].coding', 'http://snomed.info/sct', 'code')} AS reason_snomed_code,
               {coding_for('$.reasonCode[0].coding', 'http://snomed.info/sct', 'display')} AS reason_display,
               ts(j->>'$.period.start') + to_days(m.shift_days) AS start_ts,
               ts(j->>'$.period.end') + to_days(m.shift_days) AS end_ts
        FROM bronze b
        LEFT JOIN patient_map m ON ref_id(j->>'$.subject.reference') = m.patient_id
        WHERE b.resource_type = 'Encounter'
    """)

    con.execute(f"""
        CREATE TEMP TABLE silver_conditions AS
        SELECT pkey('condition', b.resource_id) AS condition_key,
               m.patient_key,
               pkey('encounter', ref_id(j->>'$.encounter.reference')) AS encounter_key,
               j->>'$.clinicalStatus.coding[0].code' AS clinical_status,
               j->>'$.verificationStatus.coding[0].code' AS verification_status,
               j->>'$.category[0].coding[0].code' AS category,
               {coding_for('$.code.coding', 'http://snomed.info/sct', 'code')} AS snomed_code,
               {coding_for('$.code.coding', 'http://snomed.info/sct', 'display')} AS condition_display,
               ts(j->>'$.onsetDateTime') + to_days(m.shift_days) AS onset_ts,
               ts(j->>'$.abatementDateTime') + to_days(m.shift_days) AS abatement_ts
        FROM bronze b
        LEFT JOIN patient_map m ON ref_id(j->>'$.subject.reference') = m.patient_id
        WHERE b.resource_type = 'Condition'
    """)

    # Top-level observations plus one row per component (for example the
    # systolic and diastolic parts of a blood pressure panel).
    con.execute(f"""
        CREATE TEMP TABLE obs_base AS
        SELECT b.resource_id, j, m.patient_key, m.shift_days
        FROM bronze b
        LEFT JOIN patient_map m ON ref_id(j->>'$.subject.reference') = m.patient_id
        WHERE b.resource_type = 'Observation'
          AND j->>'$.status' IN ('final', 'amended', 'corrected')
    """)
    con.execute(f"""
        CREATE TEMP TABLE silver_observations AS
        SELECT pkey('observation', resource_id) AS observation_key,
               CAST(NULL AS INTEGER) AS component_index,
               patient_key,
               pkey('encounter', ref_id(j->>'$.encounter.reference')) AS encounter_key,
               j->>'$.status' AS status,
               j->>'$.category[0].coding[0].code' AS category,
               {coding_for('$.code.coding', 'http://loinc.org', 'code')} AS loinc_code,
               coalesce({coding_for('$.code.coding', 'http://loinc.org', 'display')}, j->>'$.code.text') AS test_name,
               j->>'$.code.coding[0].system' AS first_code_system,
               TRY_CAST(j->>'$.valueQuantity.value' AS DOUBLE) AS numeric_value,
               j->>'$.valueQuantity.unit' AS unit,
               j->>'$.valueCodeableConcept.coding[0].display' AS coded_value,
               ts(j->>'$.effectiveDateTime') + to_days(shift_days) AS observation_ts
        FROM obs_base
        UNION ALL
        SELECT pkey('observation', resource_id),
               CAST(c.idx AS INTEGER),
               patient_key,
               pkey('encounter', ref_id(j->>'$.encounter.reference')),
               j->>'$.status',
               j->>'$.category[0].coding[0].code',
               list_filter(from_json(c.comp->'$.code.coding', {CODING}), lambda x: x.system = 'http://loinc.org')[1].code,
               list_filter(from_json(c.comp->'$.code.coding', {CODING}), lambda x: x.system = 'http://loinc.org')[1].display,
               c.comp->>'$.code.coding[0].system',
               TRY_CAST(c.comp->>'$.valueQuantity.value' AS DOUBLE),
               c.comp->>'$.valueQuantity.unit',
               c.comp->>'$.valueCodeableConcept.coding[0].display',
               ts(j->>'$.effectiveDateTime') + to_days(shift_days)
        FROM obs_base,
             LATERAL (SELECT unnest(range(json_array_length(j->'$.component')::BIGINT)) AS idx) r,
             LATERAL (SELECT r.idx AS idx, j->'$.component'->(r.idx::INTEGER) AS comp) c
        WHERE json_array_length(j->'$.component') > 0
    """)

    for name in ("patients", "encounters", "conditions", "observations"):
        out = SILVER / f"{name}.parquet"
        con.execute(f"COPY silver_{name} TO {sql_path(out)} (FORMAT PARQUET, COMPRESSION ZSTD)")
        n = con.execute(f"SELECT count(*) FROM silver_{name}").fetchone()[0]
        print(f"Silver {name:<13} {n:>8,} rows -> {out.relative_to(DATA).as_posix()}")

    orphans = con.execute("""
        SELECT (SELECT count(*) FROM silver_encounters WHERE patient_key IS NULL)
             + (SELECT count(*) FROM silver_conditions WHERE patient_key IS NULL)
             + (SELECT count(*) FROM silver_observations WHERE patient_key IS NULL)
    """).fetchone()[0]
    non_loinc = con.execute(
        "SELECT count(*) FROM silver_observations WHERE loinc_code IS NULL").fetchone()[0]
    print(f"Rows whose subject did not match a Patient: {orphans}")
    print(f"Observation rows with no LOINC coding (kept in Silver, excluded from Gold labs): {non_loinc}")


if __name__ == "__main__":
    main()
