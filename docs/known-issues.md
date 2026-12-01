# Known issues

## Pipeline

Bronze is append-only, so it gets bigger with each run. On 2026-11-30 there were 3 run files in Bronze.

dim_patient has no fixed row order, because its query has no ORDER BY. The row order changes between runs, so dim_patient.csv does not match the sample byte for byte.

The README says 10 gates. The 10th gate ("readmission table is empty") prints a line only when it fails, so a good run shows 9 PASS lines.

03_gold_and_checks.py line 179 does not print the real FHIR_DATA_DIR path for the Gold files. It prints a short path (for example gold/dim_patient.parquet), so the reader cannot see that the files are in C:\data\fhir-lakehouse-local.

## Readmission measure

Patient d49b23deb8 has 6 readmissions about 28 to 30 days apart, and patient f767b0a089 has 4. These are likely planned treatment visits. The measure does not exclude them yet.

One readmission came 0.2 days after discharge. This is likely a same-day transfer. The measure does not exclude it yet.

## dbt

In dbt build, a failed test stops only the downstream models. The table that failed the test is already built. The Python pipeline is different: when a gate fails, it writes no Gold files.

sources.yml finds the Silver files through config: meta: external_location. Check this setting again when you move to dbt v2.

When FHIR_DATA_DIR is not set, dbt uses ../data. This path is relative to the folder where dbt runs, so run dbt from the dbt folder. common.py does not have this limit.
