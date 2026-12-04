# Industry Benchmark Architecture & StoryZenic Synthesis

> **Document Scope:** Phase 0 synthesis mapping flagship features from agency & post-production ERPs onto StoryZenic Digital's minimalist **Flask + PostgreSQL + Plain SQL + Vanilla JS** stack.

---

## 1. Benchmark Pattern Mapping Matrix

| Source Platform | Benchmark Capability | StoryZenic ERP Architecture Mapping | Primary Files & Tables |
| :--- | :--- | :--- | :--- |
| **RecReview** | Client-Wait Dual-Deadline SLA Engine (timer pauses while waiting on client feedback/assets) | Entering `client_review` stamps `sla_paused_at` in UTC; leaving `client_review` adds `EXTRACT(EPOCH FROM (NOW() - sla_paused_at))` into `sla_paused_seconds` and extends `due_at` automatically (configurable via `module_settings`), isolating internal editing TAT from client delay. | `011_industry_erp_features.sql`, `production.py`, `worker.py`, `production.html` |
| **Scoro / COR / Productive** | Sold vs. Consumed Hours, Retainer Burn Rate %, >85% Over-Servicing Alerts, 90-Day Forecast | Tracks `projects.sold_hours` & `deliverables.logged_hours` / `is_billable`. Computes Burn Rate % `(consumed / sold * 100)`, flags >85% over-servicing alerts automatically, and projects Bookings vs. Earned Revenue vs. Cash Collected over 90 days. | `app/analytics_service.py`, `bi.py`, `clients.html`, `bi.html` |
| **farmerswife / Cirkus** | Workstation, GPU & Gear Booking with Overlap Conflict Rejection + Resource Timeline | `asset_bookings` table enforces server-side interval overlap checks (`start_at < existing_end AND end_at > existing_start` for active `confirmed`/`in_use` bookings) returning HTTP `409 Conflict`, plus weekly booking timeline UI in Hardware & Assets. | `011_industry_erp_features.sql`, `assets.py`, `assets.html` |
| **cgwire / Kitsu** | Timecode-Pinned Video Review & One-Click Convert to Revision Round | `review_comments` stores `timecode_sec` & `timecode_label` (`MM:SS`), `author_type` (`internal`/`client`/`frameio`), category, and resolution status. Review Studio modal works inside `/production` and `/portal` and converts unresolved feedback into formal revision rounds with contract overage checks. | `011_industry_erp_features.sql`, `production.py`, `portal.py`, `production.html`, `portal.html` |
| **Frame.io / Framer + Slack + Drive + Grok/Cursor** | Agentic Creative Studio Workflow Bridge | HMAC-verified `/api/v1/webhooks/review`, Slack Interactive `/api/v1/webhooks/slack/actions` (stage transition, SLA query, remote clock-in), `client_style_memory` institutional editing rules per client, and expanded `mcp_server.py` JSON-RPC 2.0 tools for Grok/Cursor agents. | `012_agentic_workflow_bridge.sql`, `integrations.py`, `clients.py`, `app/mcp_server.py` |

---

## 2. Guardrails & Stack Alignment

1. **No Bloat / No External CDNs:** Server-side Markdown rendering (`markdown` + `bleach`), Chart.js local bundle, and inline outline SVGs preserve fast cold-boot and zero external runtime failure risk.
2. **Auditability & Dual Control:** Financial/retainer state stays append-only/void-never-delete; webhooks enforce HMAC verification + `idempotency_key` deduplication; MCP tools enforce per-token `allowed_tools`, user RBAC (`has_permission`), and `audit_logs` attribution (`source='mcp'`).
3. **Links-Only Asset Policy:** Frame.io, Drive, Dropbox, and Vimeo remain URL references in `asset_links` — binary media uploads remain strictly blocked (`400 Bad Request`).
4. **Timezone & Functional Currency Discipline:** Timestamps store in UTC (`TIMESTAMPTZ`), render in `Asia/Dhaka`, and analytics compute both functional **BDT** and reporting **USD** using historical invoice/payment FX rates.
