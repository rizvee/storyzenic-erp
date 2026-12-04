-- 003_production_and_finance.sql
-- StoryZenic Digital ERP: Production Pipeline, Links-Only Assets, Double-Entry Accounting, Multi-Currency Invoices & Subscriptions

CREATE TABLE projects (
    id SERIAL PRIMARY KEY,
    client_id INTEGER NOT NULL REFERENCES clients(id) ON DELETE CASCADE,
    contract_id INTEGER REFERENCES contracts(id),
    title TEXT NOT NULL,
    project_type TEXT NOT NULL DEFAULT 'YouTube Long-Form',
    status TEXT NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'completed', 'on_hold', 'cancelled')),
    budget_amount NUMERIC(14,2) NOT NULL DEFAULT 0.00,
    currency TEXT NOT NULL DEFAULT 'USD' CHECK (currency IN ('USD', 'EUR', 'GBP', 'BDT')),
    payout_ceiling_percent NUMERIC(5,2) NOT NULL DEFAULT 35.00,
    pm_id INTEGER REFERENCES users(id),
    drive_folder_url TEXT NOT NULL DEFAULT '',
    created_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() AT TIME ZONE 'UTC'),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() AT TIME ZONE 'UTC')
);

CREATE TABLE deliverables (
    id SERIAL PRIMARY KEY,
    project_id INTEGER NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
    client_id INTEGER NOT NULL REFERENCES clients(id) ON DELETE CASCADE,
    title TEXT NOT NULL,
    deliverable_type TEXT NOT NULL DEFAULT 'YouTube Video',
    stage TEXT NOT NULL DEFAULT 'footage_received' CHECK (
        stage IN ('footage_received', 'rough_cut', 'sound_color', 'internal_qc', 'client_review', 'revisions', 'final_delivery')
    ),
    assigned_editor_id INTEGER REFERENCES employees(id),
    estimated_hours NUMERIC(6,2) NOT NULL DEFAULT 12.00,
    finished_minutes NUMERIC(6,2) NOT NULL DEFAULT 15.00,
    sla_hours INTEGER NOT NULL DEFAULT 48,
    footage_received_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() AT TIME ZONE 'UTC'),
    due_at TIMESTAMPTZ NOT NULL,
    sla_status TEXT NOT NULL DEFAULT 'on_track' CHECK (sla_status IN ('on_track', 'at_risk', 'overdue', 'delivered')),
    revision_count INTEGER NOT NULL DEFAULT 0,
    included_revisions_snapshot INTEGER NOT NULL DEFAULT 2,
    extra_revision_overage_flagged BOOLEAN NOT NULL DEFAULT FALSE,
    extra_revision_approved BOOLEAN NOT NULL DEFAULT FALSE,
    extra_revision_fee_applied NUMERIC(14,2) NOT NULL DEFAULT 0.00,
    client_approved_at TIMESTAMPTZ,
    delivered_at TIMESTAMPTZ,
    brief_notes TEXT NOT NULL DEFAULT '',
    created_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() AT TIME ZONE 'UTC'),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() AT TIME ZONE 'UTC')
);
CREATE INDEX idx_deliverables_stage ON deliverables (stage, sla_status);

CREATE TABLE deliverable_stages (
    id BIGSERIAL PRIMARY KEY,
    deliverable_id INTEGER NOT NULL REFERENCES deliverables(id) ON DELETE CASCADE,
    from_stage TEXT,
    to_stage TEXT NOT NULL,
    changed_by INTEGER REFERENCES users(id),
    note TEXT NOT NULL DEFAULT '',
    created_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() AT TIME ZONE 'UTC')
);

CREATE TABLE revisions (
    id SERIAL PRIMARY KEY,
    deliverable_id INTEGER NOT NULL REFERENCES deliverables(id) ON DELETE CASCADE,
    round_number INTEGER NOT NULL,
    requested_by_type TEXT NOT NULL DEFAULT 'client' CHECK (requested_by_type IN ('internal', 'client')),
    requested_by_id INTEGER REFERENCES users(id),
    notes TEXT NOT NULL DEFAULT '',
    is_overage BOOLEAN NOT NULL DEFAULT FALSE,
    overage_fee NUMERIC(14,2) NOT NULL DEFAULT 0.00,
    pm_approved BOOLEAN NOT NULL DEFAULT FALSE,
    pm_approver_id INTEGER REFERENCES users(id),
    created_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() AT TIME ZONE 'UTC')
);

CREATE TABLE asset_links (
    id SERIAL PRIMARY KEY,
    deliverable_id INTEGER NOT NULL REFERENCES deliverables(id) ON DELETE CASCADE,
    link_kind TEXT NOT NULL CHECK (link_kind IN ('raw_footage', 'working_project', 'review_v', 'final_delivery')),
    version_label TEXT NOT NULL DEFAULT 'v1',
    url TEXT NOT NULL,
    access_note TEXT NOT NULL DEFAULT '',
    added_by INTEGER REFERENCES users(id),
    created_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() AT TIME ZONE 'UTC')
);

CREATE TABLE assignments (
    id SERIAL PRIMARY KEY,
    deliverable_id INTEGER NOT NULL REFERENCES deliverables(id) ON DELETE CASCADE,
    employee_id INTEGER NOT NULL REFERENCES employees(id) ON DELETE CASCADE,
    week_start DATE NOT NULL,
    allocated_hours NUMERIC(6,2) NOT NULL DEFAULT 0.00,
    status TEXT NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'completed', 'reassigned')),
    assigned_by INTEGER REFERENCES users(id),
    created_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() AT TIME ZONE 'UTC')
);

-- Finance & Double-Entry Accounting
CREATE TABLE accounts (
    id SERIAL PRIMARY KEY,
    code TEXT NOT NULL UNIQUE,
    name TEXT NOT NULL,
    account_type TEXT NOT NULL CHECK (account_type IN ('ASSET', 'LIABILITY', 'INCOME', 'EXPENSE', 'EQUITY')),
    currency TEXT NOT NULL DEFAULT 'BDT',
    is_system BOOLEAN NOT NULL DEFAULT TRUE,
    description TEXT NOT NULL DEFAULT '',
    is_active BOOLEAN NOT NULL DEFAULT TRUE
);

CREATE TABLE fx_rates (
    id SERIAL PRIMARY KEY,
    currency TEXT NOT NULL CHECK (currency IN ('USD', 'EUR', 'GBP', 'BDT')),
    rate_to_bdt NUMERIC(14,4) NOT NULL CHECK (rate_to_bdt > 0),
    effective_date DATE NOT NULL DEFAULT CURRENT_DATE,
    source TEXT NOT NULL DEFAULT 'manual',
    created_by INTEGER REFERENCES users(id),
    created_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() AT TIME ZONE 'UTC'),
    UNIQUE (currency, effective_date)
);

CREATE TABLE journal_entries (
    id SERIAL PRIMARY KEY,
    entry_number TEXT NOT NULL UNIQUE,
    entry_date DATE NOT NULL DEFAULT CURRENT_DATE,
    reference_type TEXT NOT NULL,
    reference_id INTEGER,
    description TEXT NOT NULL,
    status TEXT NOT NULL DEFAULT 'posted' CHECK (status IN ('posted', 'voided')),
    reversed_entry_id INTEGER REFERENCES journal_entries(id),
    created_by INTEGER REFERENCES users(id),
    created_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() AT TIME ZONE 'UTC')
);

CREATE TABLE journal_lines (
    id BIGSERIAL PRIMARY KEY,
    journal_entry_id INTEGER NOT NULL REFERENCES journal_entries(id) ON DELETE CASCADE,
    account_id INTEGER NOT NULL REFERENCES accounts(id),
    debit_bdt NUMERIC(14,2) NOT NULL DEFAULT 0.00 CHECK (debit_bdt >= 0),
    credit_bdt NUMERIC(14,2) NOT NULL DEFAULT 0.00 CHECK (credit_bdt >= 0),
    currency TEXT NOT NULL DEFAULT 'BDT',
    amount_fx NUMERIC(14,2) NOT NULL DEFAULT 0.00,
    fx_rate NUMERIC(14,4) NOT NULL DEFAULT 1.0000,
    memo TEXT NOT NULL DEFAULT '',
    CHECK (NOT (debit_bdt > 0 AND credit_bdt > 0)),
    CHECK (debit_bdt > 0 OR credit_bdt > 0)
);
CREATE INDEX idx_journal_lines_account ON journal_lines (account_id, journal_entry_id);

CREATE TABLE invoices (
    id SERIAL PRIMARY KEY,
    invoice_number TEXT NOT NULL UNIQUE,
    client_id INTEGER NOT NULL REFERENCES clients(id),
    contract_id INTEGER REFERENCES contracts(id),
    project_id INTEGER REFERENCES projects(id),
    milestone_type TEXT NOT NULL DEFAULT 'one_off' CHECK (milestone_type IN ('deposit', 'midpoint', 'delivery', 'retainer', 'extra_revision', 'one_off')),
    currency TEXT NOT NULL DEFAULT 'USD' CHECK (currency IN ('USD', 'EUR', 'GBP', 'BDT')),
    subtotal NUMERIC(14,2) NOT NULL DEFAULT 0.00,
    total_amount NUMERIC(14,2) NOT NULL DEFAULT 0.00,
    fx_rate_to_bdt NUMERIC(14,4) NOT NULL DEFAULT 1.0000,
    total_bdt_invoice_date NUMERIC(14,2) NOT NULL DEFAULT 0.00,
    issue_date DATE NOT NULL DEFAULT CURRENT_DATE,
    due_date DATE NOT NULL DEFAULT CURRENT_DATE,
    status TEXT NOT NULL DEFAULT 'draft' CHECK (status IN ('draft', 'sent', 'partial', 'paid', 'voided')),
    void_reason TEXT NOT NULL DEFAULT '',
    voided_by INTEGER REFERENCES users(id),
    voided_at TIMESTAMPTZ,
    journal_entry_id INTEGER REFERENCES journal_entries(id),
    created_by INTEGER REFERENCES users(id),
    created_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() AT TIME ZONE 'UTC')
);

CREATE TABLE invoice_lines (
    id SERIAL PRIMARY KEY,
    invoice_id INTEGER NOT NULL REFERENCES invoices(id) ON DELETE CASCADE,
    description TEXT NOT NULL,
    qty NUMERIC(10,2) NOT NULL DEFAULT 1.00,
    unit_price NUMERIC(14,2) NOT NULL DEFAULT 0.00,
    line_total NUMERIC(14,2) NOT NULL DEFAULT 0.00
);

CREATE TABLE payments (
    id SERIAL PRIMARY KEY,
    invoice_id INTEGER NOT NULL REFERENCES invoices(id),
    payment_date DATE NOT NULL DEFAULT CURRENT_DATE,
    channel TEXT NOT NULL DEFAULT 'Wise' CHECK (channel IN ('Wise', 'Payoneer', 'Stripe', 'Bank', 'bKash', 'Cash')),
    currency_received TEXT NOT NULL DEFAULT 'USD',
    amount_received_fx NUMERIC(14,2) NOT NULL DEFAULT 0.00,
    actual_bdt_received NUMERIC(14,2) NOT NULL DEFAULT 0.00,
    gateway_fee_bdt NUMERIC(14,2) NOT NULL DEFAULT 0.00,
    fx_gain_loss_bdt NUMERIC(14,2) NOT NULL DEFAULT 0.00,
    reference_code TEXT NOT NULL DEFAULT '',
    journal_entry_id INTEGER REFERENCES journal_entries(id),
    status TEXT NOT NULL DEFAULT 'posted' CHECK (status IN ('posted', 'voided')),
    created_by INTEGER REFERENCES users(id),
    created_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() AT TIME ZONE 'UTC')
);

CREATE TABLE expenses (
    id SERIAL PRIMARY KEY,
    expense_date DATE NOT NULL DEFAULT CURRENT_DATE,
    category TEXT NOT NULL,
    description TEXT NOT NULL,
    currency TEXT NOT NULL DEFAULT 'BDT' CHECK (currency IN ('USD', 'EUR', 'GBP', 'BDT')),
    amount NUMERIC(14,2) NOT NULL DEFAULT 0.00,
    fx_rate_to_bdt NUMERIC(14,4) NOT NULL DEFAULT 1.0000,
    amount_bdt NUMERIC(14,2) NOT NULL DEFAULT 0.00,
    receipt_url TEXT NOT NULL DEFAULT '',
    project_id INTEGER REFERENCES projects(id),
    status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'approved', 'paid', 'voided')),
    creator_id INTEGER REFERENCES users(id),
    approver_id INTEGER REFERENCES users(id),
    journal_entry_id INTEGER REFERENCES journal_entries(id),
    created_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() AT TIME ZONE 'UTC')
);

CREATE TABLE subscriptions (
    id SERIAL PRIMARY KEY,
    vendor_name TEXT NOT NULL,
    domain TEXT NOT NULL,
    category TEXT NOT NULL DEFAULT 'Software',
    cost NUMERIC(14,2) NOT NULL DEFAULT 0.00,
    currency TEXT NOT NULL DEFAULT 'USD' CHECK (currency IN ('USD', 'EUR', 'GBP', 'BDT')),
    billing_cycle TEXT NOT NULL DEFAULT 'monthly' CHECK (billing_cycle IN ('monthly', 'yearly')),
    renewal_date DATE NOT NULL,
    seats_total INTEGER NOT NULL DEFAULT 1,
    owner_employee_id INTEGER REFERENCES employees(id),
    payment_account_id INTEGER REFERENCES accounts(id),
    auto_alert_days INTEGER NOT NULL DEFAULT 14,
    status TEXT NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'paused', 'cancelled')),
    last_paid_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() AT TIME ZONE 'UTC')
);
