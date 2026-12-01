# Known issues

## Pipeline

Bronze is append-only, so it gets bigger with each run. On 2026-11-30 there were 3 run files in Bronze.

dim_patient has no fixed row order, because its query has no ORDER BY. The row order changes between runs, so dim_patient.csv does not match the sample byte for byte.

The README says 10 gates. The 10th gate ("readmission table is empty") prints a line only when it fails, so a good run shows 9 PASS lines.

03_gold_and_checks.py line 179 does not print the real FHIR_DATA_DIR path for the Gold files. It prints a short path (for example gold/dim_patient.parquet), so the reader cannot see that the files are in C:\data\fhir-lakehouse-local.

## Readmission measure

Fixed in dbt only (see docs/decisions.md): the planned chemotherapy visits of d49b23deb8 and f767b0a089 are now planned (rule a1), and the 0.2-day readmission of f4734829c4 is now merged as a transfer (rule b). 03_gold_and_checks.py still has the old logic.

Synthea has no discharge disposition, so the time gap is the only transfer signal. A real readmission less than 24 hours after discharge is merged into the index stay.

The planned-readmission codes fit only this Synthea lung cancer module. Other planned care is not in the seed.

The final rate is 1 readmission in 145 stays. This has no statistical weight.

The regression tests find patients by the first 10 characters of patient_key. These keys depend on FHIR_HASH_SALT. If the salt changes, update the tests.

The dbt macro pkey puts the salt into the compiled SQL under dbt/target. That folder is in .gitignore.

## dbt

In dbt build, a failed test stops only the downstream models. The table that failed the test is already built. The Python pipeline is different: when a gate fails, it writes no Gold files.

sources.yml finds the Silver files through config: meta: external_location. Check this setting again when you move to dbt v2.

When FHIR_DATA_DIR is not set, dbt uses ../data. This path is relative to the folder where dbt runs, so run dbt from the dbt folder. common.py does not have this limit.
