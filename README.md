# Local FHIR lakehouse prototype

A Bronze, Silver and Gold pipeline over Synthea FHIR R4 patient bundles, built with Python, DuckDB and Parquet. It runs on one Windows laptop with no database server or cloud account. A full run over the 112-patient Synthea sample (161,528 resources) took 13 seconds in testing.

The Gold layer ends in a 30-day hospital readmission feature table: one row per eligible inpatient stay, with patient, utilization and comorbidity features and a `readmitted_30d` label.

## What each script does

- `01_bronze_ingest.py` reads every bundle in `data/raw_fhir/` and writes each resource, unchanged, to a new Parquet file in `data/bronze/fhir_resources/`. Each row carries the run id, source file name, a SHA-256 hash of the file, a SHA-256 hash of the resource and the ingest time. Every run writes a new file, so Bronze is append-only.
- `02_silver_transform.py` keeps the latest copy of each resource and writes typed tables to `data/silver/`: `patients`, `encounters`, `conditions` and `observations`. Ids become salted SHA-256 keys and each patient's dates are shifted by the same offset of -30 to +30 days.
- `03_gold_and_checks.py` builds `dim_patient`, `fact_encounters`, `fact_lab_observations` and `gold_readmission_30d`, runs 10 quality gates, and only writes `data/gold/` (Parquet and CSV) if every gate passes.
- `run_all.py` runs the three scripts in order and stops at the first failure.

## Setup on Windows 11 (PowerShell)

You need Python 3.11 or newer. Run these from the folder that holds this README.

```powershell
python -m venv .venv
.\.venv\Scripts\python.exe -m pip install -r requirements.txt
```

Calling `.venv\Scripts\python.exe` directly avoids the execution policy prompt that `Activate.ps1` can trigger. If pip fails with a certificate error (Norton HTTPS scanning), add `--cert C:\Users\mgold\.claude\certs\windows-roots.pem` to the pip command.

## Get the Synthea data

The "latest" FHIR R4 sample is a 39 MB zip that expands to 114 JSON files (about 500 MB): 112 patient bundles plus one hospital and one practitioner bundle, which the pipeline ignores.

```powershell
New-Item -ItemType Directory -Force data\raw_fhir | Out-Null
Invoke-WebRequest -Uri "https://raw.githubusercontent.com/synthetichealth/synthea-sample-data/main/downloads/latest/synthea_sample_data_fhir_latest.zip" -OutFile data\synthea_fhir.zip
Expand-Archive data\synthea_fhir.zip -DestinationPath data\raw_fhir -Force
```

To keep the data outside this folder (for example, out of OneDrive), set `FHIR_DATA_DIR` to another folder, such as `setx FHIR_DATA_DIR C:\data\fhir-lakehouse-local`, and put `raw_fhir` there. If it is not set, the scripts use `data` in this folder.

The same file is linked from the Synthea downloads page. Synthea regenerates it, so your counts may differ a little from the ones below.

## Run the pipeline

```powershell
.\.venv\Scripts\python.exe run_all.py
```

To try a smaller sample first, pass `--limit`, which Bronze applies to the bundle files:

```powershell
.\.venv\Scripts\python.exe run_all.py --limit 30
```

Silver reads every Bronze run, so a later full run still produces all patients. Delete `data\bronze` to start clean.

To use your own hashing salt instead of the development default, set it in the same PowerShell window before running:

```powershell
$env:FHIR_HASH_SALT = "any-long-random-string"
```

Changing the salt changes every key, so use the same salt for every run you want to compare.

## Results from the test run

- Bronze fhir_resources: 161,528 rows
- Silver patients: 112, encounters: 7,548, conditions: 4,017, observations: 85,806
- Gold dim_patient: 112, fact_encounters: 7,548, fact_lab_observations: 53,385, gold_readmission_30d: 160

Silver observations is larger than the 60,184 Observation resources because multi-part observations, such as blood pressure, get one row per component. All 10 quality gates passed. 14 of the 160 eligible inpatient stays (8.8%) were followed by a readmission within 30 days, across 48 patients.

## How the readmission table is defined

- An index stay is an encounter with class `IMP` (inpatient) and an end time.
- A stay is excluded if the patient died during it, or if there are fewer than 30 days of follow-up after discharge before the data ends.
- `readmitted_30d` is true when the patient's next inpatient admission starts within 30 days of discharge.
- Features are age at admission, gender, length of stay, inpatient stays in the prior 365 days, ED visits in the prior 180 days, all encounters in the prior 365 days, count of active disorders, flags for diabetes, hypertension, heart failure, COPD, CKD and ischemic heart disease (SNOMED CT codes listed in `03_gold_and_checks.py`), diagnoses recorded during the stay, and the last BMI before discharge.

There is no planned-readmission exclusion, which the CMS measure has. In this sample, 9 of the 14 readmissions come from repeated stays for stage 1 non-small cell lung cancer, which look like scheduled treatment. With 160 rows the table is a working feature set for practice, not enough to train a useful model. A larger Synthea run (the generator needs Java 17 or newer) would fix that.

## Changes from the Gemini version

Gemini's code runs once the folders exist, but these problems showed up when it was run against the same data:

- It never creates `data/bronze`, `data/silver` or `data/gold`, so step 1 fails on a fresh folder with "Cannot open file".
- It takes the first coding in each observation and calls it LOINC. 160 visual acuity observations have a SNOMED CT code first, so Gemini's table labels SNOMED codes 413077008 and 413078003 as LOINC, and its LOINC quality gate still passes because it only checks for NULL. This version picks codes by code system.
- `date_diff('year', ...)` counts calendar-year boundaries, not birthdays. It overstated age in 19,952 of Gemini's 47,687 lab rows (42%). This version uses `date_sub('year', ...)`.
- `TRY_CAST(... AS TIMESTAMP)` drops the UTC offset. `2017-06-19T05:02:57-05:00` becomes 05:02 instead of 10:02 UTC. This version parses with the offset and stores UTC.
- Observations with `component` values (blood pressure and survey panels) have no top-level `valueQuantity`, so Gemini's Gold table drops them. This version keeps one row per component.
- Bronze overwrites one Parquet file on each run, so it is not append-only.
- It hashes patient ids with no salt, so anyone holding the source ids can rebuild the keys. It also keeps full birth dates. Neither meets HIPAA Safe Harbor, which removes all date elements except the year. This version uses a salted hash and per-patient date shifting. That is pseudonymization suitable for a prototype on synthetic data, and it is still not Safe Harbor.
- `assert` statements are skipped when Python runs with `-O`. The gates here exit with code 1 instead.

Gemini's patient key logic was correct for this data: Synthea writes subject references as `urn:uuid:<id>`, and the hashed ids matched. This version also accepts `Patient/<id>` references.

## Using the Gold tables

Power BI and Tableau can open the CSV files in `data\gold\` directly. In Python:

```python
import duckdb
df = duckdb.sql("SELECT * FROM 'data/gold/gold_readmission_30d.parquet'").df()
```
