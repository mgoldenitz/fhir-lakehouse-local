"""Run the same dbt models on Databricks and compare every table with the local DuckDB file.

Run run_all.py first. Set DATABRICKS_HOST to the workspace address. A browser window asks you to sign in.
Only the newest Bronze file is uploaded. Stops at the first failure.
"""
import os
import subprocess
import sys
from pathlib import Path

import duckdb
import pyarrow.parquet as pq
from databricks import sql
from databricks.sdk import WorkspaceClient
from databricks.sdk.core import Config

from common import BRONZE, DATA, ROOT, hash_salt

CATALOG = "workspace"
SCHEMA = "fhir_lakehouse"
VOLUME = f"/Volumes/{CATALOG}/bronze/landing"
# Larger tables are compared by row count only, so a big run does not download millions of rows.
MAX_ROWS = 1_000_000
# DuckDB and Databricks round exact ties differently (0.075 becomes 0.07 or 0.08).
ROUNDED = {"length_of_stay_days", "days_to_next_admit"}


def sign_in():
    host = os.environ.get("DATABRICKS_HOST", "").strip().removeprefix("https://").split("/")[0]
    if not host:
        raise SystemExit("Set DATABRICKS_HOST to your workspace address first. See README.md.")
    # The same client id as dbt-databricks, so dbt reuses this sign-in.
    config = Config(host=f"https://{host}", client_id="dbt-databricks", auth_type="external-browser")
    warehouse = next(iter(WorkspaceClient(config=config).warehouses.list()), None)
    if warehouse is None:
        raise SystemExit("The workspace has no SQL warehouse.")
    os.environ["DATABRICKS_HOST"] = host
    os.environ["DATABRICKS_HTTP_PATH"] = f"/sql/1.0/warehouses/{warehouse.id}"
    return config


def connect(config):
    return sql.connect(
        server_hostname=os.environ["DATABRICKS_HOST"],
        http_path=os.environ["DATABRICKS_HTTP_PATH"],
        credentials_provider=lambda: config.authenticate,
        staging_allowed_local_path=str(BRONZE),
        use_cloud_fetch=False,
    )


def load_bronze(cur):
    files = sorted((BRONZE / "fhir_resources").glob("run_*.parquet"))
    if not files:
        raise SystemExit("No Bronze file found. Run run_all.py first.")
    newest = files[-1]
    cur.execute("SELECT current_timezone()")
    zone = cur.fetchone()[0]
    if zone not in ("UTC", "Etc/UTC"):
        raise SystemExit(f"The warehouse time zone is {zone}. The models need UTC.")
    cur.execute(f"CREATE SCHEMA IF NOT EXISTS {CATALOG}.bronze")
    cur.execute(f"CREATE VOLUME IF NOT EXISTS {CATALOG}.bronze.landing")
    print(f"Uploading {newest.name} ({newest.stat().st_size / 1e6:.0f} MB)", flush=True)
    cur.execute(f"PUT '{newest.as_posix()}' INTO '{VOLUME}/fhir_resources.parquet' OVERWRITE")
    cur.execute(f"""CREATE OR REPLACE TABLE {CATALOG}.bronze.fhir_resources AS
                    SELECT {', '.join(pq.read_schema(newest).names)}
                    FROM read_files('{VOLUME}/fhir_resources.parquet', format => 'parquet')""")
    cur.execute(f"SELECT count(*) FROM {CATALOG}.bronze.fhir_resources")
    print(f"Bronze on Databricks: {cur.fetchone()[0]:,} resources", flush=True)


def compare(cur):
    """Compare all tables with DuckDB, row by row in both directions (row counts above MAX_ROWS). True when they match."""
    con = duckdb.connect()
    con.execute("SET TimeZone = 'UTC'")
    path = (DATA / "dbt" / "fhir_lakehouse.duckdb").as_posix().replace("'", "''")
    con.execute(f"ATTACH '{path}' AS local (READ_ONLY)")

    def one_row(query):
        return con.execute(query).fetchall()[0]  # DuckDB needs every result read to the end

    tables = [r[0] for r in con.execute(
        "SELECT table_name FROM duckdb_tables() WHERE database_name = 'local' ORDER BY 1").fetchall()]
    same = True
    for table in tables:
        local_rows = one_row(f"SELECT count(*) FROM local.main.{table}")[0]
        if local_rows > MAX_ROWS:
            cur.execute(f"SELECT count(*) FROM {CATALOG}.{SCHEMA}.{table}")
            rows = cur.fetchall()[0][0]
            print(f"{table}: {rows:,} rows, {abs(rows - local_rows)} more or fewer than DuckDB (count only)", flush=True)
            same = same and rows == local_rows
            continue
        columns = [(r[0], r[1]) for r in con.execute(f"DESCRIBE local.main.{table}").fetchall()]
        if table == "bronze_latest":  # the JSON is the uploaded text itself, so the keys are enough
            columns = [c for c in columns if c[0] != "j"]
        cur.execute(f"SELECT {', '.join(name for name, _ in columns)} FROM {CATALOG}.{SCHEMA}.{table}")
        con.register("remote", cur.fetchall_arrow())
        exact = ", ".join(f"CAST({n} AS {t}) AS {n}" for n, t in columns if n not in ROUNDED)
        differing = one_row(f"""
            SELECT (SELECT count(*) FROM (SELECT {exact} FROM local.main.{table} EXCEPT ALL SELECT {exact} FROM remote))
                 + (SELECT count(*) FROM (SELECT {exact} FROM remote EXCEPT ALL SELECT {exact} FROM local.main.{table}))
        """)[0]
        line = f"{table}: {one_row('SELECT count(*) FROM remote')[0]:,} rows, {differing} differing"
        for name in [n for n, _ in columns if n in ROUNDED]:
            key = columns[0][0]
            off, worst = one_row(f"""
                SELECT count(*), coalesce(max(abs(coalesce(l.{name}, -1e9) - coalesce(r.{name}, -1e9))), 0)
                FROM local.main.{table} l JOIN remote r USING ({key})
                WHERE l.{name} IS DISTINCT FROM r.{name}""")
            line += f", {off} {name} values rounded differently (largest gap {worst:.2f})"
            same = same and worst < 0.011
        print(line, flush=True)
        same = same and differing == 0
        con.unregister("remote")
    cur.execute(f"SELECT stage, readmitted, stays FROM {CATALOG}.{SCHEMA}.readmission_summary ORDER BY stage_order")
    for stage, readmitted, stays in cur.fetchall():
        print(f"{stage}: {readmitted} of {stays}")
    return same


def main():
    hash_salt()
    config = sign_in()
    with connect(config) as con, con.cursor() as cur:
        load_bronze(cur)
    dbt = Path(sys.executable).parent / ("dbt.exe" if sys.platform == "win32" else "dbt")
    rc = subprocess.call([str(dbt), "build", "--profiles-dir", ".", "--target", "databricks"], cwd=ROOT / "dbt")
    if rc:
        sys.exit(rc)
    with connect(config) as con, con.cursor() as cur:
        if not compare(cur):
            raise SystemExit("The Databricks tables differ from DuckDB.")
    print("Databricks and DuckDB match.")


if __name__ == "__main__":
    main()
