"""Run Bronze ingest, then dbt build (Silver, Gold and tests). Stops at the first failure."""
import subprocess
import sys
from pathlib import Path

here = Path(__file__).resolve().parent
# dbt is installed in the same venv as this Python.
dbt = Path(sys.executable).parent / ("dbt.exe" if sys.platform == "win32" else "dbt")

steps = [
    ("01_bronze_ingest.py", [sys.executable, str(here / "01_bronze_ingest.py"), *sys.argv[1:]], here),  # e.g. --limit 30
    ("dbt build", [str(dbt), "build", "--profiles-dir", "."], here / "dbt"),
]
for name, cmd, cwd in steps:
    print(f"\n=== {name} ===", flush=True)
    rc = subprocess.call(cmd, cwd=cwd)
    if rc:
        sys.exit(rc)
