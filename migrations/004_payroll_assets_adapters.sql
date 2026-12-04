-- 004_payroll_assets_adapters.sql
-- StoryZenic Digital ERP: Payroll Engine, Payslips, Hardware/License Assets & Integration Events

CREATE TABLE payroll_runs (
    id SERIAL PRIMARY KEY,
    month_key TEXT NOT NULL UNIQUE,
    run_date DATE NOT NULL DEFAULT CURRENT_DATE,
    total_bdt NUMERIC(14,2) NOT NULL DEFAULT 0.00,
    status TEXT NOT NULL DEFAULT 'draft' CHECK (status IN ('draft', 'finalized', 'paid')),
    created_by INTEGER REFERENCES users(id),
    approved_by INTEGER REFERENCES users(id),
    journal_entry_id INTEGER REFERENCES journal_entries(id),
    created_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() AT TIME ZONE 'UTC'),
    finalized_at TIMESTAMPTZ,
    CONSTRAINT chk_payroll_dual CHECK (approved_by IS NULL OR created_by IS NULL OR created_by <> approved_by)
);

CREATE TABLE pay_items (
    id SERIAL PRIMARY KEY,
    employee_id INTEGER NOT NULL REFERENCES employees(id) ON DELETE CASCADE,
    source_type TEXT NOT NULL CHECK (source_type IN ('salary', 'project', 'bonus', 'deduction')),
    bonus_or_deduction_kind TEXT NOT NULL DEFAULT '',
    project_id INTEGER REFERENCES projects(id),
    deliverable_id INTEGER REFERENCES deliverables(id),
    description TEXT NOT NULL,
    amount NUMERIC(14,2) NOT NULL,
    currency TEXT NOT NULL DEFAULT 'BDT' CHECK (currency IN ('USD', 'EUR', 'GBP', 'BDT')),
    fx_rate_to_bdt NUMERIC(14,4) NOT NULL DEFAULT 1.0000,
    amount_bdt NUMERIC(14,2) NOT NULL,
    status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'approved', 'paid', 'voided')),
    budget_flag_triggered BOOLEAN NOT NULL DEFAULT FALSE,
    creator_id INTEGER REFERENCES users(id),
    approver_id INTEGER REFERENCES users(id),
    journal_entry_id INTEGER REFERENCES journal_entries(id),
    payroll_run_id INTEGER REFERENCES payroll_runs(id),
    created_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() AT TIME ZONE 'UTC'),
    approved_at TIMESTAMPTZ,
    paid_at TIMESTAMPTZ,
    CONSTRAINT chk_pay_item_dual CHECK (approver_id IS NULL OR creator_id IS NULL OR creator_id <> approver_id)
);
CREATE INDEX idx_pay_items_emp_status ON pay_items (employee_id, status);

CREATE TABLE payslips (
    id SERIAL PRIMARY KEY,
    payroll_run_id INTEGER NOT NULL REFERENCES payroll_runs(id) ON DELETE CASCADE,
    employee_id INTEGER NOT NULL REFERENCES employees(id),
    month_key TEXT NOT NULL,
    gross_bdt NUMERIC(14,2) NOT NULL DEFAULT 0.00,
    deductions_bdt NUMERIC(14,2) NOT NULL DEFAULT 0.00,
    net_bdt NUMERIC(14,2) NOT NULL DEFAULT 0.00,
    snapshot_json JSONB NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() AT TIME ZONE 'UTC'),
    UNIQUE (payroll_run_id, employee_id)
);

CREATE TABLE hardware_assets (
    id SERIAL PRIMARY KEY,
    asset_tag TEXT NOT NULL UNIQUE,
    category TEXT NOT NULL,
    brand_model TEXT NOT NULL,
    serial_number TEXT NOT NULL DEFAULT '',
    purchase_date DATE,
    purchase_cost_bdt NUMERIC(14,2) NOT NULL DEFAULT 0.00,
    warranty_until DATE,
    status TEXT NOT NULL DEFAULT 'available' CHECK (status IN ('available', 'assigned', 'maintenance', 'retired')),
    current_holder_id INTEGER REFERENCES employees(id),
    specs_note TEXT NOT NULL DEFAULT '',
    created_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() AT TIME ZONE 'UTC')
);

CREATE TABLE asset_assignments (
    id SERIAL PRIMARY KEY,
    asset_id INTEGER NOT NULL REFERENCES hardware_assets(id) ON DELETE CASCADE,
    employee_id INTEGER NOT NULL REFERENCES employees(id),
    action TEXT NOT NULL CHECK (action IN ('handover', 'return')),
    action_date DATE NOT NULL DEFAULT CURRENT_DATE,
    condition_note TEXT NOT NULL DEFAULT '',
    recorded_by INTEGER REFERENCES users(id),
    created_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() AT TIME ZONE 'UTC')
);

CREATE TABLE asset_maintenance (
    id SERIAL PRIMARY KEY,
    asset_id INTEGER NOT NULL REFERENCES hardware_assets(id) ON DELETE CASCADE,
    maintenance_date DATE NOT NULL DEFAULT CURRENT_DATE,
    issue_description TEXT NOT NULL,
    cost_bdt NUMERIC(14,2) NOT NULL DEFAULT 0.00,
    status TEXT NOT NULL DEFAULT 'open' CHECK (status IN ('open', 'resolved')),
    resolved_at TIMESTAMPTZ,
    recorded_by INTEGER REFERENCES users(id),
    created_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() AT TIME ZONE 'UTC')
);

CREATE TABLE licenses (
    id SERIAL PRIMARY KEY,
    subscription_id INTEGER NOT NULL REFERENCES subscriptions(id) ON DELETE CASCADE,
    software_name TEXT NOT NULL,
    seat_email_or_key TEXT NOT NULL,
    assigned_employee_id INTEGER REFERENCES employees(id),
    assigned_at DATE NOT NULL DEFAULT CURRENT_DATE,
    status TEXT NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'revoked'))
);

CREATE TABLE integration_events (
    id BIGSERIAL PRIMARY KEY,
    provider TEXT NOT NULL,
    event_type TEXT NOT NULL,
    idempotency_key TEXT UNIQUE,
    payload_json JSONB NOT NULL DEFAULT '{}'::jsonb,
    status TEXT NOT NULL DEFAULT 'disabled' CHECK (status IN ('queued', 'sent', 'failed', 'disabled')),
    error_message TEXT NOT NULL DEFAULT '',
    created_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() AT TIME ZONE 'UTC')
);
