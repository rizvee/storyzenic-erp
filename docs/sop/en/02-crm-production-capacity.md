# SOP-02: CRM, Contracts, Production Pipeline & Team Capacity

1. **Purpose:** Convert creator/brand leads into versioned contracts and deposit invoices, execute video production through the 7-stage links-only pipeline with revision & SLA protection, and balance editor workload.
2. **When to use:** New sales inquiries, proposal creation, onboarding clients, tracking edits, approving extra revision rounds, and assigning weekly editor capacity.
3. **Prerequisites:** `BD`, `PM`, or `Owner` role for CRM/Contracts/Capacity; `Editor` role for assigned deliverable stage transitions.
4. **Step-by-step instructions:**
   1. In **CRM & Pipeline** (`/crm`), click **+ New Lead** and enter channel URL, service interest, and budget.
   2. Click **+ Proposal** on the lead, choose package/retainer terms, and save.
   3. Click **1-Click Convert → Contract & Invoice** to automatically create the Client, Contract v1, Project, Deposit Invoice (with balanced AR/Revenue journal), and pending BD Commission.
   4. In **Production Board** (`/production`), click **+ New Deliverable** and paste the Drive/Dropbox raw footage URL.
   5. Editors advance cards with 1 click (`→ Rough Cut`, `→ Sound & Color`, `→ Internal QC`, `→ Client Review`) and attach review URLs via **+ Link**.
   6. If a client requests revisions past `included_revisions`, an **Overage Flag** blocks further progress until the PM clicks **Approve (+Fee)**.
   7. Check **Team & Capacity** (`/capacity`) to view the 4-week heatmap and run **Find Best Match**.
5. **Visual/UI cues:** Yellow primary transition button for the next stage; amber `AT RISK` badge at 80% SLA; red `OVERDUE` badge at 100% SLA and red Overage Flag box.
6. **Expected result:** Deliverables move in <10 seconds without binary uploads; revision creep and overloaded editors are caught before delivery.
7. **Verification:** Confirm `asset_links` stores URLs only, `contract_versions` preserves v1 alongside v2, and `worker.py` flags 80%/100% SLA deliverables.
8. **Troubleshooting:** If a card won't leave `Revisions`, check for an unapproved Overage Flag and ask the PM to approve/waive it.
9. **Approval stop-points:** PM approval required on extra revision overage; Dual-Control approval required for retainer credit adjustments.
10. **Rollback/Recovery:** Add a corrective `contract_versions` row rather than editing old terms; move a deliverable back one stage and record a note in `deliverable_stages`.
