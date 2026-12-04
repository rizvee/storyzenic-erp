"""Plain SQL migration runner for StoryZenic Digital ERP with advisory lock & SHA-256 checksums."""
from __future__ import annotations

import hashlib
import os
from pathlib import Path
import psycopg
from dotenv import load_dotenv

load_dotenv()

MIGRATIONS_DIR = Path(__file__).resolve().parent / "migrations"
MIGRATION_LOCK_KEY = 789123456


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


def _sha256_text(text: str) -> str:
    return hashlib.sha256(text.replace("\r\n", "\n").encode("utf-8")).hexdigest()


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
            # Serialize concurrent container startups with a transaction-scoped PostgreSQL advisory lock
            cur.execute("SELECT pg_advisory_lock(%s)", (MIGRATION_LOCK_KEY,))
            try:
                cur.execute(
                    """
                    CREATE TABLE IF NOT EXISTS schema_migrations (
                        version TEXT PRIMARY KEY,
                        checksum TEXT NOT NULL DEFAULT '',
                        applied_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() AT TIME ZONE 'UTC')
                    )
                    """
                )
                cur.execute("ALTER TABLE schema_migrations ADD COLUMN IF NOT EXISTS checksum TEXT NOT NULL DEFAULT ''")
                conn.commit()

                cur.execute("SELECT version, checksum FROM schema_migrations")
                already_applied = {row[0]: (row[1] or "") for row in cur.fetchall()}

                migration_files = sorted(MIGRATIONS_DIR.glob("*.sql"))
                for path in migration_files:
                    version = path.name
                    sql = path.read_text(encoding="utf-8").lstrip("\ufeff")
                    digest = _sha256_text(sql)
                    if version in already_applied:
                        stored = already_applied[version]
                        if not stored:
                            cur.execute("UPDATE schema_migrations SET checksum = %s WHERE version = %s", (digest, version))
                            conn.commit()
                        elif stored != digest and os.environ.get("MIGRATE_STRICT_CHECKSUM", "0") == "1":
                            raise RuntimeError(
                                f"Migration checksum mismatch for {version}: expected {stored[:12]}, got {digest[:12]}"
                            )
                        continue
                    cur.execute(sql)
                    cur.execute(
                        "INSERT INTO schema_migrations (version, checksum) VALUES (%s, %s)",
                        (version, digest),
                    )
                    conn.commit()
                    applied_now.append(version)
            finally:
                try:
                    conn.rollback()
                    cur.execute("SELECT pg_advisory_unlock(%s)", (MIGRATION_LOCK_KEY,))
                    conn.commit()
                except Exception:
                    pass

    return applied_now


if __name__ == "__main__":
    applied = run_migrations()
    if applied:
        print(f"[migrate] Applied {len(applied)} migration(s): {', '.join(applied)}")
    else:
        print("[migrate] Schema already up to date.")
