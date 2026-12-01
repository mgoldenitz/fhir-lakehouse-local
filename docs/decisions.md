# Decisions

## Data folder outside OneDrive

common.py reads the data folder from the FHIR_DATA_DIR environment variable. It is set with setx to C:\data\fhir-lakehouse-local. If FHIR_DATA_DIR is not set, the scripts fall back to the data folder inside the project.

Reason: the data is about 500 MB, and it must stay out of OneDrive.

## Readmission rules: transfer merge (rule b) and planned chemotherapy (rule a1)

Date: 2026-11-30. These rules apply only to the dbt project. 03_gold_and_checks.py keeps the old logic, so its gold_readmission_30d no longer matches the dbt table.

Rule b merges transfers. int_inpatient_stays joins consecutive IMP encounters of one patient into one stay when the next part starts less than 24 hours after the end of the stay so far, or before it ends. The stay keeps the start, type, reason and organization of the first part, and the latest end of all parts. It also keeps part_count and the list of encounter keys. This is adapted from the transfer handling in the CMS hospital-wide readmission measure, where a transfer to another unit or hospital continues the index stay and is not a readmission.

Rule a1 marks planned readmissions. A readmission is planned when the readmit stay has the reason 424132000 (non-small cell carcinoma of lung, TNM stage 1) and one of its parts has the procedure 703423002 (combined chemotherapy and radiation therapy) or the medication 1736854 (cisplatin) or 583214 (paclitaxel). The codes are in dbt/seeds/planned_readmission_codes.csv. This is adapted from the CMS Planned Readmission Algorithm v4, where maintenance chemotherapy is always planned. An acute reason, such as 401314000 (NSTEMI), keeps the readmission unplanned. As in CMS, only the first readmission after each index stay is judged.

readmitted_30d is now the unplanned flag. readmitted_30d_any keeps the flag before the planned rule. readmission_summary shows the effect of each rule: 14 of 160 stays (8.8%) at the start, 10 of 145 (6.9%) after rule b, and 1 of 145 (0.7%) after rule a1.

Rule a2 was dropped. It marked a readmission as planned from the time pattern alone (about 28 to 30 days after discharge). The pattern also fits unplanned returns, and the CMS algorithm uses procedure and diagnosis codes, not time. Rule a1 finds the same chemotherapy visits from their codes.

Limits:

- Synthea has no discharge disposition, so the time gap is the only transfer signal. A real readmission that starts less than 24 hours after discharge is merged into the index stay.
- The chemotherapy codes fit only this Synthea lung cancer module. Other treatments in the CMS list (for example other chemotherapy, dialysis or rehabilitation) are not in the seed.
- The final rate is 1 readmission in 145 stays. This has no statistical weight.
