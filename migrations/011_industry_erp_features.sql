-- 011_industry_erp_features.sql
-- RecReview Dual-Deadline SLA Pause, Scoro Sold-vs-Consumed Burn, farmerswife Hardware Booking, Kitsu Timecode Review

ALTER TABLE projects
    ADD COLUMN IF NOT EXISTS sold_hours NUMERIC(8,2) NOT NULL DEFAULT 40.00;

ALTER TABLE deliverables
    ADD COLUMN IF NOT EXISTS sla_paused_at TIMESTAMPTZ,
    ADD COLUMN IF NOT EXISTS sla_paused_seconds INTEGER NOT NULL DEFAULT 0,
    ADD COLUMN IF NOT EXISTS logged_hours NUMERIC(8,2) NOT NULL DEFAULT 0.00,
    ADD COLUMN IF NOT EXISTS is_billable BOOLEAN NOT NULL DEFAULT TRUE,
    ADD COLUMN IF NOT EXISTS deliverable_code TEXT;

CREATE INDEX IF NOT EXISTS idx_deliverables_sla_pause ON deliverables (stage, sla_paused_at);

CREATE TABLE IF NOT EXISTS asset_bookings (
    id SERIAL PRIMARY KEY,
    asset_id INTEGER NOT NULL REFERENCES hardware_assets(id) ON DELETE CASCADE,
    employee_id INTEGER NOT NULL REFERENCES employees(id) ON DELETE CASCADE,
    deliverable_id INTEGER REFERENCES deliverables(id) ON DELETE SET NULL,
    project_title TEXT NOT NULL DEFAULT '',
    start_at TIMESTAMPTZ NOT NULL,
    end_at TIMESTAMPTZ NOT NULL,
    status TEXT NOT NULL DEFAULT 'confirmed' CHECK (status IN ('confirmed', 'in_use', 'completed', 'cancelled')),
    notes TEXT NOT NULL DEFAULT '',
    booked_by INTEGER REFERENCES users(id),
    created_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() AT TIME ZONE 'UTC'),
    CONSTRAINT chk_booking_range CHECK (end_at > start_at)
);
CREATE INDEX IF NOT EXISTS idx_asset_bookings_window ON asset_bookings (asset_id, start_at, end_at) WHERE status IN ('confirmed', 'in_use');

CREATE TABLE IF NOT EXISTS review_comments (
    id SERIAL PRIMARY KEY,
    deliverable_id INTEGER NOT NULL REFERENCES deliverables(id) ON DELETE CASCADE,
    asset_link_id INTEGER REFERENCES asset_links(id) ON DELETE SET NULL,
    timecode_sec NUMERIC(10,2) NOT NULL DEFAULT 0.00,
    timecode_label TEXT NOT NULL DEFAULT '00:00',
    author_type TEXT NOT NULL DEFAULT 'internal' CHECK (author_type IN ('internal', 'client', 'frameio')),
    author_id INTEGER REFERENCES users(id) ON DELETE SET NULL,
    author_name TEXT NOT NULL DEFAULT 'Studio Team',
    body TEXT NOT NULL,
    category TEXT NOT NULL DEFAULT 'cut' CHECK (category IN ('cut', 'color', 'sound', 'vfx', 'caption', 'general')),
    resolved BOOLEAN NOT NULL DEFAULT FALSE,
    resolved_by INTEGER REFERENCES users(id) ON DELETE SET NULL,
    resolved_at TIMESTAMPTZ,
    external_id TEXT NOT NULL DEFAULT '',
    created_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() AT TIME ZONE 'UTC')
);
CREATE INDEX IF NOT EXISTS idx_review_comments_deliv ON review_comments (deliverable_id, resolved, timecode_sec);
