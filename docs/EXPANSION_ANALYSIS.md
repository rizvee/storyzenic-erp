# StoryZenic Digital ERP — Deep Enterprise Expansion Analysis & Architecture Plan

**Date:** 2026-12-04  
**Scope:** Frappe/ERPNext & Odoo Enterprise Modules (`005`+), Integration Hub & Native MCP Server, Website Studio CMS (`story-zenic-website-v2-main` bridge), Always-Live Localhost, and Full E2E QA/QC.

---

## 1. Existing Architecture Baseline (`001`–`004`)
- **Core Stack:** Python 3.12 + Flask 3.1 + plain SQL via `psycopg` 3.2 + PostgreSQL 16 + Jinja2 + Vanilla JS + Docker Compose (`postgres`, `app`, `worker`, optional `caddy`).
- **Non-Negotiable Invariants (Preserved 100%):**
  - Links-only asset storage (never accept video uploads).
  - Void, never delete financial records (reversing journals).
  - Dual-control approvals (`creator_id <> approver_id` enforced in app + DB `CHECK`).
  - Double-entry balanced journals (`SUM(debit_bdt) == SUM(credit_bdt)`).
  - Timestamps stored in UTC and rendered in `Asia/Dhaka` (`BST`).
  - Designation-driven RBAC via `access_rules` + CSRF protection on all state-changing endpoints + immutable `audit_log` triggers.

---

## 2. Frappe & Odoo Enterprise Patterns Added (`migrations/005_enterprise_modules.sql`+)

| Pattern | Inspired By | ERP Tables & Capabilities | Governance & Audit |
| :--- | :--- | :--- | :--- |
| **Universal Chatter & Scheduled Activities** | Odoo Mail/Activity | `chatter_messages` + `scheduled_activities` polymorphic on `(entity_type, entity_id)` for `lead`, `client`, `contract`, `project`, `deliverable`, `invoice`. Supports internal notes, `@user` mentions with notifications, activity types (`Call`, `Email`, `Meeting`, `Follow-up`, `QC Review`), due dates, and "Mark Done". | Every message, mention notification, and activity completion writes to `audit_log`. |
| **No-Code Workflow & Automation Rules** | Frappe Workflow / Webhook Rules | `automation_rules` + `automation_runs`: Trigger (`deliverable.stage_changed`, `invoice.overdue`, `lead.created`, `attendance.late`), JSON Condition matcher, Action (`notify_slack`, `notify_discord`, `notify_telegram`, `send_email`, `create_activity`, `webhook_post`), idempotency key (`UNIQUE`), enable/disable toggle, and retry/dead-letter queue processed by `worker.py`. | Safe JSON predicate evaluation (`field`, `op`, `value`); no `eval`/`exec`. Dead-letter state after 3 retries. |
| **Branded PDF Print Engine** | Frappe Print Format | Clean HTML-to-PDF print views (`/print/...`) plus real `%PDF` binary downloads via lightweight `fpdf2` (zero C/Pango system deps) for **Proposals/Quotes**, **Multi-Currency Invoices**, and **Monthly Payslips**. | Strictly scoped by module RBAC & Client Portal isolation (`client_id`). |
| **E-Sign & Client Helpdesk Tickets** | Odoo Sign & Helpdesk | `esign_requests` tokenized public approval/e-sign page (`/sign/<token>`) recording signer name, client IP, user-agent, UTC timestamp, and immutable document snapshot JSON. `support_tickets` + replies linked to Clients & Deliverables, accessible in `/portal` and `/helpdesk`. | Tokens expire cleanly; completed signatures cannot be altered and log to `audit_log`. |
| **Internal Wiki & Team Leave Calendar** | Frappe Wiki & HR Leave | `/wiki` backed by `wiki_pages` + synced live with `docs/sop/en` and `docs/sop/bn` playbooks (search, read, create, edit). `/attendance#calendar` & `/leave-calendar` visual monthly calendar using `holidays` (Friday default), `leave_requests`, and new `shift_swap_requests`. | SOP/Wiki edits log revisions; leave/shift approvals honor permissions. |
| **Vendors & Purchase Orders** | Frappe Buying / AP | `vendors` + `purchase_orders` linking freelance editors, gear suppliers, and SaaS vendors directly to AP (`2010` Accounts Payable / `5400` General & Hardware Expense) via balanced journal entries on receipt/bill posting. | Voidable POs only (never hard-deleted); dual-control friendly status workflow. |

---

## 3. External Integrations Hub, Sandboxed Plugins & Native MCP Server

### 3.1 Control Center Architecture (`/integrations`)
- **Credential Encryption:** `app/crypto_vault.py` uses `cryptography.fernet.Fernet` keyed via URL-safe Base64 SHA-256 derived from `INTEGRATION_ENCRYPTION_KEY` (or `SECRET_KEY` fallback). Stored in `integration_connections.credentials_encrypted`.
- **Zero Secret Leakage:** UI and JSON APIs return masked previews (`••••••••XXXX`) only; secrets are stripped before writing to `audit_log`, `integration_events`, or error traces.
- **Adapter Coverage:**
  - **Messaging:** Slack (Webhook + Bot token), Telegram (Bot token + explicit `telegram_user_id` ↔ ERP `user_id` binding table `telegram_user_links`), Discord (Production & SLA breach webhooks).
  - **Email:** Gmail (OAuth/API queue config), Custom SMTP/IMAP + **SPF / DKIM / DMARC DNS checker** (inspects TXT records cleanly with graceful offline/sandbox fallback).
  - **Storage & CRM:** Google Drive (folder template provisioner, links-only), HubSpot (Private App token + bi-directional Lead/Deal sync with deduplication key), Framer (HMAC-SHA256 webhook inspector + payload replay).
- **Dry-Run & Mock-Safe Guarantees:** Every connection supports `sandbox_mode=True` and explicit "Test Connection (Dry-Run)" + live delivery retry log in `integration_events`. Tests run 100% offline/mocked without real external network calls.

### 3.2 Allowlisted Micro-Plugin Registry (`/integrations/plugins`)
- `custom_plugins` + `plugin_executions` tables allow Owners (`owner`) to register predefined allowlisted handler keys (e.g., `sync_retainer_summary`, `sla_digest_webhook`, `lead_enrichment_tagger`) with declared permission scopes (`read:leads`, `read:production`, `write:chatter`), config JSON, and enable/disable toggles.
- **Security Boundary:** Arbitrary unapproved Python `eval`/`exec` or shell commands are strictly blocked.

### 3.3 StoryZenic ERP MCP Server (`/api/v1/mcp`)
- Implements **JSON-RPC 2.0 / MCP** methods: `initialize`, `tools/list`, and `tools/call`.
- Authentication via `Authorization: Bearer <token>` hashed (`SHA-256`) against `mcp_tokens` (explicit user binding, allowed tool whitelist, rate/active flag, expiry).
- **Allowlisted Tools (RBAC-enforced via bound user):**
  1. `list_leads` (`crm.view`)
  2. `get_production_board` (`production.view`)
  3. `get_sla_risks` (`production.view`)
  4. `get_trial_balance` (`accounting.view`)
  5. `create_lead_draft` (`crm.create`, with idempotency)
  6. `update_website_content` (`website.edit`)
- Every `tools/call` invocation writes to `audit_log` and returns structured JSON-RPC errors (`-32001` unauthorized, `-32003` forbidden, `-32601` unknown method/tool).

---

## 4. Website Studio CMS (`story-zenic-website-v2-main` Control Center)

### 4.1 Mapping `story-zenic-website-v2-main` into ERP Tables
- **`siteSettings.ts` + `layout.tsx` / `brand.ts`** → `website_settings`: hero headline/subheadline, primary CTA label/URL, announcement banner, default theme (`dark`/`light`), contact email, social links JSON, SEO title/description/OG image URL, featured project slug order, and optional Sanity/Vercel/IndexNow endpoints.
- **`project.ts` + `REAL_YOUTUBE_PROJECTS` / `PORTFOLIO_EXTRA_PROJECTS`** → `website_projects`: `slug`, `title`, `category` (`long-form`, `short-form`, `ai-motion`, `motion-graphics`, `thumbnails`), `editorial_label`, `channel_name`, `channel_handle`, `subscribers`, `views_label`, `video_provider`, `video_url`, `video_id`, `thumbnail_url`, `aspect_ratio`, `duration`, `summary`, `metrics_json`, `is_featured`, `sort_order`, `status` (`draft`/`published`).
- **`CREATOR_ROSTER`** → `website_creators`: `name`, `handle`, `channel_url`, `avatar_url`, `metric`, `metric_label`, `niche`, `summary`, `thumbnail_url`, `video_url`, `is_anonymous`, `sort_order`, `is_active`.
- **`AUDIENCE_SEGMENTS` / Service Packages** → `website_services` & `website_testimonials`.
- **`src/app/api/contact/route.ts`** → `website_submissions`: inbound contact endpoint `POST /api/public/v1/website/contact` (or synced from Next.js site) with 1-click **"Convert to CRM Lead"** preserving UTM/attribution metadata.

### 4.2 Public Headless API & Sync Bridges
- Read-only CORS-enabled endpoints under `/api/public/v1/website/`:
  - `GET /settings`
  - `GET /portfolio`
  - `GET /creators`
  - `GET /services`
  - `GET /testimonials`
  - `POST /contact` (public inquiry ingestion with validation & CSRF exemption for external public site)
- ERP UI (`/website`) includes Live Preview modal, **Vercel Deploy Hook** trigger, **IndexNow** ping trigger (mirroring `src/app/api/indexnow/route.ts`), and **Sanity Sync** adapter dry-run/queue.

---

## 5. Always-Live Localhost & Zero-Regression Plan
- Keep `restart: unless-stopped` on `postgres`, `app`, and `worker` inside `docker-compose.yml`.
- Provide `scripts/keep_erp_live.ps1` so Windows + WSL2 keeps the Docker Engine and `http://localhost:5050` continuously alive without WSL auto-suspend.
- Maintain all 27 existing tests green while adding comprehensive tests for Phases B, C, D, security invariants, PDF output, MCP RBAC, and public website APIs.
