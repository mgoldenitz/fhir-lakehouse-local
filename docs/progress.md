# Progress

Dates are Toronto time.

## Done

2026-11-30: The first local run passed. The full run took 10.4 s.

2026-11-30: common.py reads the data folder from the FHIR_DATA_DIR environment variable. The data is in C:\data\fhir-lakehouse-local, outside OneDrive.

2026-11-30: The git repository started with commit 7f981c5.

2026-11-30: A baseline run matched the expected numbers: 161,528 Bronze resources, 14 of 160 stays readmitted (8.8%), 48 patients, and 9 PASS lines with no FAIL.

## Next steps, in order

1. Push to a private GitHub repository.
2. Set up dbt-duckdb.
3. Exclude planned readmissions.
4. Exclude same-day transfers.
