# fhir-lakehouse-local

fhir-lakehouse-local is a local ELT pipeline that loads synthetic patient records from Synthea into DuckDB and models 30-day hospital readmissions with dbt. It runs on one Windows laptop with no database server or cloud account. The same dbt models also run on Databricks and give the same results. The records are in FHIR R4 (Fast Healthcare Interoperability Resources), a standard format for exchanging health records. The test data is the Synthea sample of 112 patients (161,528 FHIR resources).

![Pipeline, left to right: Synthea FHIR data, Bronze, then the same dbt Silver and Gold models on DuckDB and on Databricks, then a comparison of the tables](docs/figures/pipeline.svg)

## How it works

The pipeline has three layers: Bronze, Silver and Gold.

- Bronze: `01_bronze_ingest.py` reads every FHIR bundle in `raw_fhir` and writes each resource, unchanged, to a new Parquet file. Each row carries the run id, the source file name, a SHA-256 hash of the file and of the resource, and the ingest time. Every run adds a new file, so Bronze is append-only.
- Silver: the dbt staging models keep the latest copy of each resource (`bronze_latest`) and turn it into typed tables: `stg_patients`, `stg_encounters`, `stg_conditions` and `stg_observations`, plus `stg_procedures`, `stg_medication_administrations` and `stg_encounter_organizations` for the readmission rules. Patient and encounter ids become salted SHA-256 keys, and the dates of each patient are shifted by one offset of -30 to +30 days, which comes from the salted id.
- Gold: the dbt models `dim_patient`, `fact_encounters`, `fact_lab_observations`, `int_inpatient_stays`, `gold_readmission_30d` and `readmission_summary`.

dbt (data build tool) runs the SQL models in dependency order and then runs the tests on each model. The dbt-duckdb adapter writes every model as a table in one DuckDB file. This is the default, and the Databricks run is optional.

The data never goes into git. It lives in the folder named by the `FHIR_DATA_DIR` environment variable: the raw bundles in `raw_fhir`, Bronze in `bronze`, and the DuckDB file in `dbt\fhir_lakehouse.duckdb`. `.gitignore` also excludes every Parquet and DuckDB file.

## Readmission results

`gold_readmission_30d` has one row for each eligible inpatient stay. A stay is eligible when the patient did not die during it and the data continues for at least 30 days after discharge. `readmitted_30d` is true when the next inpatient stay starts within 30 days of discharge and is not planned. Each row also has features such as age at admission, length of stay, prior inpatient and emergency visits, chronic conditions and the last BMI before discharge.

`readmission_summary` shows the effect of each rule. The eligible stays belong to 48 patients at every stage.

- Original logic: 14 of 160 stays readmitted (8.8%).
- After the transfer merge (rule b): 10 of 145 stays (6.9%).
- After the planned-readmission rules (a1 and a3): 1 of 145 stays (0.7%).

![Three checks on the next hospital stay: less than 24 hours after discharge, within 30 days, and planned care](docs/figures/readmission-checks.svg)

The diagram shows where the original 14 readmissions go: 4 are transfers, 9 are planned and 1 is counted.

Rule b merges transfers. Synthea writes a move to another unit or facility as a new inpatient encounter, so the original logic counted some transfers as readmissions. Rule b joins inpatient encounters of one patient into one stay when the next one starts less than 24 hours after the previous one ends, or overlaps it. This joined 26 encounters into 11 stays, so the count fell from 160 to 145, and it removed 4 readmissions. In all 4, a hospital admission (one of them to thoracic surgery) was followed by an ICU stay and then a ward stay. The rule is adapted from the Centers for Medicare & Medicaid Services (CMS) hospital-wide readmission measure, which leaves out the earlier stays in a transfer chain and counts readmissions from the final discharge. CMS applies this to transfers between hospitals. Here, 5 of the 11 joined stays are moves inside one organization, 5 are transfers to a skilled nursing facility, and 1 is a move between two organizations.

Rule a1 marks planned readmissions. A readmission is planned when its stay is for stage 1 lung cancer (non-small cell or small cell) or acute myeloid leukemia and includes chemotherapy. In other words, scheduled chemotherapy stays are not counted as readmissions. The rule is adapted from the CMS Planned Readmission Algorithm v4, where maintenance chemotherapy is always planned. Rule a3 does the same for organ and bone marrow transplants, which are also always planned in the CMS algorithm. The codes for both rules are in `dbt/seeds/planned_readmission_codes.csv`.

The first version of rule a1 covered only non-small cell lung cancer, because that was the only planned care in the 112-patient sample. A run on 1,000 living Synthea patients showed the gap: 101 of its 113 unplanned readmissions were scheduled chemotherapy for small cell lung cancer, and 2 were kidney transplants. The added codes do not change the results of the 112-patient sample.

One unplanned readmission remains: a lung cancer stay followed 17 days later by a stay for a heart attack (acute non-ST elevation myocardial infarction). An acute reason such as this keeps a readmission unplanned, even for a patient in chemotherapy.

## Larger run

The same models also ran on 5,000 living patients from Synthea 4.0.0 (5,762 with the deceased, 6,880,858 FHIR resources, about 20 GB of JSON). This run used a cloud machine with 4 cores and 15 GB of memory, not the laptop. Bronze took 458 seconds and `dbt build` took 86 seconds. All 49 steps passed.

- Original logic: 1,059 of 7,822 stays readmitted (13.5%).
- After the transfer merge (rule b): 927 of 7,415 stays (12.5%).
- After the planned-readmission rules (a1 and a3): 65 of 7,415 stays (0.9%).

Of the 65, 27 are ward stays 1 to 29 days after heart surgery, which may be planned follow-up care. No code shows this, so they still count. [docs/larger-run.md](docs/larger-run.md) has the time and memory of each step, the stays that CMS would leave out, and the commands to repeat the run.

## Databricks run

The same dbt models also ran on Databricks Free Edition, on its serverless SQL warehouse (size 2X-Small), with the dbt-databricks adapter. There is one set of model files. The SQL that DuckDB and Databricks write differently, such as reading a path from FHIR JSON, is in macros in `dbt/macros`, and dbt picks the version for the database it runs on.

`run_databricks.py` uploads the Bronze file, runs `dbt build` on Databricks and then compares every table with the local DuckDB file. All 49 steps passed in both runs, and the readmission results are the same as on DuckDB:

- 112 patients: 14 of 160, 10 of 145 and 1 of 145 stays. `dbt build` took 72 seconds. All 16 tables were compared row by row.
- 5,000 living patients: 1,059 of 7,822, 927 of 7,415 and 65 of 7,415 stays. `dbt build` took 94 seconds. 13 tables were compared row by row. The 3 tables with more than 1 million rows were compared by row count, because a full comparison would download millions of rows.

The only differences are in two rounded columns, `length_of_stay_days` and `days_to_next_admit`. When a value is exactly halfway, such as 0.075 days, DuckDB can round it down where Databricks rounds it up. This changed 5 values in the small run and 124 in the large run, each by 0.01 days. No readmission flag uses these columns.

The Free Edition is small, so this run shows that the project works on both databases. It does not show how Databricks performs on a large cluster.

## dbt lineage

<img src="docs/figures/lineage.png" width="600" alt="Simplified dbt lineage, top to bottom: Bronze, the latest copy of each resource, staging tables for stays, patients and treatments, merged stays, the 30-day readmission table and its summary. A code list for planned care also feeds the readmission table.">

The diagram shows the path to the readmission table, simplified from the dbt lineage graph. It leaves out `stg_patient_map`, three other Gold tables (`dim_patient`, `fact_encounters` and `fact_lab_observations`) and three direct links between tables.

## Data quality

`dbt build` runs 33 tests:

- 8 unique and 15 not_null tests on the keys of the staging, intermediate and Gold models.
- 3 relationships tests: every lab row has a patient in `dim_patient` and an encounter in `fact_encounters`, and every readmission row has its index encounter in `fact_encounters`.
- 3 custom checks carried over from the quality gates of the original Python version: no encounter ends before it starts, no lab row has a negative age, and the readmission table is not empty.
- 2 checks on the readmission rules: no two stays of one patient are less than 24 hours apart after the merge, and every planned readmission has one of the chemotherapy or transplant codes.
- 2 regression tests: the chemotherapy patient has no unplanned readmissions, and the lung cancer stay followed by the heart attack stays unplanned. If the patient is not in the data, then the test checks nothing and counts as a pass.

With the seed and the 15 models, a full build has 49 steps. All 49 pass. They also pass with a different `FHIR_HASH_SALT`, because the regression tests find their patients by Synthea id through the same key macro as the models.

GitHub Actions runs `run_all.py` on every push ([dbt-build.yml](.github/workflows/dbt-build.yml)). It downloads the same Synthea sample that the numbers above come from, pinned to one commit of the Synthea sample repository and checked by SHA-256. Both regression-test patients are in that sample, so those two tests do a real check on every push. The last step compares the resource count and the three readmission results with the numbers in this README, and the run fails if any of them differ.

## Limits

- The data is synthetic, in the 112-patient sample and in the larger run. This means the results show that the pipeline works, not anything about real hospitals.
- The final rate in the 112-patient sample is 1 readmission in 145 stays. This has no statistical weight.
- Synthea has no discharge disposition, so the time gap is the only transfer signal. As such, a real readmission that starts less than 24 hours after discharge is merged into the index stay.
- Rule b also joins 5 moves from a hospital to a skilled nursing facility. CMS does not treat these as hospital transfers and starts the 30 days at the hospital discharge. In this data the difference does not hide any readmission.
- 12 of the 145 stays are skilled nursing facility stays that rule b did not join to a hospital stay. CMS would not count them as hospital stays. Without them, the result is 1 of 133 stays (0.8%).
- The planned-care codes cover the inpatient chemotherapy and the transplants in the Synthea 4.0.0 modules. Other planned care in the CMS list, such as rehabilitation, is not in the seed.

See [docs/known-issues.md](docs/known-issues.md) for other known issues and [docs/decisions.md](docs/decisions.md) for the reasons behind each design choice.

## Run it yourself

You need Python on Windows 11. The project was tested with Python 3.14.7. Run these steps in PowerShell, from the folder that holds this README.

1. Create the virtual environment and install the packages (DuckDB, PyArrow, pandas, dbt-core and dbt-duckdb):

   ```powershell
   python -m venv .venv
   .\.venv\Scripts\python.exe -m pip install -r requirements.txt
   ```

2. Set the data folder. `setx` saves it for new windows, and the second line sets it in this window:

   ```powershell
   setx FHIR_DATA_DIR C:\data\fhir-lakehouse-local
   $env:FHIR_DATA_DIR = "C:\data\fhir-lakehouse-local"
   ```

3. Create the folders and download the Synthea sample behind the numbers above. It is about 39 MB and expands to 114 JSON files (about 500 MB): 112 patient bundles plus one hospital and one practitioner bundle.

   ```powershell
   New-Item -ItemType Directory -Force "$env:FHIR_DATA_DIR\raw_fhir", "$env:FHIR_DATA_DIR\dbt" | Out-Null
   Invoke-WebRequest -Uri "https://raw.githubusercontent.com/synthetichealth/synthea-sample-data/88f0535658d12b64c49ae52c9831b1104c0f48bd/downloads/latest/synthea_sample_data_fhir_latest.zip" -OutFile "$env:FHIR_DATA_DIR\synthea_fhir.zip"
   Expand-Archive "$env:FHIR_DATA_DIR\synthea_fhir.zip" -DestinationPath "$env:FHIR_DATA_DIR\raw_fhir" -Force
   ```

   The link points to one commit, because Synthea regenerates this file and newer versions give different counts. For the newest version, replace the commit hash in the link with `main`. The download of 2026-12-23 has 118 patients and does not contain the two patients that the regression tests look for, so those two tests pass without checking anything.

4. Run the pipeline. `run_all.py` runs `01_bronze_ingest.py` and then `dbt build`, and stops at the first failure.

   ```powershell
   .\.venv\Scripts\python.exe run_all.py
   ```

   To try a smaller sample first, add `--limit 30` to `run_all.py`, which Bronze applies to the bundle files. The first 30 files also lack the two patients.

To run dbt on its own, for example after a change to a model:

```powershell
cd dbt
..\.venv\Scripts\dbt.exe build --profiles-dir .
```

Run dbt from the `dbt` folder, because `--profiles-dir .` points to `dbt/profiles.yml`.

The keys are hashed with the salt in `FHIR_HASH_SALT`. If it is not set, the default `local-dev-salt-change-me` is used, which is a development placeholder and not a secret. The default is acceptable here because Synthea patients are not real. Real patient data would need a private salt, kept in a secret manager and out of git. To use your own salt, set it in the same window before you run:

```powershell
$env:FHIR_HASH_SALT = "any-long-random-string"
```

A new salt changes every key, so use the same salt for every run you want to compare.

### Run it on Databricks (optional)

You need a [Databricks Free Edition](https://docs.databricks.com/aws/en/getting-started/free-edition) account and a finished local run. Install the adapter, set your workspace address (it ends in `.cloud.databricks.com`) and start the script:

```powershell
.\.venv\Scripts\python.exe -m pip install -r requirements-databricks.txt
$env:DATABRICKS_HOST = Read-Host "Workspace address"
.\.venv\Scripts\python.exe run_databricks.py
```

A browser window opens for the sign-in, so no access token is needed. The Databricks SDK saves the sign-in in your user folder, outside the repository. The tables go to the schemas `bronze` and `fhir_lakehouse` in the catalog `workspace`, and each run replaces the tables of the run before.

## Project layout

- `01_bronze_ingest.py`: the Bronze ingest.
- `common.py`: shared paths, including `FHIR_DATA_DIR`, and the DuckDB connection settings.
- `run_all.py`: runs Bronze ingest and then `dbt build`.
- `run_databricks.py`: runs the dbt models on Databricks and compares the tables with DuckDB.
- `requirements.txt`: pinned Python packages. `requirements-databricks.txt` adds the Databricks adapter.
- `dbt/`: the dbt project. `models/staging` is Silver, `models/intermediate` holds the merged inpatient stays, `models/gold` is Gold, `tests` holds the custom and regression tests, `seeds` holds the planned-readmission codes, and `macros` holds the key and parsing macros and the SQL that differs between DuckDB and Databricks.
- `docs/`: decisions, known issues, progress notes, the larger run and the README diagrams.
- `legacy/`: the original Python Silver and Gold scripts.
- `sample_output/`: Gold CSV files and the console output from a run of the original Python version.

## Original Python version

The first version of this project built Silver and Gold in Python, with 10 quality gates in place of the dbt tests. Those scripts are in [legacy/](legacy/README.md) and are kept as the parity baseline: the dbt Silver models matched their output with 0 differing rows. They do not include rule b or rule a1, so they reproduce the original result of 14 readmissions in 160 stays.
