"""Bronze: land every resource from each Synthea bundle, unchanged, with audit metadata.

Each run writes a new Parquet file under data/bronze/fhir_resources/, so earlier
runs are never overwritten. Silver reads all runs and keeps the latest copy of
each resource.
"""
import argparse
import glob
import hashlib
import json
from datetime import datetime, timezone
from pathlib import Path

import pyarrow as pa
import pyarrow.parquet as pq

from common import BRONZE, DATA, RAW, ensure_dirs

SCHEMA = pa.schema([
    ("run_id", pa.string()),
    ("source_file", pa.string()),
    ("file_sha256", pa.string()),
    ("ingested_at", pa.timestamp("us", tz="UTC")),
    ("resource_type", pa.string()),
    ("resource_id", pa.string()),
    ("full_url", pa.string()),
    ("resource_sha256", pa.string()),
    ("resource_json", pa.string()),
])


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--limit", type=int, default=None,
                    help="only ingest the first N bundle files (sorted by name)")
    args = ap.parse_args()

    ensure_dirs()
    files = sorted(glob.glob(str(RAW / "*.json")))
    if args.limit:
        files = files[: args.limit]
    if not files:
        raise SystemExit(f"No .json bundles found in {RAW}. See README step 2.")

    now = datetime.now(timezone.utc)
    run_id = now.strftime("%Y%m%dT%H%M%S%fZ")
    out = BRONZE / "fhir_resources" / f"run_{run_id}.parquet"
    writer = pq.ParquetWriter(out, SCHEMA, compression="zstd")
    total = 0
    by_type = {}
    try:
        for path in files:
            with open(path, "rb") as f:
                raw_bytes = f.read()
            bundle = json.loads(raw_bytes)
            file_hash = hashlib.sha256(raw_bytes).hexdigest()
            rows = {name: [] for name in SCHEMA.names}
            for entry in bundle.get("entry", []):
                res = entry.get("resource", {})
                res_json = json.dumps(res, separators=(",", ":"), ensure_ascii=False)
                rt = res.get("resourceType")
                rows["run_id"].append(run_id)
                rows["source_file"].append(Path(path).name)
                rows["file_sha256"].append(file_hash)
                rows["ingested_at"].append(now)
                rows["resource_type"].append(rt)
                rows["resource_id"].append(res.get("id"))
                rows["full_url"].append(entry.get("fullUrl"))
                rows["resource_sha256"].append(hashlib.sha256(res_json.encode("utf-8")).hexdigest())
                rows["resource_json"].append(res_json)
                by_type[rt] = by_type.get(rt, 0) + 1
            n = len(rows["run_id"])
            if n:
                writer.write_table(pa.table(rows, schema=SCHEMA))
                total += n
    finally:
        writer.close()

    print(f"Bronze run {run_id}: {len(files)} files, {total:,} resources -> {out.relative_to(DATA).as_posix()}")
    for rt in ("Patient", "Encounter", "Condition", "Observation"):
        print(f"  {rt:<12} {by_type.get(rt, 0):>8,}")


if __name__ == "__main__":
    main()
