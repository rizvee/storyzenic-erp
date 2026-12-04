-- 005_enterprise_modules.sql
-- StoryZenic Digital ERP: Frappe & Odoo Enterprise Patterns
-- Chatter/Activities, Automation Rules/Runs, E-Sign, Helpdesk, Wiki, Shift Swaps, Vendors & Purchase Orders

CREATE TABLE chatter_messages (
    id BIGSERIAL PRIMARY KEY,
    entity_type TEXT NOT NULL CHECK (entity_type IN ('lead', 'proposal', 'client', 'contract', 'project', 'deliverable', 'invoice', 'vendor', 'support_ticket')),
    entity_id INTEGER NOT NULL,
    author_id INTEGER REFERENCES users(id),
    message_type TEXT NOT NULL DEFAULT 'note' CHECK (message_type IN ('note', 'system', 'mention')),
    body TEXT NOT NULL,
    mentioned_user_ids INTEGER[] NOT NULL DEFAULT '{}',
    created_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() AT TIME ZONE 'UTC')
);
CREATE INDEX idx_chatter_entity ON chatter_messages (entity_type, entity_id, created_at DESC);

CREATE TABLE scheduled_activities (
    id SERIAL PRIMARY KEY,
    entity_type TEXT NOT NULL CHECK (entity_type IN ('lead', 'proposal', 'client', 'contract', 'project', 'deliverable', 'invoice', 'vendor', 'support_ticket')),
    entity_id INTEGER NOT NULL,
    activity_type TEXT NOT NULL CHECK (activity_type IN ('call', 'email', 'meeting', 'follow_up', 'qc_review')),
    summary TEXT NOT NULL,
    note TEXT NOT NULL DEFAULT '',
    due_date DATE NOT NULL DEFAULT CURRENT_DATE,
    assigned_to INTEGER REFERENCES users(id),
    created_by INTEGER REFERENCES users(id),
    status TEXT NOT NULL DEFAULT 'open' CHECK (status IN ('open', 'done', 'cancelled')),
    done_at TIMESTAMPTZ,
    done_by INTEGER REFERENCES users(id),
    created_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() AT TIME ZONE 'UTC')
);
CREATE INDEX idx_activities_entity ON scheduled_activities (entity_type, entity_id, status, due_date);

CREATE TABLE automation_rules (
    id SERIAL PRIMARY KEY,
    name TEXT NOT NULL,
    trigger_event TEXT NOT NULL CHECK (trigger_event IN ('deliverable.stage_changed', 'invoice.overdue', 'lead.created', 'attendance.late')),
    condition_json JSONB NOT NULL DEFAULT '{}'::jsonb,
    action_type TEXT NOT NULL CHECK (action_type IN ('notify_slack', 'notify_discord', 'notify_telegram', 'send_email', 'create_activity', 'webhook_post')),
    action_config_json JSONB NOT NULL DEFAULT '{}'::jsonb,
    is_enabled BOOLEAN NOT NULL DEFAULT TRUE,
    created_by INTEGER REFERENCES users(id),
    created_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() AT TIME ZONE 'UTC')
);

CREATE TABLE automation_runs (
    id BIGSERIAL PRIMARY KEY,
    rule_id INTEGER NOT NULL REFERENCES automation_rules(id) ON DELETE CASCADE,
    trigger_event TEXT NOT NULL,
    idempotency_key TEXT UNIQUE,
    payload_json JSONB NOT NULL DEFAULT '{}'::jsonb,
    status TEXT NOT NULL DEFAULT 'queued' CHECK (status IN ('queued', 'succeeded', 'retrying', 'dead_letter')),
    retry_count INTEGER NOT NULL DEFAULT 0,
    last_error TEXT NOT NULL DEFAULT '',
    next_retry_at TIMESTAMPTZ,
    executed_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() AT TIME ZONE 'UTC')
);
CREATE INDEX idx_automation_runs_status ON automation_runs (status, next_retry_at);

CREATE TABLE esign_requests (
    id SERIAL PRIMARY KEY,
    entity_type TEXT NOT NULL CHECK (entity_type IN ('proposal', 'contract')),
    entity_id INTEGER NOT NULL,
    token TEXT NOT NULL UNIQUE,
    title TEXT NOT NULL,
    recipient_name TEXT NOT NULL DEFAULT '',
    recipient_email TEXT NOT NULL DEFAULT '',
    snapshot_json JSONB NOT NULL DEFAULT '{}'::jsonb,
    status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'signed', 'declined', 'expired')),
    signer_name TEXT NOT NULL DEFAULT '',
    signer_ip TEXT NOT NULL DEFAULT '',
    signer_user_agent TEXT NOT NULL DEFAULT '',
    signature_note TEXT NOT NULL DEFAULT '',
    signed_at TIMESTAMPTZ,
    expires_at TIMESTAMPTZ NOT NULL DEFAULT ((NOW() AT TIME ZONE 'UTC') + INTERVAL '14 days'),
    created_by INTEGER REFERENCES users(id),
    created_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() AT TIME ZONE 'UTC')
);

CREATE TABLE support_tickets (
    id SERIAL PRIMARY KEY,
    ticket_code TEXT NOT NULL UNIQUE,
    client_id INTEGER NOT NULL REFERENCES clients(id) ON DELETE CASCADE,
    deliverable_id INTEGER REFERENCES deliverables(id) ON DELETE SET NULL,
    subject TEXT NOT NULL,
    description TEXT NOT NULL,
    priority TEXT NOT NULL DEFAULT 'normal' CHECK (priority IN ('low', 'normal', 'high', 'urgent')),
    sla_hours INTEGER NOT NULL DEFAULT 24,
    due_at TIMESTAMPTZ,
    status TEXT NOT NULL DEFAULT 'open' CHECK (status IN ('open', 'in_progress', 'waiting_client', 'resolved', 'closed')),
    assigned_to INTEGER REFERENCES users(id),
    created_by INTEGER REFERENCES users(id),
    resolved_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() AT TIME ZONE 'UTC'),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() AT TIME ZONE 'UTC')
);

CREATE TABLE ticket_replies (
    id BIGSERIAL PRIMARY KEY,
    ticket_id INTEGER NOT NULL REFERENCES support_tickets(id) ON DELETE CASCADE,
    author_id INTEGER REFERENCES users(id),
    author_label TEXT NOT NULL DEFAULT '',
    is_internal BOOLEAN NOT NULL DEFAULT FALSE,
    body TEXT NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() AT TIME ZONE 'UTC')
);

CREATE TABLE wiki_pages (
    id SERIAL PRIMARY KEY,
    slug TEXT NOT NULL UNIQUE,
    title TEXT NOT NULL,
    category TEXT NOT NULL DEFAULT 'SOP',
    lang TEXT NOT NULL DEFAULT 'en' CHECK (lang IN ('en', 'bn', 'bilingual')),
    content_md TEXT NOT NULL,
    source_file TEXT NOT NULL DEFAULT '',
    version INTEGER NOT NULL DEFAULT 1,
    updated_by INTEGER REFERENCES users(id),
    created_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() AT TIME ZONE 'UTC'),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() AT TIME ZONE 'UTC')
);

CREATE TABLE shift_swap_requests (
    id SERIAL PRIMARY KEY,
    requester_id INTEGER NOT NULL REFERENCES employees(id) ON DELETE CASCADE,
    target_employee_id INTEGER REFERENCES employees(id) ON DELETE SET NULL,
    swap_date DATE NOT NULL,
    target_shift_id INTEGER REFERENCES shifts(id),
    reason TEXT NOT NULL DEFAULT '',
    status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'approved', 'rejected')),
    creator_user_id INTEGER NOT NULL REFERENCES users(id),
    approver_user_id INTEGER REFERENCES users(id),
    decided_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() AT TIME ZONE 'UTC'),
    CONSTRAINT chk_shift_swap_dual CHECK (approver_user_id IS NULL OR creator_user_id <> approver_user_id)
);

CREATE TABLE vendors (
    id SERIAL PRIMARY KEY,
    vendor_code TEXT NOT NULL UNIQUE,
    name TEXT NOT NULL,
    vendor_type TEXT NOT NULL DEFAULT 'freelancer' CHECK (vendor_type IN ('freelancer', 'hardware', 'software', 'agency', 'other')),
    contact_name TEXT NOT NULL DEFAULT '',
    email TEXT NOT NULL DEFAULT '',
    phone TEXT NOT NULL DEFAULT '',
    payment_method TEXT NOT NULL DEFAULT 'Bank / bKash',
    currency TEXT NOT NULL DEFAULT 'BDT' CHECK (currency IN ('USD', 'EUR', 'GBP', 'BDT')),
    notes TEXT NOT NULL DEFAULT '',
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() AT TIME ZONE 'UTC')
);

CREATE TABLE purchase_orders (
    id SERIAL PRIMARY KEY,
    po_number TEXT NOT NULL UNIQUE,
    vendor_id INTEGER NOT NULL REFERENCES vendors(id),
    project_id INTEGER REFERENCES projects(id),
    description TEXT NOT NULL,
    currency TEXT NOT NULL DEFAULT 'BDT' CHECK (currency IN ('USD', 'EUR', 'GBP', 'BDT')),
    amount NUMERIC(14,2) NOT NULL CHECK (amount >= 0),
    fx_rate_to_bdt NUMERIC(14,4) NOT NULL DEFAULT 1.0000,
    amount_bdt NUMERIC(14,2) NOT NULL DEFAULT 0.00,
    expected_date DATE,
    status TEXT NOT NULL DEFAULT 'draft' CHECK (status IN ('draft', 'approved', 'billed', 'paid', 'voided')),
    expense_id INTEGER REFERENCES expenses(id),
    journal_entry_id INTEGER REFERENCES journal_entries(id),
    created_by INTEGER REFERENCES users(id),
    approved_by INTEGER REFERENCES users(id),
    created_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() AT TIME ZONE 'UTC')
);
