# Progress

Dates are Toronto time.

## Done

2026-11-30: The first local run passed. The full run took 10.4 s.

2026-11-30: common.py reads the data folder from the FHIR_DATA_DIR environment variable. The data is in C:\data\fhir-lakehouse-local, outside OneDrive.

2026-11-30: The git repository started with commit 7f981c5.

2026-11-30: A baseline run matched the expected numbers: 161,528 Bronze resources, 14 of 160 stays readmitted (8.8%), 48 patients, and 9 PASS lines with no FAIL.

2026-11-30: The project is on GitHub. The dbt work is on the branch dbt-port.

2026-11-30: dbt-duckdb builds Gold from Silver and replaces the Python quality gates with dbt tests.

2026-11-30: Rule b (transfer merge) and rule a1 (planned chemotherapy readmissions) are in dbt. readmission_summary: 14 of 160 (8.8%), then 10 of 145 (6.9%), then 1 of 145 (0.7%), with 48 patients.

2026-12-01: Key tests on every new model. The regression tests find patients by Synthea id, so they pass with any salt.

2026-12-01: Silver is in dbt. The dbt staging models matched the Python Silver with 0 differing rows. The Python Silver and Gold scripts moved to legacy/. run_all.py runs Bronze ingest and then dbt build: 49 PASS (1 seed, 15 models, 33 tests).

2026-12-02: README.md describes the dbt pipeline and the legacy/ folder.

2026-12-23: The two regression tests check nothing when their patient is not in the data, so run_all.py works on a new Synthea download. They still fail when the patient is present and the result is wrong.

2026-12-24: GitHub Actions runs run_all.py on every push, on the pinned Synthea sample behind the README numbers (synthea-sample-data commit 88f0535). The run fails if the resource count or the readmission results differ from the README. The README download link points to the same commit.

2026-12-24: The branch dbt-port is merged into main. GitHub Actions passed on main.

2026-12-24: The pipeline ran on 1,000 living Synthea patients. Rule a1 now also covers small cell lung cancer and acute myeloid leukemia, and rule a3 marks transplants as planned (see docs/decisions.md). The 112-patient results did not change.

2026-12-24: The pipeline ran on 5,000 living Synthea patients: 65 of 7,415 stays (0.9%) after all the rules. See docs/larger-run.md.

2026-12-24: The same dbt models ran on Databricks Free Edition, with 112 patients and with 5,000 living patients. All 49 steps passed in both runs, and the readmission results match DuckDB. See "Databricks run" in README.md.
