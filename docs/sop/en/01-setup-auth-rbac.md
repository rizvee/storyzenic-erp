# SOP-01: Foundation, Authentication, RBAC & Dual-Control Approvals

1. **Purpose:** Ensure every StoryZenic Digital team member signs in securely with role-scoped access and that sensitive financial or HR changes pass Dual-Control verification (`creator_id != approver_id`).
2. **When to use:** During onboarding, role permission updates, password resets, or approving pending bank/pay/void requests.
3. **Prerequisites:** Active StoryZenic Digital account (`@storyzenic.com`), Owner/Admin access for RBAC matrix changes.
4. **Step-by-step instructions:**
   1. Open the ERP login screen (`/login`) and enter your work email and password.
   2. Verify your role badge in the top-right header (`Owner / Admin`, `Accounts`, `Project Manager`, `Editor`, `Business Development`, or `Client`).
   3. Navigate to **Admin & Approvals** (`/admin`).
   4. To update bank/wallet payout details, fill the **Request Bank / Wallet Change** form and click **Submit for Approval**.
   5. Another authorized approver opens **Pending Approvals**, reviews the change, and clicks **Approve** or **Reject**.
   6. Owners can adjust module visibility per designation at **Access Rules Matrix** (`/admin/access`).
5. **Visual/UI cues:** Dark-mode shell with StoryZenic Yellow (`#facc15`) active tab/sidebar indicators and red notification count badge on the bell icon.
6. **Expected result:** Side navigation shows only modules granted to your designation; approved changes immediately write an immutable entry to `/audit`.
7. **Verification:** Log in as a second role (e.g., `editor@storyzenic.com`) and verify Finance/CRM links are absent and returning `403 Forbidden` if visited directly.
8. **Troubleshooting:** If you see `Account temporarily locked`, wait 5 minutes after 5 failed password attempts or ask the Owner to verify user status. If `Dual-control violation` appears, ask a second authorized user to approve.
9. **Approval stop-points:** Never allow a creator to approve their own bank, pay profile, bonus, punch correction, or invoice void request.
10. **Rollback/Recovery:** Revert accidental designation rule changes in `/admin/access`; review exact `old_data` and `new_data` snapshots in `/audit`.
