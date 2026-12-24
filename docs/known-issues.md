# Known issues

## Pipeline

Bronze is append-only, so it gets bigger with each run. On 2026-11-30 there were 3 run files in Bronze.

In legacy/03_gold_and_checks.py, dim_patient has no fixed row order, because its query has no ORDER BY. The row order changes between runs, so dim_patient.csv does not match the sample byte for byte. The dbt model sorts by patient_key.

legacy/README.md says 10 gates. The 10th gate ("readmission table is empty") prints a line only when it fails, so a good run shows 9 PASS lines.

legacy/03_gold_and_checks.py line 179 does not print the real FHIR_DATA_DIR path for the Gold files. It prints a short path (for example gold/dim_patient.parquet), so the reader cannot see that the files are in C:\data\fhir-lakehouse-local.

## Readmission measure

Fixed in dbt only (see docs/decisions.md): the planned chemotherapy visits of d49b23deb8 and f767b0a089 are now planned (rule a1), and the 0.2-day readmission of f4734829c4 is now merged as a transfer (rule b). legacy/03_gold_and_checks.py still has the old logic.

Synthea has no discharge disposition, so the time gap is the only transfer signal. A real readmission less than 24 hours after discharge is merged into the index stay.

The planned-readmission codes cover the inpatient chemotherapy and the transplants in the Synthea 4.0.0 modules. Other planned care, such as rehabilitation, is not in the seed.

The final rate is 1 readmission in 145 stays. This has no statistical weight.

The dbt macro pkey puts the salt into the compiled SQL under dbt/target. That folder is in .gitignore.

## dbt

In dbt build, a failed test stops only the downstream models. The table that failed the test is already built. The Python pipeline is different: when a gate fails, it writes no Gold files.

sources.yml finds the Bronze files through config: meta: external_location. Check this setting again when you move to dbt v2.

When FHIR_DATA_DIR is not set, dbt uses ../data. This path is relative to the folder where dbt runs, so run dbt from the dbt folder. common.py does not have this limit.

## Databricks

DuckDB and Databricks round exact ties differently. For example, a stay of 108 minutes is 0.075 days, which is 0.07 in DuckDB and 0.08 in Databricks. This affects only length_of_stay_days and days_to_next_admit, by 0.01 days. run_databricks.py counts these values separately and accepts a gap of 0.01.

run_databricks.py compares tables with more than 1 million rows by row count only.

run_databricks.py uploads only the newest Bronze file. The results match DuckDB when that file has every resource, which is the case after a normal run_all.py.

Databricks Free Edition has a daily limit on compute. When it is reached, compute stops until the next day.
