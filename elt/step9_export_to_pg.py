"""Step 9 (opt-in): Exports Gold OMOP tables and Athena vocabulary from DuckDB into PostgreSQL for OHDSI DQD validation."""
import os
import duckdb
import psycopg2

DB_PATH = os.getenv("MIMIC_DB", "/duckdb/mimic4.db")
PG_HOST = os.getenv("PG_HOST", "postgres")
PG_DB = os.getenv("PG_DB", "mimic_omop")
PG_USER = os.getenv("PG_USER", "postgres")
PG_PASSWORD = os.getenv("PG_PASSWORD", "omop_password")

GOLD_SCHEMA = "gold"          # DuckDB schema: main_gold → exposed as 'gold' via dbt
ATHENA_SCHEMA = "athena"
FORCE_RELOAD = os.getenv("FORCE_RELOAD", "false").lower() == "true"

def get_existing_pg_tables(pg, schema):
    with pg.cursor() as cur:
        cur.execute(
            "SELECT table_name FROM information_schema.tables WHERE table_schema = %s;",
            (schema,)
        )
        return {row[0].lower() for row in cur.fetchall()}

def export_to_postgres():
    if os.path.exists("/results/export_done.flag"):
        os.remove("/results/export_done.flag")

    pg = psycopg2.connect(dbname=PG_DB, user=PG_USER, password=PG_PASSWORD, host=PG_HOST, port=5432)
    pg.autocommit = True
    with pg.cursor() as cur:
        cur.execute("CREATE SCHEMA IF NOT EXISTS omop;")
        cur.execute("CREATE SCHEMA IF NOT EXISTS vocab;")
        cur.execute("ALTER DATABASE mimic_omop SET search_path TO omop, vocab, public;")

    existing_omop = set() if FORCE_RELOAD else get_existing_pg_tables(pg, "omop")
    existing_vocab = set() if FORCE_RELOAD else get_existing_pg_tables(pg, "vocab")
    pg.close()

    con = duckdb.connect(DB_PATH, read_only=True)
    con.execute("INSTALL postgres; LOAD postgres;")

    pg_conn_str = f"dbname={PG_DB} user={PG_USER} password={PG_PASSWORD} host={PG_HOST} port=5432"
    con.execute(f"ATTACH '{pg_conn_str}' AS pg (TYPE POSTGRES, READ_WRITE);")

    # Export Gold OMOP tables -> pg.omop (only if missing)
    gold_tables = con.execute(
        f"SELECT table_name FROM information_schema.tables WHERE table_schema = '{GOLD_SCHEMA}'"
    ).fetchall()
    for (table,) in gold_tables:
        if table.lower() in existing_omop:
            print(f"Already exists: pg.omop.{table} — skipping...")
            continue
        print(f"Exporting {GOLD_SCHEMA}.{table} -> pg.omop.{table}...")
        con.execute(f"DROP TABLE IF EXISTS pg.omop.{table};")
        con.execute(f"CREATE TABLE pg.omop.{table} AS SELECT * FROM {GOLD_SCHEMA}.{table};")

    # Export Athena Vocabulary tables -> pg.vocab (only if missing)
    athena_tables = con.execute(
        f"SELECT table_name FROM information_schema.tables WHERE table_schema = '{ATHENA_SCHEMA}'"
    ).fetchall()

    for (table,) in athena_tables:
        pg_table = table.lower()
        if pg_table in existing_vocab:
            print(f"Already exists: pg.vocab.{pg_table} — skipping...")
            continue
        cols = con.execute(
            f"SELECT column_name, data_type FROM information_schema.columns "
            f"WHERE table_schema = '{ATHENA_SCHEMA}' AND table_name = '{table}'"
        ).fetchall()

        select_parts = []
        for (c, dtype) in cols:
            col_lower = c.lower()
            if col_lower in ("valid_start_date", "valid_end_date") and "INT" in dtype.upper():
                select_parts.append(f"STRPTIME(CAST(\"{c}\" AS VARCHAR), '%Y%m%d')::DATE AS {col_lower}")
            elif col_lower == "box_size" and "CHAR" in dtype.upper():
                select_parts.append(f"TRY_CAST(NULLIF(TRIM(\"{c}\"), '') AS INTEGER) AS {col_lower}")
            else:
                select_parts.append(f'"{c}" AS {col_lower}')

        select_cols = ", ".join(select_parts)
        print(f"Exporting {ATHENA_SCHEMA}.{table} -> pg.vocab.{pg_table}...")
        con.execute(f"DROP TABLE IF EXISTS pg.vocab.{pg_table};")
        con.execute(f"CREATE TABLE pg.vocab.{pg_table} AS SELECT {select_cols} FROM {ATHENA_SCHEMA}.{table};")

    open("/results/export_done.flag", "w").close()
    print("Export complete!")

if __name__ == "__main__":
    export_to_postgres()
