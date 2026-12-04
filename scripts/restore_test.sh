#!/usr/bin/env bash
set -euo pipefail

# StoryZenic Digital ERP — Automated Backup Restore & Ledger Integrity Verification Drill
COMPOSE_DIR="${COMPOSE_DIR:-$(cd "$(dirname "$0")/.." && pwd)}"
if [ -f "$COMPOSE_DIR/.env" ]; then
  while IFS='=' read -r _k _v; do
    _k="${_k%%#*}"
    _k="$(printf '%s' "$_k" | tr -d '\r' | xargs)"
    [ -z "$_k" ] && continue
    _v="$(printf '%s' "$_v" | tr -d '\r')"
    export "$_k=$_v"
  done < "$COMPOSE_DIR/.env"
fi

BACKUP_ROOT="${BACKUP_ROOT:-$COMPOSE_DIR/backups}"
BACKUP_FILE="${1:-$BACKUP_ROOT/daily/latest.sql.gz}"
SCRATCH_DB="storyzenic_restore_test"
PG_USER="${POSTGRES_USER:-storyzenic}"
COMPOSE_FILE="${COMPOSE_FILE:-}"
COMPOSE_CMD="docker compose"
if [ -n "$COMPOSE_FILE" ]; then
  COMPOSE_CMD="docker compose -f $COMPOSE_FILE"
fi

if [ ! -f "$BACKUP_FILE" ]; then
  echo "[restore-test] ERROR: Backup file not found: $BACKUP_FILE" >&2
  exit 1
fi

cd "$COMPOSE_DIR"
TMP_DEC=""
cleanup() {
  [ -n "$TMP_DEC" ] && rm -f "$TMP_DEC" || true
  $COMPOSE_CMD exec -T postgres psql -U "$PG_USER" -d postgres -c "DROP DATABASE IF EXISTS $SCRATCH_DB;" >/dev/null 2>&1 || true
}
trap cleanup EXIT

RESTORE_SRC="$BACKUP_FILE"
if [[ "$BACKUP_FILE" == *.age ]]; then
  TMP_DEC="$(mktemp /tmp/sz_restore_XXXXXX.sql.gz)"
  age -d -i "${BACKUP_AGE_IDENTITY:?BACKUP_AGE_IDENTITY required to decrypt .age backup}" -o "$TMP_DEC" "$BACKUP_FILE"
  RESTORE_SRC="$TMP_DEC"
elif [[ "$BACKUP_FILE" == *.gpg ]]; then
  TMP_DEC="$(mktemp /tmp/sz_restore_XXXXXX.sql.gz)"
  printf '%s' "${BACKUP_GPG_PASSPHRASE:?BACKUP_GPG_PASSPHRASE required to decrypt .gpg backup}" | gpg --batch --yes --decrypt --passphrase-fd 0 -o "$TMP_DEC" "$BACKUP_FILE"
  RESTORE_SRC="$TMP_DEC"
fi

gzip -t "$RESTORE_SRC"

echo "[restore-test] Creating scratch DB $SCRATCH_DB..."
$COMPOSE_CMD exec -T postgres psql -U "$PG_USER" -d postgres -c "DROP DATABASE IF EXISTS $SCRATCH_DB;" >/dev/null
$COMPOSE_CMD exec -T postgres psql -U "$PG_USER" -d postgres -c "CREATE DATABASE $SCRATCH_DB;" >/dev/null

echo "[restore-test] Restoring $BACKUP_FILE..."
gunzip -c "$RESTORE_SRC" | $COMPOSE_CMD exec -T postgres psql -U "$PG_USER" -d "$SCRATCH_DB" --set ON_ERROR_STOP=1 >/dev/null

echo "[restore-test] Running strict integrity assertions..."
RESULT="$($COMPOSE_CMD exec -T postgres psql -U "$PG_USER" -d "$SCRATCH_DB" -t -A -F'|' -c "
  SELECT
    (SELECT COUNT(*) FROM users),
    (SELECT COUNT(*) FROM invoices),
    (SELECT COUNT(*) FROM journal_entries),
    (SELECT COUNT(*) FROM raw_punches),
    (SELECT COALESCE(SUM(debit_bdt) - SUM(credit_bdt), 0.00) FROM journal_lines);
")"

IFS='|' read -r USERS INVOICES JOURNALS PUNCHES TB_DIFF <<< "$RESULT"
echo "[restore-test] Counts: users=$USERS invoices=$INVOICES journals=$JOURNALS raw_punches=$PUNCHES tb_diff=$TB_DIFF"

if [ "${USERS:-0}" -le 0 ]; then
  echo "[restore-test] FAIL: users count is 0" >&2
  exit 1
fi
if [ -z "${PUNCHES:-}" ]; then
  echo "[restore-test] FAIL: raw_punches table missing or unreadable" >&2
  exit 1
fi
if ! awk -v d="${TB_DIFF:-1}" 'BEGIN { exit (d == 0 ? 0 : 1) }'; then
  echo "[restore-test] FAIL: Trial Balance out of balance (tb_diff=$TB_DIFF)" >&2
  exit 1
fi

echo "[restore-test] PASS: Backup verified (users=$USERS, tb_diff=$TB_DIFF) and scratch DB cleaned up."
