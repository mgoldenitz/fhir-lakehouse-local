# fhir-lakehouse-local

* Data is in FHIR_DATA_DIR (C:\data\fhir-lakehouse-local), not in this OneDrive folder. Small config or print-text changes are permitted. Ask before you change transform or check logic.
* The pipeline is 01_bronze_ingest.py (Python) and then dbt build in dbt/. run_all.py runs both. Silver is the dbt staging models (stg_patients, stg_encounters, stg_conditions, stg_observations), Gold is in dbt/models/gold, and the checks are dbt tests.
* legacy/ has the original Python Silver and Gold scripts. They are the parity baseline only. Do not change them, and do not add new rules to them.
