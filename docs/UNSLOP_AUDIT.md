# StoryZenic Digital ERP — Unslop Audit & Treatment Report

**Reference Methodology:** `erkamyaman/unslop-anything` (`SKILL.md`, `tells.md`, `web.md`, `treatment.md`)  
**Scope:** `templates/*.html`, `static/css/brand.css`, `static/js/brand.js`

---

## 1. Automated Detector Scan Summary (`detect.js --platform web`)

- **Initial Scan (`30` files):** `65` raw pattern hits (`50` `placeholder-label`, `8` `tracked-caps-label`, `3` `hover-scale`, `1` `status-dot`, `1` `reduced-motion`, `1` `welcome-back`, `1` `default-font`).
- **Root-Cause Fixes Applied:**
  1. **Accessibility & Keyboard Floor (`brand.css`, `brand.js`):**
     - Added explicit `:focus-visible` `2px solid var(--brand-yellow)` outline across buttons, icon buttons, pills, tabs, nav links, and form controls.
     - Added explicit `aria-label` attributes on standalone search, command palette, and chatter controls in `brand.js` plus `hydrateFormA11y()` associating `.sz-field` `<label>` text with its `<input>`/`<select>`/`<textarea>` when explicit `for`/`id` is omitted.
     - Added global `@media (prefers-reduced-motion: reduce)` rule in `static/css/brand.css` disabling non-essential animations and transitions.
  2. **Motion Restraint (`brand.css`):**
     - Removed `transform: translateY(-1px)` hover lift (`hover-scale`) on `.sz-metric-card:hover`, `.br-iconbtn:hover`, `.br-pill:hover`, and `.br-btn:hover`; switched to crisp border/surface hover transitions and subtle `:active { transform: scale(0.99); }` press feedback.
  3. **Typography & Hierarchy (`brand.css`, `login.html`, `print_document.html`):**
     - Converted `.br-title`, `.br-sub`, and `.sz-kpi-lbl` from noisy tracked-uppercase (`letter-spacing: 0.14em; text-transform: uppercase`) to crisp sentence/title hierarchy while preserving StoryZenic's signature `.sz-eyebrow` pill strictly for brand headers.
     - Replaced generic `"Welcome back"` copy in `templates/login.html` with task-direct `"Sign in to StoryZenic ERP"`.
     - Paired `'Space Grotesk'` with `'Inter'` in `templates/print_document.html` (avoiding single-font `Inter` default).
  4. **Project Standing Context:** Created `.unslop-anything/chart.md` documenting StoryZenic brand tokens and accepted waivers.
