# SOP-06: Command Center, Zero-Hardcode Settings, Live Visual Website Builder & OAuth Gateway (EN)

1. **Executive Command Center (`/`):** Monitor real-time MRR, Deliverables, SLA Risk %, Editor Utilization %, Today's Office Attendance, Dual-Control Approvals, and Integration Health from one unified view.
2. **Customizable Widgets & Ctrl+K Palette:** Click **Customize Layout** on `/` to reorder or toggle visible widgets per user. Press `Ctrl+K` / `Cmd+K` anywhere to jump to modules, quick-create actions, or live records.
3. **Zero-Hardcode Module Settings:** Open the **Settings** button inside CRM, Production, Clients, Accounting, Payroll, Attendance, Helpdesk, or Assets to adjust SLA thresholds (e.g., 80% warning / 100% overdue), payout ceiling %, invoice prefixes, holidays, grace minutes, or priority SLAs in PostgreSQL without touching code.
4. **Custom Fields Engine:** Inside Module Settings, add typed custom fields (`text`, `number`, `url`, `date`, `boolean`) to Leads, Clients, Deliverables, Assets, or Tickets.
5. **Same-Server Public Website Hosting (`/site` & `storyzenic.com`):** The ERP serves `storyzenic.com` directly from `website_settings` while blocking all internal ERP paths on the public domain. Visit `/site` locally at any time to preview live.
6. **Live Visual Canvas Editor (`/website/editor`):** Edit and reorder all 10 sections (`Hero`, `Metrics`, `Portfolio`, `Creators`, `Services`, `Process`, `Testimonials`, `FAQ`, `CTA`, `Footer`) alongside live Desktop/Tablet/Mobile viewport toggles.
7. **Theme & Animation Studio:** Customize surface/accent hex colors, border radius, glass blur, scroll reveal presets (`fade-up`, `slide-in`, `scale-reveal`), duration/stagger, and sunray glow intensity in real time.
8. **Draft, Publish & 1-Click Rollback:** Save changes safely as a Draft, preview via `/site?preview=draft`, Publish live to create a numbered `website_revisions` snapshot, or roll back to any prior revision with one click.
9. **44-Provider Marketplace (`/integrations`):** Filter or search Messaging, Email/Calendar, Storage/Video, CRM/Forms, Website, Finance, and AI adapters.
10. **Live Browser OAuth2 Gateway:** Click **Connect [Provider]** on OAuth-capable integrations to run PKCE + CSRF `state` browser consent, store Fernet-encrypted `access_token`/`refresh_token`, and auto-refresh via `worker.py`.
