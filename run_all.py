"""Run Bronze, Silver and Gold in order. Stops at the first failure."""
import subprocess
import sys
from pathlib import Path

here = Path(__file__).resolve().parent
for script in ("01_bronze_ingest.py", "02_silver_transform.py", "03_gold_and_checks.py"):
    print(f"\n=== {script} ===", flush=True)
    extra = sys.argv[1:] if script.startswith("01") else []  # e.g. --limit 30
    rc = subprocess.call([sys.executable, str(here / script), *extra])
    if rc:
        sys.exit(rc)
