-- 014_hardening_indexes_constraints.sql (P0/P1 hardening; sections appended per sprint)

-- Verified Slack identity links: Slack interactive actions are bound to these, never to a raw email.
CREATE TABLE IF NOT EXISTS slack_user_links (
    id SERIAL PRIMARY KEY,
    user_id INTEGER NOT NULL UNIQUE REFERENCES users(id) ON DELETE CASCADE,
    slack_user_id TEXT NOT NULL UNIQUE,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() AT TIME ZONE 'UTC')
);

-- PostgreSQL-backed login throttling (replaces per-worker in-memory dict)
CREATE TABLE IF NOT EXISTS login_attempts (
    id BIGSERIAL PRIMARY KEY,
    ip TEXT NOT NULL,
    attempted_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() AT TIME ZONE 'UTC')
);
CREATE INDEX IF NOT EXISTS idx_login_attempts_ip_time ON login_attempts (ip, attempted_at DESC);

-- DB-level concurrency guard against double-booking hardware assets
CREATE EXTENSION IF NOT EXISTS btree_gist;
DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'excl_asset_bookings_no_overlap') THEN
        ALTER TABLE asset_bookings
            ADD CONSTRAINT excl_asset_bookings_no_overlap
            EXCLUDE USING gist (
                asset_id WITH =,
                tstzrange(start_at, end_at, '[)') WITH &&
            )
            WHERE (status IN ('confirmed', 'in_use'));
    END IF;
END $$;
