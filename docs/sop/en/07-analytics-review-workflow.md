# SOP-07: Industry Analytics, Timecode Review & Agentic Studio Bridge

> **Purpose:** Define StoryZenic Digital's studio workflow for RecReview Client-Wait SLA tracking, Retainer Burn-Rate monitoring, Workstation booking, Timecode review pinning, Deep BI analytics, and Slack/Frame.io/MCP automation.

---

## 1. Rich Wiki & Rendered SOP Viewer (`/wiki`)

- All EN & BN playbooks render in sanitized HTML with auto-generated **On This Page** Table of Contents, tables, checklists, and one-click code copy buttons.
- Use **Compare EN/BN** to review English and Bangla SOP revisions side by side, or **Print SOP** for clean printable documentation.
- When editing inside **+ Edit / New Page**, toggle **Live Preview** before clicking **Publish Revision**.

## 2. Client-Wait Dual-Deadline SLA Pause Engine (`/production`)

1. Moving any deliverable into `client_review` automatically records `sla_paused_at` in UTC and pauses internal turnaround SLA consumption.
2. While paused on `client_review`, background SLA checks will not penalize internal editors or mark the cut overdue for client delay.
3. Moving the deliverable out of `client_review` (into `revisions` or back into editing) adds the waited duration into `sla_paused_seconds` and extends `due_at` automatically.

## 3. Timecode Review Studio & Revision Conversion (`/production` & `/portal`)

- Click **Review (N)** on any deliverable card (or **Pin Note** inside the Client Portal) to pin timestamped `MM:SS` feedback categorized by `Cut`, `Color`, `Sound`, `VFX`, or `Caption`.
- Active **Client Style Memory** rules appear directly inside the Review Studio header so reviewers stay aligned with client brand standards.
- Click **Convert Unresolved -> Revision Round** to batch unresolved timecoded notes into an official revision round (automatically applying the Contract Revision Overage Guard).

## 4. Workstation & Hardware Bookings (`/assets`)

- Reserve edit bays, cameras, and NAS sessions under **Resource Timeline & Conflict Guard**.
- The server enforces strict interval overlap validation and returns HTTP `409 Conflict` if another active booking overlaps the requested slot.

## 5. Deep Executive Analytics & Burn Rate (`/bi` & `/clients`)

- Filter `/bi` by date range (`7d`, `30d`, `90d`, `YTD`, `All`) and reporting currency (`BDT` or `USD`), and download `/bi/export.csv` for external finance review.
- Active retainers consuming `>= 85%` of `sold_hours` trigger **Over-Servicing Burn Alerts** in `/bi` and `/clients`.
- Editor Efficiency measures **Internal TAT** (excluding `sla_paused_seconds`) alongside **First-Pass Approval %**.

## 6. Agentic Bridge: Style Memory, Webhooks & 13 MCP Tools

- Manage institutional editing rules in `/clients` -> **Style Memory Bank**.
- **Frame.io / Review Webhook:** `POST /api/v1/webhooks/review` logs timecoded comments idempotently and supports `revision_requested` auto-transitions.
- **Slack Interactive Actions:** `POST /api/v1/webhooks/slack/actions` supports `sla_status`, `advance_stage`, and `remote_checkin`.
- **MCP Server (`/api/v1/mcp`):** Exposes 13 RBAC-scoped tools including `attach_deliverable_link`, `get_client_style_memory`, `append_client_style_memory`, `get_editor_availability`, `advance_deliverable_stage`, `log_review_comment`, and `get_analytics_summary`.
