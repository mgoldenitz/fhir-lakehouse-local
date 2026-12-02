# Legacy Python transforms

These two scripts are the original Python version of the Silver and Gold layers. The dbt project in dbt/ replaced them on 2026-12-01.

- 02_silver_transform.py writes the Silver Parquet files (patients, encounters, conditions, observations).
- 03_gold_and_checks.py builds the Gold tables and runs the 10 quality gates.

They are kept as the parity baseline. The dbt staging models stg_patients, stg_encounters, stg_conditions and stg_observations gave the same rows, column names and types as 02_silver_transform.py (EXCEPT ALL in both directions, 2026-12-01).

They do not include the transfer-merge rule (rule b) or the planned-readmission rule (rule a1). Their gold_readmission_30d therefore does not match the dbt table. See docs/decisions.md.

run_all.py does not run them. They import common.py from the project root, so run them from the root with PYTHONPATH set, for example in PowerShell:

    $env:PYTHONPATH = "."; python legacy/02_silver_transform.py
