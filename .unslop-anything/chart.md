# Chart

Stack: Flask 3.1 + Jinja2 + Vanilla CSS/JS (`brand.css`, `brand.js`) + PostgreSQL 16 (`psycopg` v3)
Platforms: web
Visits: on

## Top tasks
1. Triage production deliverables, SLAs, and approvals from `/` (Command Center) and `/production`.
2. Manage CRM pipeline, multi-currency accounting, payroll, K40 attendance, and vendor POs across internal tabs.
3. Customize public `storyzenic.com` (`/website/editor` -> `/site`) and OAuth integrations (`/integrations`).

## Users and context
Internal agency team (Owner, Accounts, PM, Editors, BD) working on desktop/laptops throughout the workday (`Asia/Dhaka`), plus international Clients viewing `/portal` and `/site`.

## Brand
- Color: `#fff33e` dark yellow / `#8f7200` light contrast yellow on `#030406` / `#090b0f` obsidian dark surfaces (`story-zenic-website-v2-main` system).
- Type: `Space Grotesk` (headings/KPIs) paired with `Inter` (UI/tabular-nums tables) and system fallbacks.
- Keep: StoryZenic lockup SVGs (`story-zenic-lockup-dark.svg` / `light.svg`), left yellow accent bar on metric cards, subtle editorial eyebrow pill `.sz-eyebrow` on marketing/login headers.
- Style: storyzenic-studio, 2026-12-04

## Accepted
- `tracked-caps-label` on `.sz-eyebrow`: Signature StoryZenic brand pill on marketing/auth surfaces (`story-zenic-website-v2-main`).
- `status-dot` on `.sz-eyebrow-dot`: Only used as active live pulse inside status/health indicators; removed from static chrome where non-status.

## Off limits
- Existing CSRF tokens, form `name` attributes, RBAC decorators, and double-entry financial table contracts.
