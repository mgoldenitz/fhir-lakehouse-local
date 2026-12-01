"""Shared paths and helpers for the pipeline scripts."""
import os
from pathlib import Path

import duckdb

ROOT = Path(__file__).resolve().parent
DATA = Path(os.environ.get("FHIR_DATA_DIR") or ROOT / "data")
RAW = DATA / "raw_fhir"
BRONZE = DATA / "bronze"
SILVER = DATA / "silver"
GOLD = DATA / "gold"

DEFAULT_SALT = "local-dev-salt-change-me"


def ensure_dirs():
    for d in (RAW, BRONZE / "fhir_resources", SILVER, GOLD):
        d.mkdir(parents=True, exist_ok=True)


def sql_path(p: Path) -> str:
    """Path string that DuckDB accepts on Windows and Linux, quoted for SQL."""
    return "'" + p.as_posix().replace("'", "''") + "'"


def connect():
    con = duckdb.connect()  # in-memory; every layer is persisted as Parquet
    # Parse FHIR timestamps with offsets as UTC, whatever the PC's time zone is.
    con.execute("SET TimeZone = 'UTC'")
    return con


def hash_salt() -> str:
    salt = os.environ.get("FHIR_HASH_SALT", DEFAULT_SALT)
    if salt == DEFAULT_SALT:
        print("Note: FHIR_HASH_SALT is not set, using the default development salt.")
    return salt


class QualityGateError(SystemExit):
    pass
