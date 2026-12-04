-- 015_accounting_compliance_and_auth.sql
-- P2: Fiscal Period Lock (BD FY July 1 - June 30), Credit Notes, Bank Reconciliation,
-- Bangladesh VAT (Mushak-6.3) / 0% IT Export, Vendor AIT/TDS, Export Remittance PRC/C-Form,
-- Auth Lifecycle (session_version, force_pw_change), and Website Revision Uniqueness.

-- 1. Fiscal Periods (Bangladesh Financial Year: July 1 -> June 30)
CREATE TABLE IF NOT EXISTS accounting_periods (
    id SERIAL PRIMARY KEY,
    period_key TEXT NOT NULL UNIQUE, -- e.g. 'FY2026-27' or '2026-12'
    fiscal_year TEXT NOT NULL DEFAULT 'FY2026-27',
    start_date DATE NOT NULL,
    end_date DATE NOT NULL,
    status TEXT NOT NULL DEFAULT 'open' CHECK (status IN ('open', 'closed')),
    closed_by INTEGER REFERENCES users(id),
    closed_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() AT TIME ZONE 'UTC')
);

-- 2. Credit Notes / Client Refunds
CREATE TABLE IF NOT EXISTS credit_notes (
    id SERIAL PRIMARY KEY,
    credit_note_number TEXT NOT NULL UNIQUE,
    invoice_id INTEGER NOT NULL REFERENCES invoices(id) ON DELETE RESTRICT,
    client_id INTEGER NOT NULL REFERENCES clients(id) ON DELETE RESTRICT,
    currency TEXT NOT NULL DEFAULT 'USD',
    amount_fx NUMERIC(14,2) NOT NULL CHECK (amount_fx > 0),
    fx_rate_to_bdt NUMERIC(14,4) NOT NULL DEFAULT 1.0000,
    amount_bdt NUMERIC(14,2) NOT NULL CHECK (amount_bdt > 0),
    refund_channel TEXT NOT NULL DEFAULT 'ar_credit', -- 'ar_credit' or cash channel ('Bank','Wise',etc.)
    reason TEXT NOT NULL,
    journal_entry_id INTEGER REFERENCES journal_entries(id),
    created_by INTEGER REFERENCES users(id),
    created_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() AT TIME ZONE 'UTC')
);
CREATE INDEX IF NOT EXISTS idx_credit_notes_invoice ON credit_notes (invoice_id);

-- 3. Bangladesh VAT (Mushak-6.3) vs 0% IT Export on Invoices
ALTER TABLE invoices ADD COLUMN IF NOT EXISTS vat_mode TEXT NOT NULL DEFAULT 'export_zero_rated' CHECK (vat_mode IN ('export_zero_rated', 'local_vat'));
ALTER TABLE invoices ADD COLUMN IF NOT EXISTS vat_percent NUMERIC(5,2) NOT NULL DEFAULT 0.00;
ALTER TABLE invoices ADD COLUMN IF NOT EXISTS vat_bdt NUMERIC(14,2) NOT NULL DEFAULT 0.00;

-- 4. Bank/Wise/Payoneer/bKash Reconciliation & Export Remittance (PRC / C-Form) on Payments
ALTER TABLE payments ADD COLUMN IF NOT EXISTS statement_ref TEXT NOT NULL DEFAULT '';
ALTER TABLE payments ADD COLUMN IF NOT EXISTS reconciled_at TIMESTAMPTZ;
ALTER TABLE payments ADD COLUMN IF NOT EXISTS reconciled_by INTEGER REFERENCES users(id);
ALTER TABLE payments ADD COLUMN IF NOT EXISTS prc_reference TEXT NOT NULL DEFAULT '';
ALTER TABLE payments ADD COLUMN IF NOT EXISTS c_form_reference TEXT NOT NULL DEFAULT '';

-- 5. Vendor AIT / TDS Withholding on Purchase Orders
ALTER TABLE purchase_orders ADD COLUMN IF NOT EXISTS ait_tds_percent NUMERIC(5,2) NOT NULL DEFAULT 0.00;
ALTER TABLE purchase_orders ADD COLUMN IF NOT EXISTS ait_tds_bdt NUMERIC(14,2) NOT NULL DEFAULT 0.00;

-- 6. Auth Lifecycle & Instant Session Revocation
ALTER TABLE users ADD COLUMN IF NOT EXISTS session_version INTEGER NOT NULL DEFAULT 1;
ALTER TABLE users ADD COLUMN IF NOT EXISTS force_pw_change BOOLEAN NOT NULL DEFAULT FALSE;

-- 7. Website Revisions UNIQUE(version_number)
DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'uq_website_revisions_version_number') THEN
        ALTER TABLE website_revisions ADD CONSTRAINT uq_website_revisions_version_number UNIQUE (version_number);
    END IF;
END $$;
