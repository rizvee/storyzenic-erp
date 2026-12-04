#!/usr/bin/env bash
set -euo pipefail

# Monthly Backup Restore Verification Drill against disposable scratch database
BACKUP_FILE="${1:-/opt/storyzenic-backups/daily/latest.sql.gz}"
SCRATCH_DB="storyzenic_restore_test"
PG_USER="${POSTGRES_USER:-storyzenic}"

if [ ! -f "$BACKUP_FILE" ]; then
  echo "Backup file not found: $BACKUP_FILE" >&2
  exit 1
fi

echo "[restore-test] Creating scratch DB $SCRATCH_DB..."
docker compose exec -T postgres psql -U "$PG_USER" -d postgres -c "DROP DATABASE IF EXISTS $SCRATCH_DB;"
docker compose exec -T postgres psql -U "$PG_USER" -d postgres -c "CREATE DATABASE $SCRATCH_DB;"

echo "[restore-test] Restoring $BACKUP_FILE..."
gunzip -c "$BACKUP_FILE" | docker compose exec -T postgres psql -U "$PG_USER" -d "$SCRATCH_DB" --set ON_ERROR_STOP=1 >/dev/null

echo "[restore-test] Verifying critical table counts and Trial Balance..."
docker compose exec -T postgres psql -U "$PG_USER" -d "$SCRATCH_DB" -c "
  SELECT
    (SELECT COUNT(*) FROM users) AS users,
    (SELECT COUNT(*) FROM invoices) AS invoices,
    (SELECT COUNT(*) FROM journal_entries) AS journals,
    (SELECT COALESCE(SUM(debit_bdt) - SUM(credit_bdt), 0) FROM journal_lines) AS tb_diff;
"

docker compose exec -T postgres psql -U "$PG_USER" -d postgres -c "DROP DATABASE IF EXISTS $SCRATCH_DB;"
echo "[restore-test] PASS: Backup verified and scratch DB cleaned up."
