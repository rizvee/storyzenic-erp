#!/usr/bin/env bash
set -euo pipefail

# Nightly compressed PostgreSQL backup with 14-day daily & 8-week weekly retention
BACKUP_ROOT="${BACKUP_ROOT:-/opt/storyzenic-backups}"
DAILY_DIR="$BACKUP_ROOT/daily"
WEEKLY_DIR="$BACKUP_ROOT/weekly"
COMPOSE_DIR="${COMPOSE_DIR:-/opt/storyzenic-erp}"
STAMP="$(date -u +%Y%m%dT%H%M%SZ)"
OUT_FILE="$DAILY_DIR/storyzenic_${STAMP}.sql.gz"

mkdir -p "$DAILY_DIR" "$WEEKLY_DIR"

cd "$COMPOSE_DIR"
docker compose exec -T postgres pg_dump -U "${POSTGRES_USER:-storyzenic}" -d "${POSTGRES_DB:-storyzenic_erp}" --no-owner --no-acl | gzip -9 > "$OUT_FILE"
ln -sfn "$OUT_FILE" "$DAILY_DIR/latest.sql.gz"

# Retain 14 days of daily dumps
find "$DAILY_DIR" -name 'storyzenic_*.sql.gz' -mtime +14 -delete

# Every Sunday, copy to weekly archive (keep 56 days / 8 weeks)
if [ "$(date -u +%u)" -eq 7 ]; then
  cp "$OUT_FILE" "$WEEKLY_DIR/storyzenic_weekly_${STAMP}.sql.gz"
  find "$WEEKLY_DIR" -name 'storyzenic_weekly_*.sql.gz' -mtime +56 -delete
fi

# Optional offsite sync via rclone (uncomment once remote configured)
# rclone copy "$WEEKLY_DIR" offsite:storyzenic-erp-backups/weekly/

echo "[backup] Completed: $OUT_FILE"
