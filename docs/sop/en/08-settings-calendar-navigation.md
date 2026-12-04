# SOP-08: Global Navigation, Unified Settings Hub & Master Calendar

> **Purpose:** Standardize studio navigation shortcuts, centralized `/settings` governance, sub-module tab workflows, and Master Calendar (`/calendar`) scheduling across Asia/Dhaka studio operations.

---

## 1. Global Navigation & Topbar Shell

- **Single Command Search (`Ctrl+K` / `⌘K`):** Jump to any module or live CRM/Client/Deliverable/Invoice record from the topbar pill.
- **Dynamic Breadcrumb & Studio Clock:** Shows active group hierarchy alongside live **Asia/Dhaka (`BST`)** studio time.
- **Quick Create (`+ New`):** Role-filtered topbar menu to create Leads, Deliverables, Invoices, Calendar Events, Support Tickets, or Remote Check-Ins in one click.
- **Interactive Alerts Bell:** Combines unread `@mentions`, pending **Dual-Control Approvals**, and **SLA At-Risk/Overdue** items.
- **Collapsible Sidebar Accordions:** Groups (**Core**, **Operations**, **Finance & People**, **Growth & Web**, **System**) remember collapsed state per user browser, with **Settings Hub** pinned at the bottom.

## 2. Unified Settings Hub (`/settings`)

- Restricted to **Owner**, **Accounts**, and **Project Managers** (strictly `403 Forbidden` for Editor/BD/Client roles).
- **Organization & Branding:** Update company name, Dhaka legal address, domains, currencies, and default invoice instructions.
- **Module Configurations:** Live PostgreSQL-backed policy editor for CRM, Production SLA, Accounting/FX, Payroll Tax Slabs, Attendance Shifts, Helpdesk, Assets, and Portal.
- **Custom Fields Studio:** Add text, number, dropdown, date, URL, or boolean fields on Leads, Clients, Contracts, Projects, Deliverables, Assets, and Tickets without code edits.
- **Backup & Config Export:** Download `/settings/export.json`, `/bi/export.csv`, or `/calendar/export.ics`.

## 3. Master Studio Calendar (`/calendar`)

- Aggregates **Custom Studio Events**, **Deliverable SLA Deadlines**, **CRM Follow-ups**, **Workstation Bookings**, **Leaves & Friday Weekly Holidays**, and **Invoice/Subscription Renewals**.
- **Strict Role Filtering:** Editors see only assigned cuts, bookings, and team holidays (never confidential financial/invoice due dates).
- **Views & ICS Feeds:** Switch between **Month Grid**, **Week Grid**, **Day Schedule**, and **Upcoming Agenda**; download `.ics` or generate a tokenized feed URL compatible with Google/Apple Calendar.
