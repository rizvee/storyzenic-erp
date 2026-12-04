-- 002_attendance_and_crm_clients.sql
-- StoryZenic Digital ERP: Attendance (ZKTeco K40), CRM Leads/Proposals/Commissions, Clients & Contracts

CREATE TABLE devices (
    id SERIAL PRIMARY KEY,
    name TEXT NOT NULL UNIQUE,
    ip_address TEXT NOT NULL,
    port INTEGER NOT NULL DEFAULT 4370,
    comm_key INTEGER NOT NULL DEFAULT 0,
    timezone TEXT NOT NULL DEFAULT 'Asia/Dhaka',
    transport TEXT NOT NULL DEFAULT 'tcp' CHECK (transport IN ('tcp', 'udp')),
    api_token_hash TEXT NOT NULL,
    last_sync_at TIMESTAMPTZ,
    last_record_count INTEGER NOT NULL DEFAULT 0,
    device_capacity INTEGER NOT NULL DEFAULT 100000,
    clock_drift_seconds INTEGER NOT NULL DEFAULT 0,
    status TEXT NOT NULL DEFAULT 'online' CHECK (status IN ('online', 'stale', 'offline', 'warning')),
    created_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() AT TIME ZONE 'UTC')
);

CREATE TABLE raw_punches (
    id BIGSERIAL PRIMARY KEY,
    device_id INTEGER REFERENCES devices(id),
    device_user_id TEXT NOT NULL,
    punch_time_utc TIMESTAMPTZ NOT NULL,
    punch_time_local TIMESTAMP NOT NULL,
    raw_status INTEGER NOT NULL DEFAULT 0,
    source TEXT NOT NULL DEFAULT 'zk_k40' CHECK (source IN ('zk_k40', 'mock', 'manual', 'remote')),
    ingested_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() AT TIME ZONE 'UTC'),
    UNIQUE (device_id, device_user_id, punch_time_utc)
);
CREATE INDEX idx_raw_punches_user_time ON raw_punches (device_user_id, punch_time_utc);

CREATE TABLE attendance_days (
    id BIGSERIAL PRIMARY KEY,
    employee_id INTEGER NOT NULL REFERENCES employees(id) ON DELETE CASCADE,
    work_date DATE NOT NULL,
    shift_id INTEGER REFERENCES shifts(id),
    first_in_utc TIMESTAMPTZ,
    last_out_utc TIMESTAMPTZ,
    worked_minutes INTEGER NOT NULL DEFAULT 0,
    ot_minutes INTEGER NOT NULL DEFAULT 0,
    late_minutes INTEGER NOT NULL DEFAULT 0,
    status TEXT NOT NULL CHECK (status IN ('present', 'late', 'half_day', 'absent', 'on_leave', 'holiday', 'weekend', 'remote_pending')),
    source TEXT NOT NULL DEFAULT 'device',
    locked_by_payroll BOOLEAN NOT NULL DEFAULT FALSE,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() AT TIME ZONE 'UTC'),
    UNIQUE (employee_id, work_date)
);

CREATE TABLE punch_corrections (
    id SERIAL PRIMARY KEY,
    employee_id INTEGER NOT NULL REFERENCES employees(id) ON DELETE CASCADE,
    work_date DATE NOT NULL,
    requested_in_utc TIMESTAMPTZ,
    requested_out_utc TIMESTAMPTZ,
    reason TEXT NOT NULL,
    correction_type TEXT NOT NULL DEFAULT 'missing_punch' CHECK (correction_type IN ('missing_punch', 'remote_checkin', 'time_fix')),
    status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'approved', 'rejected')),
    creator_id INTEGER NOT NULL REFERENCES users(id),
    approver_id INTEGER REFERENCES users(id),
    created_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() AT TIME ZONE 'UTC'),
    decided_at TIMESTAMPTZ,
    CONSTRAINT chk_punch_corr_dual CHECK (approver_id IS NULL OR creator_id <> approver_id)
);

CREATE TABLE clients (
    id SERIAL PRIMARY KEY,
    company_name TEXT NOT NULL,
    primary_contact_name TEXT NOT NULL DEFAULT '',
    primary_email TEXT NOT NULL DEFAULT '',
    primary_phone TEXT NOT NULL DEFAULT '',
    billing_currency TEXT NOT NULL DEFAULT 'USD' CHECK (billing_currency IN ('USD', 'EUR', 'GBP', 'BDT')),
    payment_terms_days INTEGER NOT NULL DEFAULT 7,
    hide_editor_names BOOLEAN NOT NULL DEFAULT TRUE,
    status TEXT NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'paused', 'churned')),
    created_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() AT TIME ZONE 'UTC'),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() AT TIME ZONE 'UTC')
);

ALTER TABLE users
    ADD CONSTRAINT fk_users_client FOREIGN KEY (client_id) REFERENCES clients(id) ON DELETE SET NULL;

CREATE TABLE contacts (
    id SERIAL PRIMARY KEY,
    client_id INTEGER NOT NULL REFERENCES clients(id) ON DELETE CASCADE,
    full_name TEXT NOT NULL,
    role_title TEXT NOT NULL DEFAULT '',
    email TEXT NOT NULL DEFAULT '',
    phone TEXT NOT NULL DEFAULT '',
    is_primary BOOLEAN NOT NULL DEFAULT FALSE
);

CREATE TABLE channels (
    id SERIAL PRIMARY KEY,
    client_id INTEGER NOT NULL REFERENCES clients(id) ON DELETE CASCADE,
    channel_name TEXT NOT NULL,
    platform TEXT NOT NULL DEFAULT 'YouTube',
    channel_url TEXT NOT NULL DEFAULT '',
    subscriber_count INTEGER NOT NULL DEFAULT 0
);

CREATE TABLE contracts (
    id SERIAL PRIMARY KEY,
    client_id INTEGER NOT NULL REFERENCES clients(id) ON DELETE CASCADE,
    contract_code TEXT NOT NULL UNIQUE,
    title TEXT NOT NULL,
    current_version INTEGER NOT NULL DEFAULT 1,
    status TEXT NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'paused', 'ended')),
    created_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() AT TIME ZONE 'UTC')
);

CREATE TABLE contract_versions (
    id SERIAL PRIMARY KEY,
    contract_id INTEGER NOT NULL REFERENCES contracts(id) ON DELETE CASCADE,
    version_number INTEGER NOT NULL,
    billing_type TEXT NOT NULL CHECK (billing_type IN ('retainer', 'package')),
    monthly_fee NUMERIC(14,2) NOT NULL DEFAULT 0.00,
    currency TEXT NOT NULL DEFAULT 'USD' CHECK (currency IN ('USD', 'EUR', 'GBP', 'BDT')),
    monthly_deliverables INTEGER NOT NULL DEFAULT 4,
    included_revisions INTEGER NOT NULL DEFAULT 2,
    extra_revision_fee NUMERIC(14,2) NOT NULL DEFAULT 150.00,
    sla_turnaround_hours INTEGER NOT NULL DEFAULT 48,
    rollover_rule TEXT NOT NULL DEFAULT 'none' CHECK (rollover_rule IN ('none', 'cap_2', 'full')),
    retainer_credits_remaining INTEGER NOT NULL DEFAULT 4,
    start_date DATE NOT NULL DEFAULT CURRENT_DATE,
    end_date DATE,
    terms_notes TEXT NOT NULL DEFAULT '',
    created_by INTEGER REFERENCES users(id),
    created_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() AT TIME ZONE 'UTC'),
    UNIQUE (contract_id, version_number)
);

CREATE TABLE packages (
    id SERIAL PRIMARY KEY,
    code TEXT NOT NULL UNIQUE,
    name TEXT NOT NULL,
    deliverable_type TEXT NOT NULL,
    estimated_hours NUMERIC(6,2) NOT NULL DEFAULT 12.00,
    default_price NUMERIC(14,2) NOT NULL DEFAULT 0.00,
    currency TEXT NOT NULL DEFAULT 'USD',
    description TEXT NOT NULL DEFAULT '',
    is_active BOOLEAN NOT NULL DEFAULT TRUE
);

CREATE TABLE leads (
    id SERIAL PRIMARY KEY,
    lead_name TEXT NOT NULL,
    brand_name TEXT NOT NULL DEFAULT '',
    contact_email TEXT NOT NULL DEFAULT '',
    contact_phone TEXT NOT NULL DEFAULT '',
    creator_channel_url TEXT NOT NULL DEFAULT '',
    source TEXT NOT NULL DEFAULT 'manual',
    service_interest TEXT NOT NULL DEFAULT '',
    estimated_budget NUMERIC(14,2) NOT NULL DEFAULT 0.00,
    currency TEXT NOT NULL DEFAULT 'USD' CHECK (currency IN ('USD', 'EUR', 'GBP', 'BDT')),
    stage TEXT NOT NULL DEFAULT 'new' CHECK (stage IN ('new', 'discovery', 'proposal', 'negotiation', 'deposit_paid', 'won', 'lost')),
    lost_reason TEXT NOT NULL DEFAULT '',
    owner_id INTEGER REFERENCES users(id),
    next_action TEXT NOT NULL DEFAULT '',
    next_action_due DATE,
    idempotency_key TEXT UNIQUE,
    notes TEXT NOT NULL DEFAULT '',
    converted_client_id INTEGER REFERENCES clients(id),
    created_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() AT TIME ZONE 'UTC'),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() AT TIME ZONE 'UTC')
);

CREATE TABLE proposals (
    id SERIAL PRIMARY KEY,
    lead_id INTEGER NOT NULL REFERENCES leads(id) ON DELETE CASCADE,
    title TEXT NOT NULL,
    currency TEXT NOT NULL DEFAULT 'USD' CHECK (currency IN ('USD', 'EUR', 'GBP', 'BDT')),
    subtotal NUMERIC(14,2) NOT NULL DEFAULT 0.00,
    discount NUMERIC(14,2) NOT NULL DEFAULT 0.00,
    total_amount NUMERIC(14,2) NOT NULL DEFAULT 0.00,
    billing_type TEXT NOT NULL DEFAULT 'retainer' CHECK (billing_type IN ('retainer', 'package')),
    monthly_deliverables INTEGER NOT NULL DEFAULT 4,
    included_revisions INTEGER NOT NULL DEFAULT 2,
    extra_revision_fee NUMERIC(14,2) NOT NULL DEFAULT 150.00,
    sla_turnaround_hours INTEGER NOT NULL DEFAULT 48,
    deposit_percent NUMERIC(5,2) NOT NULL DEFAULT 50.00,
    line_items_json JSONB NOT NULL DEFAULT '[]'::jsonb,
    status TEXT NOT NULL DEFAULT 'draft' CHECK (status IN ('draft', 'sent', 'accepted', 'converted', 'declined')),
    created_by INTEGER REFERENCES users(id),
    created_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() AT TIME ZONE 'UTC')
);

CREATE TABLE commission_rules (
    id SERIAL PRIMARY KEY,
    bd_user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    rate_percent NUMERIC(5,2) NOT NULL DEFAULT 10.00,
    trigger_on TEXT NOT NULL DEFAULT 'deposit_paid' CHECK (trigger_on IN ('deposit_paid', 'full_paid')),
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() AT TIME ZONE 'UTC')
);

CREATE TABLE commissions (
    id SERIAL PRIMARY KEY,
    lead_id INTEGER REFERENCES leads(id),
    proposal_id INTEGER REFERENCES proposals(id),
    invoice_id INTEGER,
    bd_user_id INTEGER NOT NULL REFERENCES users(id),
    base_amount NUMERIC(14,2) NOT NULL DEFAULT 0.00,
    currency TEXT NOT NULL DEFAULT 'USD',
    rate_percent NUMERIC(5,2) NOT NULL DEFAULT 10.00,
    commission_amount NUMERIC(14,2) NOT NULL DEFAULT 0.00,
    status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'earned', 'paid')),
    created_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() AT TIME ZONE 'UTC'),
    earned_at TIMESTAMPTZ
);
