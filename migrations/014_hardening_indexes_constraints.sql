-- 014_hardening_indexes_constraints.sql (P0/P1 hardening; sections appended per sprint)

-- Verified Slack identity links: Slack interactive actions are bound to these, never to a raw email.
CREATE TABLE IF NOT EXISTS slack_user_links (
    id SERIAL PRIMARY KEY,
    user_id INTEGER NOT NULL UNIQUE REFERENCES users(id) ON DELETE CASCADE,
    slack_user_id TEXT NOT NULL UNIQUE,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() AT TIME ZONE 'UTC')
);

-- PostgreSQL-backed login throttling (replaces per-worker in-memory dict)
CREATE TABLE IF NOT EXISTS login_attempts (
    id BIGSERIAL PRIMARY KEY,
    ip TEXT NOT NULL,
    attempted_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() AT TIME ZONE 'UTC')
);
CREATE INDEX IF NOT EXISTS idx_login_attempts_ip_time ON login_attempts (ip, attempted_at DESC);

-- DB-level concurrency guard against double-booking hardware assets
CREATE EXTENSION IF NOT EXISTS btree_gist;
DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'excl_asset_bookings_no_overlap') THEN
        ALTER TABLE asset_bookings
            ADD CONSTRAINT excl_asset_bookings_no_overlap
            EXCLUDE USING gist (
                asset_id WITH =,
                tstzrange(start_at, end_at, '[)') WITH &&
            )
            WHERE (status IN ('confirmed', 'in_use'));
    END IF;
END $$;

-- =========================================================================
-- P1-11: Comprehensive FK Indexes, Hot Filter Indexes, RESTRICT & Immutability
-- =========================================================================

-- 1. Ensure 2200 Tax Payable (TDS) GL account exists for payroll tax liability
INSERT INTO accounts (code, name, account_type, is_system)
VALUES ('2200', 'Tax Payable (TDS)', 'LIABILITY', TRUE)
ON CONFLICT (code) DO NOTHING;

-- 2. Add missing FK on commissions.invoice_id (ON DELETE RESTRICT)
DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM pg_constraint WHERE conname = 'fk_commissions_invoice_id'
    ) THEN
        ALTER TABLE commissions
            ADD CONSTRAINT fk_commissions_invoice_id
            FOREIGN KEY (invoice_id) REFERENCES invoices(id) ON DELETE RESTRICT;
    END IF;
END $$;

-- 3. Replace dangerous ON DELETE CASCADE on financial/HR history tables with ON DELETE RESTRICT
DO $$
DECLARE
    rec RECORD;
BEGIN
    FOR rec IN
        SELECT conname, conrelid::regclass AS tbl,
               pg_get_constraintdef(oid) AS defn
        FROM pg_constraint
        WHERE contype = 'f'
          AND conrelid::regclass::text IN (
              'payments', 'invoice_lines', 'journal_lines',
              'payslips', 'pay_items', 'attendance_days'
          )
          AND pg_get_constraintdef(oid) LIKE '%ON DELETE CASCADE%'
    LOOP
        EXECUTE format('ALTER TABLE %s DROP CONSTRAINT %I', rec.tbl, rec.conname);
        EXECUTE format(
            'ALTER TABLE %s ADD CONSTRAINT %I %s',
            rec.tbl,
            rec.conname,
            replace(rec.defn, 'ON DELETE CASCADE', 'ON DELETE RESTRICT')
        );
    END LOOP;
END $$;

-- 4. PostgreSQL immutability triggers on journal_lines and payslips
CREATE OR REPLACE FUNCTION prevent_financial_history_mutation()
RETURNS TRIGGER AS $$
BEGIN
    RAISE EXCEPTION 'Financial/Payroll history table % is immutable; post a reversing entry instead', TG_TABLE_NAME;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_journal_lines_immutable ON journal_lines;
CREATE TRIGGER trg_journal_lines_immutable
    BEFORE UPDATE OR DELETE ON journal_lines
    FOR EACH ROW EXECUTE FUNCTION prevent_financial_history_mutation();

DROP TRIGGER IF EXISTS trg_payslips_immutable ON payslips;
CREATE TRIGGER trg_payslips_immutable
    BEFORE UPDATE OR DELETE ON payslips
    FOR EACH ROW EXECUTE FUNCTION prevent_financial_history_mutation();

-- 5. Automatically index ALL unindexed foreign-key columns across the public schema
DO $$
DECLARE
    fk RECORD;
    idx_name TEXT;
BEGIN
    FOR fk IN
        SELECT
            c.conrelid::regclass::text AS table_name,
            c.conname AS constraint_name,
            string_agg(quote_ident(a.attname), ', ' ORDER BY u.ord) AS cols,
            c.conrelid,
            c.conkey
        FROM pg_constraint c
        JOIN LATERAL unnest(c.conkey) WITH ORDINALITY AS u(attnum, ord) ON TRUE
        JOIN pg_attribute a ON a.attrelid = c.conrelid AND a.attnum = u.attnum
        WHERE c.contype = 'f'
          AND c.connamespace = 'public'::regnamespace
        GROUP BY c.oid, c.conrelid, c.conname, c.conkey
    LOOP
        IF NOT EXISTS (
            SELECT 1
            FROM pg_index i
            WHERE i.indrelid = fk.conrelid
              AND (i.indkey::smallint[])[0:array_length(fk.conkey, 1) - 1] = fk.conkey
        ) THEN
            idx_name := left('idx_fk_' || replace(fk.table_name, '.', '_') || '_' || fk.constraint_name, 63);
            EXECUTE format('CREATE INDEX IF NOT EXISTS %I ON %s (%s)', idx_name, fk.table_name, fk.cols);
        END IF;
    END LOOP;
END $$;

-- 6. Hot filter & composite indexes for dashboard, BI, accounting, production, attendance & audit
CREATE INDEX IF NOT EXISTS idx_invoices_status_due ON invoices (status, due_date);
CREATE INDEX IF NOT EXISTS idx_payments_invoice_status ON payments (invoice_id, status);
CREATE INDEX IF NOT EXISTS idx_journal_lines_account_entry ON journal_lines (account_id, journal_entry_id);
CREATE INDEX IF NOT EXISTS idx_deliverables_stage_sla ON deliverables (stage, sla_status);
CREATE INDEX IF NOT EXISTS idx_deliverables_editor_stage ON deliverables (assigned_editor_id, stage);
CREATE INDEX IF NOT EXISTS idx_asset_links_deliv ON asset_links (deliverable_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_revisions_deliv ON revisions (deliverable_id, round_number);
CREATE INDEX IF NOT EXISTS idx_pay_items_emp_status ON pay_items (employee_id, status, payroll_run_id);
CREATE INDEX IF NOT EXISTS idx_attendance_days_emp_date ON attendance_days (employee_id, work_date DESC);
CREATE INDEX IF NOT EXISTS idx_support_tickets_status_client ON support_tickets (status, client_id);
CREATE INDEX IF NOT EXISTS idx_audit_log_created ON audit_log (created_at DESC);
CREATE INDEX IF NOT EXISTS idx_audit_log_entity ON audit_log (entity_type, entity_id);
CREATE INDEX IF NOT EXISTS idx_custom_field_values_lookup ON custom_field_values (entity_type, entity_id);

-- 7. Tighten RBAC defaults: remove admin.approve from pm and admin.view from editor/bd
UPDATE access_rules
SET can_approve = FALSE
WHERE module_key = 'admin'
  AND designation_id IN (SELECT id FROM designations WHERE code = 'pm');

UPDATE access_rules
SET can_view = FALSE, can_create = FALSE, can_edit = FALSE, can_approve = FALSE
WHERE module_key = 'admin'
  AND designation_id IN (SELECT id FROM designations WHERE code IN ('editor', 'bd'));

-- Allow 'missing_out' status for single-punch attendance days
DO $$
DECLARE
    cname TEXT;
BEGIN
    SELECT conname INTO cname
    FROM pg_constraint
    WHERE conrelid = 'attendance_days'::regclass
      AND contype = 'c'
      AND pg_get_constraintdef(oid) LIKE '%remote_pending%';
    IF cname IS NOT NULL THEN
        EXECUTE format('ALTER TABLE attendance_days DROP CONSTRAINT %I', cname);
    END IF;
    ALTER TABLE attendance_days
        ADD CONSTRAINT attendance_days_status_check
        CHECK (status IN ('present', 'late', 'half_day', 'absent', 'on_leave', 'holiday', 'weekend', 'remote_pending', 'missing_out'));
END $$;
