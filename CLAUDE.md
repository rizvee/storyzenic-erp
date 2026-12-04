# StoryZenic Digital ERP

## Project Identity
- **Product Name:** StoryZenic Digital (never "StoryZenic OS")
- **Stack:** Python Flask, plain SQL via `psycopg` (no ORM), PostgreSQL 16, Jinja2 + Vanilla JS, Docker Compose (`app`, `postgres`, `worker`), Caddy
- **Timezone:** Store all timestamps in **UTC**; render in **`Asia/Dhaka`** (default shift 10:00–19:00, weekly holiday Friday, configurable in settings)
- **Domains:** Driven strictly by environment variables (`APP_BASE_URL`, `PUBLIC_SITE_URL`, `ALLOWED_ORIGINS`) — zero hardcoded domains

## Architecture & Directory Map
- `app/` — Flask application package (`__init__.py`, `db.py`, `auth.py`, `rbac.py`, `audit.py`, `approvals.py`, `utils.py`, `adapters/`, `blueprints/`)
- `migrations/` — Numbered plain SQL migrations (`001_core_access_people.sql`, etc.) run by `migrate.py`
- `templates/` — Jinja2 templates sharing `base.html` StoryZenic shell (dark-mode first with yellow `#eab308` accent, light mode toggle)
- `static/` — `brand.css`, `brand.js`, `accounting.css`, `chart.umd.min.js`, `img/subs/` (reused from Loftique demo)
- `worker.py` — Background loop for SLA alerts (80%/100%), retainer drafts, subscription renewal alerts, and local K40 sync
- `sync_agent/` — Standalone LAN sync agent (`agent.py`) + shared `zk_pull.py` module + `mock_k40.py`
- `scripts/` — `backup.sh`, `restore_test.sh`, `vps_hardening.sh`
- `docs/sop/en/` & `docs/sop/bn/` — Dual-language 10-point SOPs
- `tests/` — Pytest unit, integration, financial invariant, and E2E suites

## Non-Negotiable Engineering Rules
1. **Links Only:** Never accept video file uploads; deliverables store metadata and external URLs only.
2. **Void, Never Delete:** Financial records are never deleted; voiding sets status=`voided`, writes `audit_log`, and posts reversing `journal_entries`.
3. **Dual-Control Approvals:** Sensitive changes (`pay_profile`, `bank_details`, `bonus_deduction`, `punch_correction`, `invoice_void`, `retainer_adjustment`, `revision_overage`) require `approvals` where `creator_id != approver_id`.
4. **Double-Entry Accounting:** Every money movement creates balanced `journal_entries` + `journal_lines` (`SUM(debit) == SUM(credit)`).
5. **External Adapters:** Telegram, Slack, Email, Drive, Framer, and AI providers live behind disabled-by-default adapter interfaces; tests never make real external calls.

## Key Commands
- Start stack (WSL2 Docker): `docker compose up -d --build`
- Run migrations: `python migrate.py` (or inside container: `docker compose exec app python migrate.py`)
- Seed demo data: `python seed.py`
- Run all tests: `pytest -v`
