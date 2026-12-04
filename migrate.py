"""Plain SQL migration runner for StoryZenic Digital ERP."""
from __future__ import annotations

import os
from pathlib import Path
import psycopg
from dotenv import load_dotenv

load_dotenv()

MIGRATIONS_DIR = Path(__file__).resolve().parent / "migrations"


def get_database_url() -> str:
    url = os.environ.get("DATABASE_URL")
    if url:
        return url
    user = os.environ.get("POSTGRES_USER", "storyzenic")
    pw = os.environ.get("POSTGRES_PASSWORD", "storyzenic_dev_pass")
    host = os.environ.get("POSTGRES_HOST", "localhost")
    port = os.environ.get("POSTGRES_PORT", "5432")
    db = os.environ.get("POSTGRES_DB", "storyzenic_erp")
    return f"postgresql://{user}:{pw}@{host}:{port}/{db}"


def run_migrations(database_url: str | None = None) -> list[str]:
    import time as _time
    dsn = database_url or get_database_url()
    applied_now: list[str] = []

    for attempt in range(10):
        try:
            conn_ctx = psycopg.connect(dsn, autocommit=False)
            break
        except psycopg.OperationalError:
            if attempt == 9:
                raise
            _time.sleep(1.5)

    with conn_ctx as conn:
        with conn.cursor() as cur:
            cur.execute(
                """
                CREATE TABLE IF NOT EXISTS schema_migrations (
                    version TEXT PRIMARY KEY,
                    applied_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() AT TIME ZONE 'UTC')
                )
                """
            )
            conn.commit()

            cur.execute("SELECT version FROM schema_migrations")
            already_applied = {row[0] for row in cur.fetchall()}

            migration_files = sorted(MIGRATIONS_DIR.glob("*.sql"))
            for path in migration_files:
                version = path.name
                if version in already_applied:
                    continue
                sql = path.read_text(encoding="utf-8")
                cur.execute(sql)
                cur.execute(
                    "INSERT INTO schema_migrations (version) VALUES (%s)",
                    (version,),
                )
                conn.commit()
                applied_now.append(version)

    return applied_now


if __name__ == "__main__":
    applied = run_migrations()
    if applied:
        print(f"Applied migrations: {', '.join(applied)}")
    else:
        print("Database schema already up to date.")
