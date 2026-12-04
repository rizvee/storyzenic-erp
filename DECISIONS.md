# Architecture Decision Records (DECISIONS.md)

## ADR-001: Stack & Conflict Resolution (2026-12-04)
- **Decision:** Build StoryZenic Digital ERP on **Python Flask + plain SQL (`psycopg` v3) + PostgreSQL 16 + Jinja2 + Vanilla JS + Docker Compose + Caddy**, per `StoryZenic Digital ERP Plan.md`. Ignore `v1.0.md` Frappe/MariaDB/Vue references and v1.0 exclusions of Finance/Payroll/Client Portal.
- **Inherited from v1.0.md:** Official product name **StoryZenic Digital**, environment-driven domains (`storyzenic.com` / `app.storyzenic.com`), default office shift `10:00-19:00 Asia/Dhaka` with Friday weekly holiday (configurable via `hr_settings`), optional adapter layer for Telegram/Slack/Email/Drive/Framer/AI (disabled by default, mocked in tests), security & backup governance, and dual-language EN+BN 10-point SOPs.

## ADR-002: Local Docker Runtime via WSL2 Ubuntu (2026-12-04)
- **Context:** Windows host does not have Docker Desktop installed, while WSL2 `Ubuntu` has Docker Engine 29.1.3 and Docker Compose 2.40.3 active.
- **Decision:** Run `docker compose` via WSL2 `Ubuntu` mapped to the project directory. Publish `app` on port `5050` (avoiding port 8090 used by an unrelated container) and `postgres` on `5432` for local inspection and host test runs.

## ADR-003: Double-Entry Accounting & FX Precision (2026-12-04)
- **Decision:** Every `journal_entries` record balances in functional base currency (**BDT**, `debit_bdt` / `credit_bdt` `NUMERIC(14,2)`). Multi-currency invoices record `fx_rate_to_bdt` at invoice date; settlement posts cash received in BDT + gateway fee + automatic **FX Gain** (`4200`) or **FX Loss** (`5300`) so `SUM(debit_bdt) == SUM(credit_bdt)` holds strictly (`0.00` difference).
- **Voiding:** Voiding an invoice or transaction never deletes rows; it sets `status='voided'`, records `void_reason` + `voided_by`, and creates an equal-and-opposite reversing `journal_entry`.

## ADR-004: StoryZenic Brand Tokens on Loftique Shell (2026-12-04)
- **Decision:** Preserve Loftique's `brand.css` / `brand.js` layout structure, dark/light theme toggle, sidebar, drawer, modal, and SaaS icon set (`static/img/subs/`), while rebranding tokens to StoryZenic Digital's agency palette: dark obsidian surfaces (`#0b0d12`, `#131720`, `#1b202c`) with signature **StoryZenic Yellow** accent (`#facc15` / `#eab308` dark, `#ca8a04` light).

## ADR-005: Configurable Tax, Grace, Break & Overtime Rules (2026-12-04)
- **Decision:** Office shift defaults (`10:00–19:00 Asia/Dhaka`, Friday weekly holiday) are stored in `system_settings` / `shifts`. Grace period, break duration, overtime threshold/multiplier, payout budget ceiling (`%`), and tax withholding rules are editable settings in the UI/DB and never hardcoded.

## ADR-006: Testing Strategy & Isolation (2026-12-04)
- **Decision:** Automated `pytest` suite runs against PostgreSQL using isolated test schemas/transactions or a dedicated `storyzenic_test` database inside Postgres so seeded dev data and tests never interfere.
