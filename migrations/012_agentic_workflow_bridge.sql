-- 012_agentic_workflow_bridge.sql
-- Client Style Memory Bank & Webhook Idempotency Log (Frame.io / Slack / AI MCP Bridge)

CREATE TABLE IF NOT EXISTS client_style_memory (
    id SERIAL PRIMARY KEY,
    client_id INTEGER NOT NULL REFERENCES clients(id) ON DELETE CASCADE,
    category TEXT NOT NULL DEFAULT 'editing' CHECK (category IN ('hook', 'pacing', 'fonts', 'color', 'audio', 'brand_do_dont', 'editing')),
    rule_title TEXT NOT NULL,
    content TEXT NOT NULL,
    source TEXT NOT NULL DEFAULT 'manual',
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    created_by INTEGER REFERENCES users(id) ON DELETE SET NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() AT TIME ZONE 'UTC'),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() AT TIME ZONE 'UTC')
);
CREATE INDEX IF NOT EXISTS idx_style_memory_client ON client_style_memory (client_id, is_active, category);

CREATE TABLE IF NOT EXISTS webhook_idempotency_events (
    id BIGSERIAL PRIMARY KEY,
    provider TEXT NOT NULL,
    idempotency_key TEXT NOT NULL,
    event_type TEXT NOT NULL,
    payload_json JSONB NOT NULL DEFAULT '{}'::jsonb,
    status TEXT NOT NULL DEFAULT 'processed',
    created_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() AT TIME ZONE 'UTC'),
    UNIQUE (provider, idempotency_key)
);
