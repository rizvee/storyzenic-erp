-- 009_website_canvas_and_oauth.sql
-- Live Visual Website Canvas, Animation Studio, Revisions & Live OAuth2 Gateway State

ALTER TABLE website_settings
    ADD COLUMN IF NOT EXISTS sections_json JSONB NOT NULL DEFAULT '[]'::jsonb,
    ADD COLUMN IF NOT EXISTS style_json JSONB NOT NULL DEFAULT '{}'::jsonb,
    ADD COLUMN IF NOT EXISTS animation_json JSONB NOT NULL DEFAULT '{}'::jsonb,
    ADD COLUMN IF NOT EXISTS draft_state_json JSONB NOT NULL DEFAULT '{}'::jsonb;

CREATE TABLE website_revisions (
    id SERIAL PRIMARY KEY,
    version_number INTEGER NOT NULL,
    note TEXT NOT NULL DEFAULT '',
    snapshot_json JSONB NOT NULL,
    status TEXT NOT NULL DEFAULT 'published' CHECK (status IN ('draft', 'published', 'rolled_back')),
    created_by INTEGER REFERENCES users(id),
    created_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() AT TIME ZONE 'UTC')
);

ALTER TABLE integration_connections
    ADD COLUMN IF NOT EXISTS auth_mode TEXT NOT NULL DEFAULT 'manual',
    ADD COLUMN IF NOT EXISTS token_expires_at TIMESTAMPTZ,
    ADD COLUMN IF NOT EXISTS oauth_scope TEXT NOT NULL DEFAULT '',
    ADD COLUMN IF NOT EXISTS connected_account_label TEXT NOT NULL DEFAULT '';

CREATE TABLE oauth_states (
    state TEXT PRIMARY KEY,
    provider TEXT NOT NULL,
    user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    code_verifier TEXT NOT NULL DEFAULT '',
    redirect_after TEXT NOT NULL DEFAULT '/integrations',
    created_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() AT TIME ZONE 'UTC'),
    expires_at TIMESTAMPTZ NOT NULL DEFAULT ((NOW() AT TIME ZONE 'UTC') + INTERVAL '15 minutes')
);
