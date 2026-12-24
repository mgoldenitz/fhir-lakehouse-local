# Decisions

## Data folder outside OneDrive

common.py reads the data folder from the FHIR_DATA_DIR environment variable. It is set with setx to C:\data\fhir-lakehouse-local. If FHIR_DATA_DIR is not set, the scripts fall back to the data folder inside the project.

Reason: the data is about 500 MB, and it must stay out of OneDrive.

## Readmission rules: transfer merge (rule b) and planned chemotherapy (rule a1)

Date: 2026-11-30. These rules apply only to the dbt project. legacy/03_gold_and_checks.py keeps the old logic, so its gold_readmission_30d no longer matches the dbt table.

Rule b merges transfers. int_inpatient_stays joins consecutive IMP encounters of one patient into one stay when the next part starts less than 24 hours after the end of the stay so far, or before it ends. The stay keeps the start, type, reason and organization of the first part, and the latest end of all parts. It also keeps part_count and the list of encounter keys. This is adapted from the CMS hospital-wide readmission measure, which leaves out the earlier stays in a transfer chain and counts readmissions from the final discharge. CMS applies this to transfers between hospitals. Here, 5 of the 11 joined stays are moves inside one organization, 5 are transfers to a skilled nursing facility, and 1 is a move between two organizations.

Rule a1 marks planned readmissions. A readmission is planned when the readmit stay has the reason 424132000 (non-small cell carcinoma of lung, TNM stage 1) and one of its parts has the procedure 703423002 (combined chemotherapy and radiation therapy) or the medication 1736854 (cisplatin) or 583214 (paclitaxel). The codes are in dbt/seeds/planned_readmission_codes.csv. This is adapted from the CMS Planned Readmission Algorithm v4, where maintenance chemotherapy is always planned. An acute reason, such as 401314000 (NSTEMI), keeps the readmission unplanned. As in CMS, only the first readmission after each index stay is judged.

readmitted_30d is now the unplanned flag. readmitted_30d_any keeps the flag before the planned rule. readmission_summary shows the effect of each rule: 14 of 160 stays (8.8%) at the start, 10 of 145 (6.9%) after rule b, and 1 of 145 (0.7%) after rule a1.

Rule a2 was dropped. It marked a readmission as planned from the time pattern alone (about 28 to 30 days after discharge). The pattern also fits unplanned returns, and the CMS algorithm uses procedure and diagnosis codes, not time. Rule a1 finds the same chemotherapy visits from their codes.

Limits:

- Synthea has no discharge disposition, so the time gap is the only transfer signal. A real readmission that starts less than 24 hours after discharge is merged into the index stay.
- Rule b also joins 5 moves from a hospital to a skilled nursing facility. CMS does not treat these as hospital transfers and starts the 30 days at the hospital discharge. In this data the difference does not hide any readmission.
- 12 of the 145 stays are skilled nursing facility stays that rule b did not join to a hospital stay. CMS would not count them as hospital stays. Without them, the result is 1 of 133 stays (0.8%).
- The planned-care codes cover the inpatient chemotherapy and the transplants in the Synthea 4.0.0 modules. Other treatments in the CMS list, such as rehabilitation, are not in the seed.
- The final rate is 1 readmission in 145 stays. This has no statistical weight.

## More planned-care codes: rule a1 extended, rule a3 for transplants

Date: 2026-12-24. The pipeline ran on 1,000 living Synthea patients (1,156 with the deceased, Synthea 4.0.0, seed 20261224). Rule a1 was too narrow: 113 of 1,604 stays (7.0%) counted as unplanned readmissions. Of these, 101 were scheduled chemotherapy-radiation stays for small cell lung cancer, from 3 patients, and 2 were kidney transplants.

Rule a1 now also covers small cell lung cancer (67811000119102, with etoposide 226719) and acute myeloid leukemia (91861009, with the chemotherapy procedure 367336001). The leukemia codes come from the Synthea module.

Rule a3 is new. A readmission is planned when one of its parts has a transplant procedure (kidney, heart, lung or bone marrow), whatever its reason is. CMS always treats transplants as planned.

With both changes, 10 of 1,604 stays (0.6%) count as unplanned readmissions. The 112-patient sample does not change: 14 of 160, 10 of 145 and 1 of 145. The third stage in readmission_summary is now called "after planned rules (a1 and a3)".

Limit: 5 of the 10 are ward stays 1 to 20 days after heart valve or bypass surgery at the same hospital. They may be planned follow-up care, but no code shows this, so they still count.

## Silver in dbt, Python transforms retired to legacy/

Date: 2026-12-01. Silver is now built by dbt. The staging models stg_patients, stg_encounters, stg_conditions and stg_observations replace the Silver Parquet files that 02_silver_transform.py wrote. stg_patient_map holds the patient key and date shift that the other four models use. The new macros ts and coding_for in dbt/macros/silver.sql are copies of the Python macros. The Gold models read the staging models with ref(), and sources.yml has only the Bronze source.

Before the switch, each dbt model was compared with the Python Silver Parquet with EXCEPT ALL in both directions. Row counts (112, 7,548, 4,017 and 85,806), column names, types and order were the same, with 0 differing rows. After the switch, every Gold table was the same as before, row for row.

02_silver_transform.py and 03_gold_and_checks.py moved to legacy/ and are kept as the parity baseline. run_all.py now runs 01_bronze_ingest.py and then dbt build.

Reason: one tool for all transforms and checks, and one copy of the logic.

Limit: Silver is now a table in the dbt DuckDB file, not a Parquet file. A tool that read data/silver/*.parquet must now read the DuckDB file. The old Parquet files in C:\data are not deleted, so they go stale after the next Bronze run.

## One set of models for DuckDB and Databricks

Date: 2026-12-24. The models run on DuckDB (the default) and on Databricks. SQL that the two write differently is in macros with two versions: default__ for DuckDB and spark__ for Databricks. Most are in dbt/macros/dialect.sql, and the two that read FHIR codings and extensions are in dbt/macros/silver.sql.

Reason: with a second set of models, each rule change would need two edits, and the two sets could drift apart.

The change did not alter the DuckDB results. Every table was compared with the version before the change, with 0 differing rows.

Two functions have the same purpose but not the same result, so the Databricks version follows DuckDB:

- date_diff in DuckDB counts minute boundaries. timestampdiff in Databricks counts full minutes.
- date_sub in DuckDB counts February 29 to February 28 of the next year as a full year. Databricks does not.

Sign-in uses the browser (OAuth), so there is no access token to store. The workspace address comes from the DATABRICKS_HOST environment variable and is not in the repository.

GitHub Actions runs only the DuckDB version, because it has no Databricks account. After a change to a model or macro, run run_databricks.py by hand.
