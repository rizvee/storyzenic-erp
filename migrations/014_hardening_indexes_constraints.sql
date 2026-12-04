-- 014_hardening_indexes_constraints.sql (P0/P1 hardening; sections appended per sprint)

-- Verified Slack identity links: Slack interactive actions are bound to these, never to a raw email.
CREATE TABLE IF NOT EXISTS slack_user_links (
    id SERIAL PRIMARY KEY,
    user_id INTEGER NOT NULL UNIQUE REFERENCES users(id) ON DELETE CASCADE,
    slack_user_id TEXT NOT NULL UNIQUE,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() AT TIME ZONE 'UTC')
);
