# Decisions

## Data folder outside OneDrive

common.py reads the data folder from the FHIR_DATA_DIR environment variable. It is set with setx to C:\data\fhir-lakehouse-local. If FHIR_DATA_DIR is not set, the scripts fall back to the data folder inside the project.

Reason: the data is about 500 MB, and it must stay out of OneDrive.
