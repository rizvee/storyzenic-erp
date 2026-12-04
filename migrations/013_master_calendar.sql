-- 013_master_calendar.sql
-- Unified Master Studio Calendar, Tokenized ICS Feed, Contract Custom Fields & Calendar/Settings Access Rules

ALTER TABLE custom_field_definitions
    DROP CONSTRAINT IF EXISTS custom_field_definitions_entity_type_check;
ALTER TABLE custom_field_definitions
    ADD CONSTRAINT custom_field_definitions_entity_type_check
    CHECK (entity_type IN ('lead', 'client', 'contract', 'project', 'deliverable', 'asset', 'ticket'));

CREATE TABLE IF NOT EXISTS calendar_events (
    id SERIAL PRIMARY KEY,
    title TEXT NOT NULL,
    category TEXT NOT NULL DEFAULT 'studio_event' CHECK (
        category IN ('client_shoot', 'discovery_call', 'internal_review', 'team_standup', 'payment_milestone', 'personal_reminder', 'studio_event')
    ),
    start_at TIMESTAMPTZ NOT NULL,
    end_at TIMESTAMPTZ NOT NULL,
    all_day BOOLEAN NOT NULL DEFAULT FALSE,
    linked_entity_type TEXT NOT NULL DEFAULT '',
    linked_entity_id INTEGER,
    attendee_ids JSONB NOT NULL DEFAULT '[]'::jsonb,
    color TEXT NOT NULL DEFAULT '#fff33e',
    location_or_link TEXT NOT NULL DEFAULT '',
    notes TEXT NOT NULL DEFAULT '',
    created_by INTEGER REFERENCES users(id) ON DELETE SET NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() AT TIME ZONE 'UTC'),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() AT TIME ZONE 'UTC'),
    CONSTRAINT chk_calendar_range CHECK (end_at >= start_at)
);
CREATE INDEX IF NOT EXISTS idx_calendar_events_window ON calendar_events (start_at, end_at);

CREATE TABLE IF NOT EXISTS calendar_feed_tokens (
    id SERIAL PRIMARY KEY,
    user_id INTEGER NOT NULL UNIQUE REFERENCES users(id) ON DELETE CASCADE,
    token_hash TEXT NOT NULL UNIQUE,
    token_prefix TEXT NOT NULL DEFAULT '',
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() AT TIME ZONE 'UTC')
);

-- Seed access rules for Master Calendar across internal roles (pm, accounts, editor, bd; owner already has full access)
INSERT INTO access_rules (designation_id, module_key, module_title, module_group, route_path, icon_key, sort_order, can_view, can_create, can_edit, can_approve)
SELECT d.id, 'calendar', 'Master Calendar', 'Core', '/calendar', 'calendar', 5,
       TRUE,
       CASE WHEN d.code IN ('pm', 'accounts', 'bd', 'editor') THEN TRUE ELSE FALSE END,
       CASE WHEN d.code IN ('pm', 'accounts', 'bd', 'editor') THEN TRUE ELSE FALSE END,
       CASE WHEN d.code IN ('pm', 'accounts') THEN TRUE ELSE FALSE END
FROM designations d
WHERE d.code IN ('owner', 'pm', 'accounts', 'editor', 'bd')
  AND NOT EXISTS (
      SELECT 1 FROM access_rules ar WHERE ar.designation_id = d.id AND ar.module_key = 'calendar'
  );
