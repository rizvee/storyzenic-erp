-- 008_dynamic_settings.sql
-- Zero-Hardcode Module Settings, Custom Fields & Customizable User Command Center Layouts

CREATE TABLE module_settings (
    id SERIAL PRIMARY KEY,
    module_key TEXT NOT NULL,
    setting_key TEXT NOT NULL,
    value_json JSONB NOT NULL DEFAULT '{}'::jsonb,
    description TEXT NOT NULL DEFAULT '',
    updated_by INTEGER REFERENCES users(id),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() AT TIME ZONE 'UTC'),
    UNIQUE (module_key, setting_key)
);
CREATE INDEX idx_module_settings_mod ON module_settings (module_key);

CREATE TABLE custom_field_definitions (
    id SERIAL PRIMARY KEY,
    entity_type TEXT NOT NULL CHECK (entity_type IN ('lead', 'client', 'project', 'deliverable', 'asset', 'ticket')),
    field_key TEXT NOT NULL,
    label TEXT NOT NULL,
    field_type TEXT NOT NULL DEFAULT 'text' CHECK (field_type IN ('text', 'number', 'select', 'date', 'boolean', 'url')),
    options_json JSONB NOT NULL DEFAULT '[]'::jsonb,
    is_required BOOLEAN NOT NULL DEFAULT FALSE,
    sort_order INTEGER NOT NULL DEFAULT 100,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() AT TIME ZONE 'UTC'),
    UNIQUE (entity_type, field_key)
);

CREATE TABLE custom_field_values (
    id BIGSERIAL PRIMARY KEY,
    entity_type TEXT NOT NULL,
    entity_id INTEGER NOT NULL,
    field_key TEXT NOT NULL,
    value_text TEXT NOT NULL DEFAULT '',
    updated_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() AT TIME ZONE 'UTC'),
    UNIQUE (entity_type, entity_id, field_key)
);

CREATE TABLE user_dashboard_layouts (
    user_id INTEGER PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
    widgets_json JSONB NOT NULL DEFAULT '[]'::jsonb,
    pinned_routes_json JSONB NOT NULL DEFAULT '[]'::jsonb,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() AT TIME ZONE 'UTC')
);
