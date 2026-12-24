# Larger Synthea run

Date: 2026-12-24. The pipeline ran on 5,000 living patients from Synthea 4.0.0. The code and the rules were those of commit b1e6c99.

## Machine

This run used a Linux cloud machine with 4 cores and 15 GB of memory, Java 21 and Python 3.14.6. It did not run on the Windows laptop.

## Data

- 5,762 patients: 5,000 living and 762 deceased. Synthea adds deceased patients until it reaches the number of living patients that you ask for.
- 6,880,858 FHIR resources in 5,764 files, about 20 GB. This is more than the memory of the machine.
- 1.1 GB in Bronze and 2.7 GB in the dbt DuckDB file.

## Time and memory

| Step | 1,000 living patients | 5,000 living patients | Peak memory at 5,000 |
|---|---|---|---|
| Synthea | 105 s | 449 s | 7.1 GB |
| Bronze ingest | 103 s | 458 s | 0.8 GB |
| dbt build | 27 s | 86 s | 11.8 GB |

Bronze reads one file at a time, so its memory stays low. DuckDB takes up to 80% of the memory of the machine by default, so its peak depends on the machine. Synthea had a limit of 8 GB (`-Xmx8g`) in the 5,000 run.

## Results

All 49 steps of `dbt build` passed. The two regression tests checked nothing, because their patients are not in this data.

| Stage | Readmitted | Stays | Rate |
|---|---|---|---|
| Original | 1,059 | 7,822 | 13.5% |
| After the transfer merge (rule b) | 927 | 7,415 | 12.5% |
| After the planned rules (a1 and a3) | 65 | 7,415 | 0.9% |

Rule a1 marked 857 readmissions as planned (464 for non-small cell and 393 for small cell lung cancer, from 61 patients), and rule a3 marked 5 kidney transplants. No unplanned readmission has a chemotherapy or transplant code.

The 65 unplanned readmissions come from 60 patients. The largest group is 27 ward stays after bypass or heart valve surgery, 1 to 29 days after discharge. They may be planned follow-up care, but no code shows this, so they still count.

Rule b joined 748 encounters into 323 stays. 96 of these stays include a move to a skilled nursing facility.

CMS leaves out some of these index stays: 739 skilled nursing facility stays that rule b did not join to a hospital stay, 631 drug rehabilitation stays and 2,206 chemotherapy stays. Without them, the result is 49 of 3,839 stays (1.3%).

## Run it again

Download `synthea-with-dependencies.jar` from the [Synthea 4.0.0 release](https://github.com/synthetichealth/synthea/releases/tag/v4.0.0) (SHA-256 `ed43c20ad40ba5c3bc724503a5af032715fe3c491620b766148e7c2361e6ecc1`). This is the command on Linux:

```bash
LC_ALL=C.UTF-8 java -Dsun.jnu.encoding=UTF-8 -Dfile.encoding=UTF-8 -Xmx8g -jar synthea-with-dependencies.jar \
  -s 20261224 -cs 20261224 -r 20261201 -e 20261201 -p 5000 --exporter.baseDirectory=./output/ Massachusetts
```

Put the files from `output/fhir` in the `raw_fhir` folder of a new data folder, point `FHIR_DATA_DIR` to that data folder, create an empty `dbt` folder in it and run `run_all.py`.

Without the UTF-8 settings, Synthea could not write the files of patients with accented names on this machine. It printed an error for each one and went on, so 30 patients were missing from the first try at 1,000.

The same seed gives almost the same data, but not exactly. In two runs with 1,000 living patients, 1,115 of the 1,119 files that both runs wrote were identical. Because of this, small differences from the numbers above are possible.
