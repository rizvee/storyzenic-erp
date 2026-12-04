-- 001_access_and_people.sql
-- StoryZenic Digital ERP: Access, Security, Audit, Dual-Control, People & Pay Profiles

CREATE TABLE IF NOT EXISTS schema_migrations (
    version TEXT PRIMARY KEY,
    applied_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() AT TIME ZONE 'UTC')
);

CREATE TABLE designations (
    id SERIAL PRIMARY KEY,
    code TEXT NOT NULL UNIQUE,
    name TEXT NOT NULL,
    description TEXT NOT NULL DEFAULT '',
    is_system BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() AT TIME ZONE 'UTC')
);

CREATE TABLE users (
    id SERIAL PRIMARY KEY,
    email TEXT NOT NULL UNIQUE,
    password_hash TEXT NOT NULL,
    full_name TEXT NOT NULL,
    designation_id INTEGER NOT NULL REFERENCES designations(id),
    client_id INTEGER,
    status TEXT NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'inactive', 'locked')),
    failed_login_attempts INTEGER NOT NULL DEFAULT 0,
    locked_until TIMESTAMPTZ,
    force_pw_change BOOLEAN NOT NULL DEFAULT FALSE,
    last_login_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() AT TIME ZONE 'UTC'),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() AT TIME ZONE 'UTC')
);

CREATE TABLE access_rules (
    id SERIAL PRIMARY KEY,
    module_key TEXT NOT NULL,
    module_title TEXT NOT NULL,
    module_group TEXT NOT NULL,
    route_path TEXT NOT NULL,
    icon_key TEXT NOT NULL DEFAULT 'grid',
    sort_order INTEGER NOT NULL DEFAULT 100,
    designation_id INTEGER REFERENCES designations(id) ON DELETE CASCADE,
    user_id INTEGER REFERENCES users(id) ON DELETE CASCADE,
    can_view BOOLEAN NOT NULL DEFAULT FALSE,
    can_create BOOLEAN NOT NULL DEFAULT FALSE,
    can_edit BOOLEAN NOT NULL DEFAULT FALSE,
    can_approve BOOLEAN NOT NULL DEFAULT FALSE,
    CHECK (
        (designation_id IS NOT NULL AND user_id IS NULL)
        OR (designation_id IS NULL AND user_id IS NOT NULL)
    )
);
CREATE UNIQUE INDEX idx_access_rules_desig ON access_rules (module_key, designation_id) WHERE designation_id IS NOT NULL;
CREATE UNIQUE INDEX idx_access_rules_user ON access_rules (module_key, user_id) WHERE user_id IS NOT NULL;

CREATE TABLE system_settings (
    key TEXT PRIMARY KEY,
    value_json JSONB NOT NULL,
    description TEXT NOT NULL DEFAULT '',
    updated_by INTEGER REFERENCES users(id),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() AT TIME ZONE 'UTC')
);

CREATE TABLE approvals (
    id SERIAL PRIMARY KEY,
    entity_type TEXT NOT NULL,
    entity_id INTEGER,
    action_type TEXT NOT NULL,
    payload_json JSONB NOT NULL,
    reason TEXT NOT NULL DEFAULT '',
    status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'approved', 'rejected')),
    creator_id INTEGER NOT NULL REFERENCES users(id),
    approver_id INTEGER REFERENCES users(id),
    decision_note TEXT NOT NULL DEFAULT '',
    created_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() AT TIME ZONE 'UTC'),
    decided_at TIMESTAMPTZ,
    CONSTRAINT chk_approvals_dual_control CHECK (approver_id IS NULL OR creator_id <> approver_id)
);
CREATE INDEX idx_approvals_status ON approvals (status, created_at DESC);

CREATE TABLE audit_log (
    id BIGSERIAL PRIMARY KEY,
    actor_id INTEGER REFERENCES users(id),
    actor_email TEXT NOT NULL DEFAULT 'system',
    action TEXT NOT NULL,
    entity_type TEXT NOT NULL,
    entity_id TEXT NOT NULL DEFAULT '',
    old_data JSONB,
    new_data JSONB,
    ip_address TEXT NOT NULL DEFAULT '',
    source TEXT NOT NULL DEFAULT 'web',
    created_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() AT TIME ZONE 'UTC')
);
CREATE INDEX idx_audit_log_created ON audit_log (created_at DESC);
CREATE INDEX idx_audit_log_entity ON audit_log (entity_type, entity_id);

CREATE OR REPLACE FUNCTION prevent_audit_log_mutation() RETURNS trigger AS $$
BEGIN
    RAISE EXCEPTION 'audit_log is immutable and cannot be modified or deleted';
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_audit_log_immutable
BEFORE UPDATE OR DELETE ON audit_log
FOR EACH ROW EXECUTE FUNCTION prevent_audit_log_mutation();

CREATE TABLE notifications (
    id BIGSERIAL PRIMARY KEY,
    user_id INTEGER REFERENCES users(id) ON DELETE CASCADE,
    role_code TEXT,
    title TEXT NOT NULL,
    body TEXT NOT NULL DEFAULT '',
    link TEXT NOT NULL DEFAULT '',
    severity TEXT NOT NULL DEFAULT 'info' CHECK (severity IN ('info', 'warn', 'danger', 'success')),
    is_read BOOLEAN NOT NULL DEFAULT FALSE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() AT TIME ZONE 'UTC')
);
CREATE INDEX idx_notifications_user_unread ON notifications (user_id, is_read, created_at DESC);

CREATE TABLE employees (
    id SERIAL PRIMARY KEY,
    user_id INTEGER UNIQUE REFERENCES users(id),
    employee_code TEXT NOT NULL UNIQUE,
    full_name TEXT NOT NULL,
    work_email TEXT NOT NULL UNIQUE,
    department TEXT NOT NULL DEFAULT 'Production',
    employment_type TEXT NOT NULL DEFAULT 'in_house' CHECK (employment_type IN ('in_house', 'freelance', 'hybrid')),
    attendance_mode TEXT NOT NULL DEFAULT 'device' CHECK (attendance_mode IN ('device', 'remote')),
    device_user_id TEXT UNIQUE,
    weekly_capacity_hours NUMERIC(6,2) NOT NULL DEFAULT 40.00,
    skill_tags TEXT[] NOT NULL DEFAULT '{}',
    bank_name TEXT NOT NULL DEFAULT '',
    bank_account_name TEXT NOT NULL DEFAULT '',
    bank_account_number TEXT NOT NULL DEFAULT '',
    bank_routing_number TEXT NOT NULL DEFAULT '',
    wallet_provider TEXT NOT NULL DEFAULT '',
    wallet_number TEXT NOT NULL DEFAULT '',
    nid TEXT NOT NULL DEFAULT '',
    emergency_contact TEXT NOT NULL DEFAULT '',
    start_date DATE NOT NULL DEFAULT CURRENT_DATE,
    status TEXT NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'archived')),
    created_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() AT TIME ZONE 'UTC'),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() AT TIME ZONE 'UTC')
);

CREATE TABLE shifts (
    id SERIAL PRIMARY KEY,
    name TEXT NOT NULL UNIQUE,
    start_time TIME NOT NULL,
    end_time TIME NOT NULL,
    grace_minutes INTEGER NOT NULL DEFAULT 15,
    half_day_hours NUMERIC(4,2) NOT NULL DEFAULT 4.50,
    ot_threshold_hours NUMERIC(4,2) NOT NULL DEFAULT 9.00,
    ot_multiplier NUMERIC(4,2) NOT NULL DEFAULT 1.25,
    crosses_midnight BOOLEAN NOT NULL DEFAULT FALSE,
    weekly_holiday TEXT NOT NULL DEFAULT 'Friday',
    is_default BOOLEAN NOT NULL DEFAULT FALSE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() AT TIME ZONE 'UTC')
);

CREATE TABLE shift_assignments (
    id SERIAL PRIMARY KEY,
    employee_id INTEGER NOT NULL REFERENCES employees(id) ON DELETE CASCADE,
    shift_id INTEGER NOT NULL REFERENCES shifts(id),
    effective_from DATE NOT NULL,
    effective_to DATE
);

CREATE TABLE pay_profiles (
    id SERIAL PRIMARY KEY,
    employee_id INTEGER NOT NULL REFERENCES employees(id) ON DELETE CASCADE,
    pay_type TEXT NOT NULL CHECK (pay_type IN ('fixed', 'per_project', 'hybrid')),
    base_amount NUMERIC(14,2) NOT NULL DEFAULT 0.00,
    currency TEXT NOT NULL DEFAULT 'BDT',
    attendance_affects_pay BOOLEAN NOT NULL DEFAULT TRUE,
    per_project_basis TEXT CHECK (per_project_basis IN ('flat', 'deliverable', 'minute', 'percent')),
    per_project_rate NUMERIC(14,2) NOT NULL DEFAULT 0.00,
    earning_trigger TEXT NOT NULL DEFAULT 'final_delivery' CHECK (earning_trigger IN ('final_delivery', 'client_approval')),
    effective_from DATE NOT NULL DEFAULT CURRENT_DATE,
    effective_to DATE,
    status TEXT NOT NULL DEFAULT 'active' CHECK (status IN ('pending', 'active', 'superseded')),
    created_by INTEGER REFERENCES users(id),
    approved_by INTEGER REFERENCES users(id),
    created_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() AT TIME ZONE 'UTC'),
    CONSTRAINT chk_pay_profile_dual CHECK (approved_by IS NULL OR created_by IS NULL OR created_by <> approved_by)
);

CREATE TABLE holidays (
    id SERIAL PRIMARY KEY,
    holiday_date DATE NOT NULL UNIQUE,
    name TEXT NOT NULL,
    holiday_type TEXT NOT NULL DEFAULT 'public' CHECK (holiday_type IN ('public', 'special', 'company')),
    ot_include BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() AT TIME ZONE 'UTC')
);

CREATE TABLE leave_requests (
    id SERIAL PRIMARY KEY,
    employee_id INTEGER NOT NULL REFERENCES employees(id) ON DELETE CASCADE,
    leave_date DATE NOT NULL,
    leave_type TEXT NOT NULL CHECK (leave_type IN ('paid', 'unpaid', 'short')),
    reason TEXT NOT NULL DEFAULT '',
    is_split BOOLEAN NOT NULL DEFAULT FALSE,
    status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'approved', 'rejected')),
    approved_by INTEGER REFERENCES users(id),
    created_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() AT TIME ZONE 'UTC'),
    decided_at TIMESTAMPTZ
);
