"""Background worker loop for StoryZenic Digital ERP.

Handles:
1. Deliverable turnaround SLA checks (80% at_risk, 100% overdue)
2. Subscription 14-day renewal alerts
3. Device stale status (>30 min without sync -> amber/stale)
4. Monthly retainer draft invoice generation (idempotent per contract + month)
"""
from __future__ import annotations

from datetime import date, timedelta
from decimal import Decimal
import logging
import os
import time
import uuid

from dotenv import load_dotenv

from app.adapters import refresh_expiring_oauth_tokens
from app.audit import push_notification
from app.automation_engine import process_pending_automation_runs, trigger_automations
from app.db import db_cursor, init_pool, query_all, query_one
from app.settings_engine import get_setting
from app.utils import d2, d4, today_dhaka, utc_now

load_dotenv()
logging.basicConfig(level=logging.INFO, format="%(asctime)s [worker] %(levelname)s %(message)s")
logger = logging.getLogger("storyzenic.worker")


def run_sla_check() -> dict[str, int]:
    """Flag deliverables using dynamic module_settings SLA warning/overdue thresholds."""
    now = utc_now()
    warn_ratio = float(get_setting("production", "sla_warning_percent", 80)) / 100.0
    over_ratio = float(get_setting("production", "sla_overdue_percent", 100)) / 100.0
    at_risk_count = 0
    overdue_count = 0

    rows = query_all(
        """
        SELECT d.id, d.title, d.stage, d.sla_status, d.footage_received_at, d.due_at, d.sla_hours,
               d.sla_paused_at, COALESCE(d.sla_paused_seconds, 0) AS sla_paused_seconds, p.pm_id
        FROM deliverables d
        JOIN projects p ON p.id = d.project_id
        WHERE d.stage <> 'final_delivery'
        """
    )

    with db_cursor(commit=True) as cur:
        for r in rows:
            # RecReview Dual-Deadline SLA Pause: never penalize studio SLA while blocked on client_review
            paused_sec = float(r["sla_paused_seconds"] or 0)
            active_wait_sec = 0.0
            if r["stage"] == "client_review" and r["sla_paused_at"]:
                active_wait_sec = max(0.0, (now - r["sla_paused_at"]).total_seconds())
            effective_due = r["due_at"] + timedelta(seconds=active_wait_sec)
            total_sec = max(1.0, (effective_due - r["footage_received_at"]).total_seconds() - paused_sec - active_wait_sec)
            elapsed_sec = max(0.0, (now - r["footage_received_at"]).total_seconds() - paused_sec - active_wait_sec)
            ratio = elapsed_sec / total_sec
            new_status = r["sla_status"]

            if r["stage"] == "client_review" and r["sla_paused_at"]:
                new_status = "on_track" if ratio < warn_ratio else r["sla_status"]
            elif ratio >= over_ratio:
                new_status = "overdue"
            elif ratio >= warn_ratio:
                new_status = "at_risk"
            else:
                new_status = "on_track"

            if new_status != r["sla_status"]:
                cur.execute(
                    "UPDATE deliverables SET sla_status = %s, updated_at = (NOW() AT TIME ZONE 'UTC') WHERE id = %s",
                    (new_status, r["id"]),
                )
                if new_status in ("at_risk", "overdue"):
                    if new_status == "at_risk":
                        at_risk_count += 1
                    else:
                        overdue_count += 1
                    push_notification(
                        title=f"SLA {new_status.upper()}: {r['title']}",
                        body=f"Deliverable #{r['id']} reached {int(ratio * 100)}% of turnaround SLA.",
                        link=f"/production?highlight={r['id']}",
                        severity="danger" if new_status == "overdue" else "warn",
                        user_id=r["pm_id"],
                        role_code="pm" if not r["pm_id"] else None,
                        commit=False,
                    )
    return {"at_risk": at_risk_count, "overdue": overdue_count}


def run_device_health_check() -> int:
    """Mark attendance devices stale if >30 minutes since last_sync_at."""
    threshold = utc_now() - timedelta(minutes=30)
    with db_cursor(commit=True) as cur:
        cur.execute(
            """
            UPDATE devices
            SET status = 'stale'
            WHERE status = 'online' AND last_sync_at IS NOT NULL AND last_sync_at < %s
            """,
            (threshold,),
        )
        return cur.rowcount


def run_subscription_alerts() -> int:
    """Emit renewal notifications (once per vendor+date) for subscriptions renewing within auto_alert_days."""
    rows = query_all(
        """
        SELECT id, vendor_name, renewal_date, cost, currency, auto_alert_days
        FROM subscriptions
        WHERE status = 'active'
          AND renewal_date <= (CURRENT_DATE + (auto_alert_days || ' days')::interval)
        """
    )
    created = 0
    for s in rows:
        title = f"Subscription Renewal Due: {s['vendor_name']}"
        body = f"Renews {s['renewal_date']} ({s['currency']} {s['cost']})"
        existing = query_one(
            "SELECT id FROM notifications WHERE title = %s AND body = %s LIMIT 1",
            (title, body),
        )
        if not existing:
            push_notification(
                title=title,
                body=body,
                link="/accounting/subscriptions",
                severity="warn",
                role_code="accounts",
            )
            created += 1
    return created


def run_monthly_retainer_drafts(target_date: date | None = None) -> int:
    """Generate draft monthly retainer invoices awaiting Accounts review/send (idempotent per contract+month)."""
    d = target_date or today_dhaka()
    month_tag = d.strftime("%Y%m")
    contracts = query_all(
        """
        SELECT c.id AS contract_id, c.client_id, c.contract_code, c.title,
               cv.monthly_fee, cv.currency
        FROM contracts c
        JOIN contract_versions cv ON cv.contract_id = c.id AND cv.version_number = c.current_version
        WHERE c.status = 'active' AND cv.billing_type = 'retainer' AND cv.monthly_fee > 0
        """
    )
    created = 0
    for c in contracts:
        inv_num = f"RET-{month_tag}-{c['contract_id']}"
        if query_one("SELECT id FROM invoices WHERE invoice_number = %s", (inv_num,)):
            continue
        fx_row = query_one(
            "SELECT rate_to_bdt FROM fx_rates WHERE currency = %s ORDER BY effective_date DESC LIMIT 1",
            (c["currency"],),
        )
        fx = d4(fx_row["rate_to_bdt"]) if fx_row else Decimal("1.0000")
        amt = d2(c["monthly_fee"])
        amt_bdt = d2(amt * fx)
        with db_cursor(commit=True) as cur:
            cur.execute(
                """
                INSERT INTO invoices
                    (invoice_number, client_id, contract_id, milestone_type, currency,
                     subtotal, total_amount, fx_rate_to_bdt, total_bdt_invoice_date, issue_date, due_date, status)
                VALUES (%s, %s, %s, 'retainer', %s, %s, %s, %s, %s, %s, %s, 'draft')
                RETURNING id
                """,
                (inv_num, c["client_id"], c["contract_id"], c["currency"], amt, amt, fx, amt_bdt, d, d + timedelta(days=7)),
            )
            inv_id = cur.fetchone()["id"]
            cur.execute(
                "INSERT INTO invoice_lines (invoice_id, description, qty, unit_price, line_total) VALUES (%s, %s, 1, %s, %s)",
                (inv_id, f"Monthly Retainer ({month_tag}) — {c['title']}", amt, amt),
            )
        push_notification(
            title=f"Draft Retainer Invoice Ready: {inv_num}",
            body=f"{c['title']} ({c['currency']} {amt}) awaits Accounts review.",
            link="/accounting",
            severity="info",
            role_code="accounts",
        )
        created += 1
    return created


def run_overdue_invoice_automations() -> int:
    rows = query_all(
        """
        SELECT i.id, i.invoice_number, i.client_id, i.total_amount, i.currency, i.due_date, c.company_name
        FROM invoices i
        JOIN clients c ON c.id = i.client_id
        WHERE i.status IN ('sent', 'partial') AND i.due_date < CURRENT_DATE
        """
    )
    fired = 0
    for inv in rows:
        runs = trigger_automations(
            "invoice.overdue",
            {
                "entity_type": "invoice",
                "entity_id": inv["id"],
                "invoice_id": inv["id"],
                "invoice_number": inv["invoice_number"],
                "client_name": inv["company_name"],
                "total_amount": float(inv["total_amount"]),
                "currency": inv["currency"],
                "due_date": str(inv["due_date"]),
            },
            idempotency_key_base=f"inv.overdue:{inv['id']}:{inv['due_date']}",
        )
        fired += len(runs)
    return fired


def run_once() -> None:
    sla = run_sla_check()
    stale = run_device_health_check()
    subs = run_subscription_alerts()
    rets = run_monthly_retainer_drafts()
    inv_auto = run_overdue_invoice_automations()
    auto_q = process_pending_automation_runs()
    oauth_ref = refresh_expiring_oauth_tokens()
    logger.info("Worker tick complete: sla=%s, stale_devices=%s, sub_alerts=%s, retainer_drafts=%s, overdue_auto=%s, auto_q=%s, oauth_ref=%s", sla, stale, subs, rets, inv_auto, auto_q, oauth_ref)


HEARTBEAT_FILE = os.environ.get("WORKER_HEARTBEAT_FILE", "/tmp/worker_healthy")


def write_heartbeat() -> None:
    """Touch the liveness file after each successful tick (consumed by the Docker healthcheck)."""
    try:
        with open(HEARTBEAT_FILE, "w", encoding="utf-8") as fh:
            fh.write(str(time.time()))
    except OSError as exc:  # pragma: no cover - fs failure only
        logger.warning("Could not write worker heartbeat: %s", exc)


def main() -> None:
    from app import create_app

    app = create_app()
    poll_sec = int(os.environ.get("WORKER_POLL_SECONDS", "60"))
    logger.info("Starting StoryZenic Digital background worker (interval=%ss)", poll_sec)
    while True:
        try:
            with app.app_context():
                run_once()
            write_heartbeat()
        except Exception as exc:
            logger.exception("Worker tick failed: %s", exc)
        time.sleep(poll_sec)


if __name__ == "__main__":
    main()
