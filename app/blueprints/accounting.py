"""Multi-Currency Double-Entry Accounting, Invoicing, FX Gain/Loss, Subscriptions & Project Profitability."""
from __future__ import annotations

from datetime import date, timedelta
from decimal import Decimal
import uuid

from flask import Blueprint, g, jsonify, render_template, request

from app.approvals import create_approval_request
from app.audit import log_audit, push_notification
from app.db import db_cursor, query_all, query_one
from app.rbac import require_module
from app.settings_engine import get_setting
from app.utils import d2, d4, is_valid_external_link

accounting_bp = Blueprint("accounting", __name__)

CHANNEL_ACCOUNT_CODE = {
    "Wise": "1020",
    "Payoneer": "1030",
    "Stripe": "1020",
    "Bank": "1010",
    "bKash": "1010",
    "Cash": "1010",
}


def post_balanced_journal(
    cur,
    entry_date: date,
    reference_type: str,
    reference_id: int | None,
    description: str,
    lines: list[dict],
    created_by: int | None,
    reversed_entry_id: int | None = None,
) -> int:
    """Insert a balanced journal_entry + journal_lines; raises ValueError if SUM(debit) != SUM(credit)."""
    total_dr = sum(d2(l.get("debit_bdt", 0)) for l in lines)
    total_cr = sum(d2(l.get("credit_bdt", 0)) for l in lines)
    if total_dr <= Decimal("0.00") or total_dr != total_cr:
        raise ValueError(f"Unbalanced journal entry: DR={total_dr} vs CR={total_cr}")
    cur.execute(
        "SELECT period_key FROM accounting_periods WHERE status = 'closed' AND %s BETWEEN start_date AND end_date LIMIT 1",
        (entry_date,),
    )
    closed_p = cur.fetchone()
    if closed_p:
        raise ValueError(f"Fiscal period '{closed_p['period_key']}' is closed; journal posting is locked.")

    je_num = f"JE-{date.today().strftime('%Y%m%d')}-{uuid.uuid4().hex[:6].upper()}"
    cur.execute(
        """
        INSERT INTO journal_entries (entry_number, entry_date, reference_type, reference_id, description, created_by, reversed_entry_id)
        VALUES (%s, %s, %s, %s, %s, %s, %s)
        RETURNING id
        """,
        (je_num, entry_date, reference_type, reference_id, description, created_by, reversed_entry_id),
    )
    je_id = cur.fetchone()["id"]
    for l in lines:
        dr = d2(l.get("debit_bdt", 0))
        cr = d2(l.get("credit_bdt", 0))
        if dr == Decimal("0.00") and cr == Decimal("0.00"):
            continue
        cur.execute(
            """
            INSERT INTO journal_lines (journal_entry_id, account_id, debit_bdt, credit_bdt, currency, amount_fx, fx_rate, memo)
            VALUES (%s, %s, %s, %s, %s, %s, %s, %s)
            """,
            (
                je_id,
                l["account_id"],
                dr,
                cr,
                l.get("currency", "BDT"),
                d2(l.get("amount_fx", dr or cr)),
                d4(l.get("fx_rate", 1)),
                l.get("memo", ""),
            ),
        )
    return je_id


def execute_invoice_void(cur, invoice_id: int, approver_id: int, reason: str) -> None:
    """Void an invoice (never delete) and post an equal-and-opposite reversing journal entry."""
    cur.execute("SELECT * FROM invoices WHERE id = %s FOR UPDATE", (invoice_id,))
    inv = cur.fetchone()
    if not inv:
        raise ValueError("Invoice not found")
    if inv["status"] == "voided":
        return
    cur.execute("SELECT COUNT(*) AS c FROM payments WHERE invoice_id = %s AND status = 'posted'", (invoice_id,))
    if int(cur.fetchone()["c"] or 0) > 0:
        raise ValueError("Cannot void invoice with posted payments; issue a credit note or refund instead.")

    rev_je_id = None
    if inv["journal_entry_id"]:
        cur.execute("SELECT * FROM journal_lines WHERE journal_entry_id = %s", (inv["journal_entry_id"],))
        orig_lines = cur.fetchall()
        if orig_lines:
            rev_lines = [
                {
                    "account_id": ol["account_id"],
                    "debit_bdt": ol["credit_bdt"],
                    "credit_bdt": ol["debit_bdt"],
                    "currency": ol["currency"],
                    "amount_fx": ol["amount_fx"],
                    "fx_rate": ol["fx_rate"],
                    "memo": f"Reversal of {inv['invoice_number']}: {reason}",
                }
                for ol in orig_lines
            ]
            rev_je_id = post_balanced_journal(
                cur,
                date.today(),
                "invoice_void",
                invoice_id,
                f"Void reversal for {inv['invoice_number']} ({reason})",
                rev_lines,
                approver_id,
                reversed_entry_id=inv["journal_entry_id"],
            )

    cur.execute(
        """
        UPDATE invoices
        SET status = 'voided', void_reason = %s, voided_by = %s, voided_at = (NOW() AT TIME ZONE 'UTC')
        WHERE id = %s
        """,
        (reason, approver_id, invoice_id),
    )


def compute_trial_balance() -> dict:
    rows = query_all(
        """
        SELECT a.id, a.code, a.name, a.account_type,
               COALESCE(SUM(jl.debit_bdt), 0) AS total_debit,
               COALESCE(SUM(jl.credit_bdt), 0) AS total_credit
        FROM accounts a
        LEFT JOIN journal_lines jl ON jl.account_id = a.id
        LEFT JOIN journal_entries je ON je.id = jl.journal_entry_id AND je.status = 'posted'
        GROUP BY a.id, a.code, a.name, a.account_type
        ORDER BY a.code
        """
    )
    total_dr = sum(d2(r["total_debit"]) for r in rows)
    total_cr = sum(d2(r["total_credit"]) for r in rows)
    return {
        "accounts": rows,
        "total_debit": str(total_dr),
        "total_credit": str(total_cr),
        "difference": str(d2(total_dr - total_cr)),
    }


@accounting_bp.route("/accounting")
@require_module("accounting", "view")
def accounting_home():
    invoices = query_all(
        """
        SELECT i.*, c.company_name AS client_name,
               COALESCE((SELECT SUM(p.amount_received_fx) FROM payments p WHERE p.invoice_id = i.id AND p.status = 'posted'), 0) AS paid_fx
        FROM invoices i
        JOIN clients c ON c.id = i.client_id
        ORDER BY i.id DESC
        """
    )
    payments = query_all(
        """
        SELECT p.*, i.invoice_number, c.company_name AS client_name
        FROM payments p
        JOIN invoices i ON i.id = p.invoice_id
        JOIN clients c ON c.id = i.client_id
        ORDER BY p.id DESC
        """
    )
    expenses = query_all(
        """
        SELECT e.*, p.title AS project_title
        FROM expenses e
        LEFT JOIN projects p ON p.id = e.project_id
        ORDER BY e.id DESC
        """
    )
    tb = compute_trial_balance()
    fx_rates = query_all(
        "SELECT DISTINCT ON (currency) currency, rate_to_bdt, effective_date FROM fx_rates ORDER BY currency, effective_date DESC"
    )
    clients = query_all("SELECT id, company_name, billing_currency FROM clients ORDER BY company_name")
    projects = query_all("SELECT id, title, client_id, currency FROM projects ORDER BY id DESC")
    profitability = query_all(
        """
        SELECT p.id, p.title, c.company_name,
               COALESCE((SELECT SUM(i.total_bdt_invoice_date) FROM invoices i WHERE i.project_id = p.id AND i.status <> 'voided'), 0) AS revenue_bdt,
               COALESCE((SELECT SUM(pi.amount_bdt) FROM pay_items pi WHERE pi.project_id = p.id AND pi.status <> 'voided' AND pi.source_type IN ('project','bonus')), 0) AS editor_pay_bdt,
               COALESCE((SELECT SUM(ex.amount_bdt) FROM expenses ex WHERE ex.project_id = p.id AND ex.status IN ('approved','paid')), 0) AS direct_exp_bdt
        FROM projects p
        JOIN clients c ON c.id = p.client_id
        ORDER BY p.id DESC
        """
    )
    journal_entries = query_all(
        """
        SELECT je.*, COALESCE(SUM(jl.debit_bdt), 0) AS total_bdt
        FROM journal_entries je
        LEFT JOIN journal_lines jl ON jl.journal_entry_id = je.id
        GROUP BY je.id
        ORDER BY je.id DESC
        LIMIT 100
        """
    )
    return render_template(
        "accounting.html",
        invoices=invoices,
        payments=payments,
        expenses=expenses,
        tb=tb,
        fx_rates=fx_rates,
        clients=clients,
        projects=projects,
        profitability=profitability,
        journal_entries=journal_entries,
    )


@accounting_bp.route("/accounting/api/fx-rates", methods=["POST"])
@require_module("accounting", "edit")
def api_set_fx_rate():
    data = request.get_json(silent=True) or {}
    curr = data.get("currency", "USD")
    rate = d4(data.get("rate_to_bdt"))
    eff_date = data.get("effective_date") or date.today().isoformat()
    if curr not in ("USD", "EUR", "GBP", "BDT") or rate <= 0:
        return jsonify({"error": "Valid currency and positive rate required"}), 400
    with db_cursor(commit=True) as cur:
        cur.execute(
            """
            INSERT INTO fx_rates (currency, rate_to_bdt, effective_date, source, created_by)
            VALUES (%s, %s, %s, 'manual', %s)
            ON CONFLICT (currency, effective_date) DO UPDATE SET rate_to_bdt = EXCLUDED.rate_to_bdt
            """,
            (curr, rate, eff_date, g.current_user["id"]),
        )
    log_audit("fx_rate_updated", "fx_rate", curr, new_data={"rate_to_bdt": str(rate), "effective_date": eff_date})
    return jsonify({"ok": True})


@accounting_bp.route("/accounting/api/invoices", methods=["POST"])
@require_module("accounting", "create")
def api_create_invoice():
    data = request.get_json(silent=True) or {}
    client_id = data.get("client_id")
    if not query_one("SELECT id FROM clients WHERE id = %s", (client_id,)):
        return jsonify({"error": "Client not found"}), 404

    currency = data.get("currency") or get_setting("accounting", "default_currency", "USD")
    issue_date_str = data.get("issue_date") or date.today().isoformat()
    issue_dt = date.fromisoformat(issue_date_str)
    due_dt = date.fromisoformat(data["due_date"]) if data.get("due_date") else (issue_dt + timedelta(days=int(get_setting("clients", "default_payment_terms_days", 7))))
    fx_rate = data.get("fx_rate_to_bdt")
    if fx_rate is None:
        fx_row = query_one(
            "SELECT rate_to_bdt FROM fx_rates WHERE currency = %s AND effective_date <= %s ORDER BY effective_date DESC LIMIT 1",
            (currency, issue_dt),
        )
        fx_rate = fx_row["rate_to_bdt"] if fx_row else 1
    fx_rate_d = d4(fx_rate)

    lines = data.get("lines") or [{"description": data.get("description") or "Video Production Services", "qty": 1, "unit_price": data.get("total_amount", 1000)}]
    total_fx = sum(d2(l.get("qty", 1)) * d2(l.get("unit_price", 0)) for l in lines)
    if total_fx <= Decimal("0.00"):
        return jsonify({"error": "Invoice total must be positive"}), 400
    total_bdt = d2(total_fx * fx_rate_d)
    milestone_type = data.get("milestone_type", "one_off")
    prefix = (get_setting("accounting", "invoice_prefix", "INV") or "INV").strip()
    inv_num = f"{prefix}-{issue_dt.strftime('%Y%m')}-{uuid.uuid4().hex[:5].upper()}"

    ar_acc = query_one("SELECT id FROM accounts WHERE code = '1100'")
    rev_code = "4000" if milestone_type == "retainer" else "4010"
    rev_acc = query_one("SELECT id FROM accounts WHERE code = %s", (rev_code,))

    with db_cursor(commit=True) as cur:
        cur.execute(
            """
            INSERT INTO invoices
                (invoice_number, client_id, contract_id, project_id, milestone_type, currency,
                 subtotal, total_amount, fx_rate_to_bdt, total_bdt_invoice_date, issue_date, due_date, status, created_by)
            VALUES (%s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, 'sent', %s)
            RETURNING *
            """,
            (
                inv_num,
                client_id,
                data.get("contract_id") or None,
                data.get("project_id") or None,
                milestone_type,
                currency,
                total_fx,
                total_fx,
                fx_rate_d,
                total_bdt,
                issue_dt,
                due_dt,
                g.current_user["id"],
            ),
        )
        inv = cur.fetchone()
        for l in lines:
            qty = d2(l.get("qty", 1))
            up = d2(l.get("unit_price", 0))
            cur.execute(
                "INSERT INTO invoice_lines (invoice_id, description, qty, unit_price, line_total) VALUES (%s, %s, %s, %s, %s)",
                (inv["id"], l.get("description", "Service"), qty, up, d2(qty * up)),
            )

        je_id = post_balanced_journal(
            cur,
            issue_dt,
            "invoice",
            inv["id"],
            f"Invoice {inv_num} issued ({currency} {total_fx} @ {fx_rate_d})",
            [
                {"account_id": ar_acc["id"], "debit_bdt": total_bdt, "credit_bdt": 0, "currency": currency, "amount_fx": total_fx, "fx_rate": fx_rate_d, "memo": f"AR {inv_num}"},
                {"account_id": rev_acc["id"], "debit_bdt": 0, "credit_bdt": total_bdt, "currency": currency, "amount_fx": total_fx, "fx_rate": fx_rate_d, "memo": f"Revenue {inv_num}"},
            ],
            g.current_user["id"],
        )
        cur.execute("UPDATE invoices SET journal_entry_id = %s WHERE id = %s", (je_id, inv["id"]))
        inv["journal_entry_id"] = je_id

    log_audit("invoice_created", "invoice", inv["id"], new_data={"invoice_number": inv_num, "total_fx": str(total_fx), "total_bdt": str(total_bdt)})
    return jsonify({"ok": True, "invoice": inv}), 201


@accounting_bp.route("/accounting/api/invoices/<int:invoice_id>/pay", methods=["POST"])
@require_module("accounting", "edit")
def api_settle_invoice(invoice_id: int):
    """Settle invoice with row-level lock, overpayment guard, gateway fee & exact FX Gain/Loss."""
    data = request.get_json(silent=True) or {}
    channel = data.get("channel", "Wise")
    if channel not in CHANNEL_ACCOUNT_CODE:
        return jsonify({"error": "Invalid payment channel"}), 400

    pay_date = date.fromisoformat(data.get("payment_date") or date.today().isoformat())
    fee_bdt = d2(data.get("gateway_fee_bdt", 0))
    actual_bdt = d2(data.get("actual_bdt_received"))
    if actual_bdt <= Decimal("0.00") or fee_bdt < Decimal("0.00"):
        return jsonify({"error": "actual_bdt_received must be positive and gateway_fee_bdt non-negative"}), 400

    cash_acc = query_one("SELECT id FROM accounts WHERE code = %s", (CHANNEL_ACCOUNT_CODE[channel],))
    ar_acc = query_one("SELECT id FROM accounts WHERE code = '1100'")
    fee_acc = query_one("SELECT id FROM accounts WHERE code = '5200'")
    fx_gain_acc = query_one("SELECT id FROM accounts WHERE code = '4200'")
    fx_loss_acc = query_one("SELECT id FROM accounts WHERE code = '5300'")

    with db_cursor(commit=True) as cur:
        cur.execute("SELECT * FROM invoices WHERE id = %s FOR UPDATE", (invoice_id,))
        inv = cur.fetchone()
        if not inv:
            return jsonify({"error": "Invoice not found"}), 404
        if inv["status"] in ("paid", "voided"):
            return jsonify({"error": f"Cannot settle invoice in status '{inv['status']}'"}), 409

        cur.execute(
            "SELECT COALESCE(SUM(amount_received_fx), 0) AS fx FROM payments WHERE invoice_id = %s AND status = 'posted'",
            (invoice_id,),
        )
        prev_paid_fx = d2(cur.fetchone()["fx"])
        remaining_fx = d2(d2(inv["total_amount"]) - prev_paid_fx)
        amount_fx = d2(data.get("amount_received_fx") or remaining_fx)
        if amount_fx <= Decimal("0.00"):
            return jsonify({"error": "amount_received_fx must be positive"}), 400

        total_paid_fx = d2(prev_paid_fx + amount_fx)
        if total_paid_fx > d2(inv["total_amount"]):
            return jsonify({
                "error": f"Overpayment rejected: remaining invoice balance is {remaining_fx} {inv['currency']}",
                "remaining_fx": str(remaining_fx),
            }), 400

        # Exact AR relief: on final settlement, relieve exact remaining posted AR from journal_lines
        if total_paid_fx == d2(inv["total_amount"]):
            cur.execute(
                """
                SELECT COALESCE(SUM(jl.credit_bdt), 0) AS ar_relieved
                FROM payments p
                JOIN journal_lines jl ON jl.journal_entry_id = p.journal_entry_id
                WHERE p.invoice_id = %s AND p.status = 'posted' AND jl.account_id = %s
                """,
                (invoice_id, ar_acc["id"]),
            )
            prev_ar_relieved = d2(cur.fetchone()["ar_relieved"])
            ar_relief_bdt = d2(d2(inv["total_bdt_invoice_date"]) - prev_ar_relieved)
        else:
            ar_relief_bdt = d2(amount_fx * d4(inv["fx_rate_to_bdt"]))

        gross_settlement_bdt = d2(actual_bdt + fee_bdt)
        fx_diff = d2(gross_settlement_bdt - ar_relief_bdt)  # >0 => FX Gain, <0 => FX Loss

        j_lines = [
            {"account_id": cash_acc["id"], "debit_bdt": actual_bdt, "credit_bdt": 0, "currency": "BDT", "amount_fx": actual_bdt, "fx_rate": 1, "memo": f"{channel} settlement {inv['invoice_number']}"},
            {"account_id": ar_acc["id"], "debit_bdt": 0, "credit_bdt": ar_relief_bdt, "currency": inv["currency"], "amount_fx": amount_fx, "fx_rate": inv["fx_rate_to_bdt"], "memo": f"AR relief {inv['invoice_number']}"},
        ]
        if fee_bdt > Decimal("0.00"):
            j_lines.append({"account_id": fee_acc["id"], "debit_bdt": fee_bdt, "credit_bdt": 0, "currency": "BDT", "amount_fx": fee_bdt, "fx_rate": 1, "memo": f"{channel} gateway fee"})
        if fx_diff > Decimal("0.00"):
            j_lines.append({"account_id": fx_gain_acc["id"], "debit_bdt": 0, "credit_bdt": fx_diff, "currency": "BDT", "amount_fx": fx_diff, "fx_rate": 1, "memo": f"FX Gain on {inv['invoice_number']}"})
        elif fx_diff < Decimal("0.00"):
            j_lines.append({"account_id": fx_loss_acc["id"], "debit_bdt": abs(fx_diff), "credit_bdt": 0, "currency": "BDT", "amount_fx": abs(fx_diff), "fx_rate": 1, "memo": f"FX Loss on {inv['invoice_number']}"})

        new_inv_status = "paid" if total_paid_fx >= d2(inv["total_amount"]) else "partial"

        je_id = post_balanced_journal(
            cur,
            pay_date,
            "payment",
            invoice_id,
            f"Payment for {inv['invoice_number']} via {channel} (FX diff: {fx_diff} BDT)",
            j_lines,
            g.current_user["id"],
        )
        cur.execute(
            """
            INSERT INTO payments
                (invoice_id, payment_date, channel, currency_received, amount_received_fx,
                 actual_bdt_received, gateway_fee_bdt, fx_gain_loss_bdt, reference_code, journal_entry_id, created_by)
            VALUES (%s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s)
            RETURNING *
            """,
            (
                invoice_id, pay_date, channel, inv["currency"], amount_fx,
                actual_bdt, fee_bdt, fx_diff, (data.get("reference_code") or "").strip(), je_id, g.current_user["id"],
            ),
        )
        payment = cur.fetchone()
        cur.execute("UPDATE invoices SET status = %s WHERE id = %s", (new_inv_status, invoice_id))
        if new_inv_status == "paid":
            cur.execute(
                "UPDATE commissions SET status = 'earned', earned_at = (NOW() AT TIME ZONE 'UTC') WHERE invoice_id = %s AND status = 'pending'",
                (invoice_id,),
            )

    log_audit("invoice_settled", "payment", payment["id"], new_data={"invoice_id": invoice_id, "actual_bdt": str(actual_bdt), "fx_gain_loss_bdt": str(fx_diff)})
    return jsonify({"ok": True, "payment": payment, "invoice_status": new_inv_status, "fx_gain_loss_bdt": str(fx_diff)}), 201


@accounting_bp.route("/accounting/api/invoices/<int:invoice_id>/void-request", methods=["POST"])
@require_module("accounting", "edit")
def api_void_invoice_request(invoice_id: int):
    """Voiding an invoice requires Dual-Control approval (creator_id != approver_id)."""
    inv = query_one("SELECT * FROM invoices WHERE id = %s", (invoice_id,))
    if not inv:
        return jsonify({"error": "Invoice not found"}), 404
    if inv["status"] == "voided":
        return jsonify({"error": "Invoice already voided"}), 409
    paid_cnt = query_one("SELECT COUNT(*) AS c FROM payments WHERE invoice_id = %s AND status = 'posted'", (invoice_id,))
    if paid_cnt and int(paid_cnt["c"] or 0) > 0:
        return jsonify({"error": "Cannot void invoice with posted payments; issue a credit note or refund instead."}), 409
    data = request.get_json(silent=True) or {}
    reason = (data.get("reason") or "").strip()
    if not reason:
        return jsonify({"error": "Void reason is mandatory"}), 400

    approval_id = create_approval_request(
        entity_type="invoice_void",
        entity_id=invoice_id,
        action_type="void_invoice",
        payload={"invoice_number": inv["invoice_number"], "reason": reason},
        reason=reason,
        creator_id=g.current_user["id"],
    )
    return jsonify({"ok": True, "approval_id": approval_id, "status": "pending"}), 201


@accounting_bp.route("/accounting/api/trial-balance", methods=["GET"])
@require_module("accounting", "view")
def api_trial_balance():
    return jsonify(compute_trial_balance())


@accounting_bp.route("/accounting/api/ledger/<int:account_id>", methods=["GET"])
@require_module("accounting", "view")
def api_account_ledger(account_id: int):
    acc = query_one("SELECT * FROM accounts WHERE id = %s", (account_id,))
    if not acc:
        return jsonify({"error": "Account not found"}), 404
    lines = query_all(
        """
        SELECT je.entry_number, je.entry_date, je.description, je.reference_type,
               jl.debit_bdt, jl.credit_bdt, jl.currency, jl.amount_fx, jl.memo
        FROM journal_lines jl
        JOIN journal_entries je ON je.id = jl.journal_entry_id
        WHERE jl.account_id = %s AND je.status = 'posted'
        ORDER BY je.entry_date ASC, jl.id ASC
        """,
        (account_id,),
    )
    return jsonify({"account": acc, "lines": lines})


@accounting_bp.route("/accounting/api/expenses", methods=["POST"])
@require_module("accounting", "create")
def api_create_expense():
    data = request.get_json(silent=True) or {}
    category = (data.get("category") or "General").strip()
    desc = (data.get("description") or "").strip()
    receipt_url = (data.get("receipt_url") or "").strip()
    if receipt_url and not is_valid_external_link(receipt_url):
        return jsonify({"error": "receipt_url must be a valid http/https link"}), 400
    curr = data.get("currency", "BDT")
    amt = d2(data.get("amount"))
    if amt <= 0 or not desc:
        return jsonify({"error": "description and positive amount required"}), 400
    fx_row = query_one("SELECT rate_to_bdt FROM fx_rates WHERE currency = %s ORDER BY effective_date DESC LIMIT 1", (curr,))
    fx_rate = d4(fx_row["rate_to_bdt"]) if fx_row else Decimal("1.0000")
    amt_bdt = d2(amt * fx_rate)

    exp_acc = query_one("SELECT id FROM accounts WHERE code = '5400'")
    cash_acc = query_one("SELECT id FROM accounts WHERE code = '1010'")

    with db_cursor(commit=True) as cur:
        je_id = post_balanced_journal(
            cur,
            date.today(),
            "expense",
            None,
            f"Expense: {category} — {desc}",
            [
                {"account_id": exp_acc["id"], "debit_bdt": amt_bdt, "credit_bdt": 0, "currency": curr, "amount_fx": amt, "fx_rate": fx_rate, "memo": desc},
                {"account_id": cash_acc["id"], "debit_bdt": 0, "credit_bdt": amt_bdt, "currency": curr, "amount_fx": amt, "fx_rate": fx_rate, "memo": desc},
            ],
            g.current_user["id"],
        )
        cur.execute(
            """
            INSERT INTO expenses (category, description, currency, amount, fx_rate_to_bdt, amount_bdt, receipt_url, project_id, status, creator_id, journal_entry_id)
            VALUES (%s, %s, %s, %s, %s, %s, %s, %s, 'paid', %s, %s)
            RETURNING *
            """,
            (category, desc, curr, amt, fx_rate, amt_bdt, receipt_url, data.get("project_id") or None, g.current_user["id"], je_id),
        )
        exp = cur.fetchone()
    log_audit("expense_recorded", "expense", exp["id"], new_data={"amount_bdt": str(amt_bdt), "category": category})
    return jsonify({"ok": True, "expense": exp}), 201


@accounting_bp.route("/accounting/subscriptions")
@require_module("subscriptions", "view")
def subscriptions_view():
    subs = query_all(
        """
        SELECT s.*, e.full_name AS owner_name, a.name AS account_name,
               (s.renewal_date - CURRENT_DATE) AS days_until_renewal
        FROM subscriptions s
        LEFT JOIN employees e ON e.id = s.owner_employee_id
        LEFT JOIN accounts a ON a.id = s.payment_account_id
        ORDER BY s.renewal_date ASC, s.vendor_name ASC
        """
    )
    alerts = [s for s in subs if s["status"] == "active" and s["days_until_renewal"] <= s["auto_alert_days"]]
    return render_template("subscriptions.html", subs=subs, alerts=alerts)


@accounting_bp.route("/accounting/api/subscriptions/<int:sub_id>/pay", methods=["POST"])
@require_module("subscriptions", "edit")
def api_pay_subscription(sub_id: int):
    sub = query_one("SELECT * FROM subscriptions WHERE id = %s", (sub_id,))
    if not sub:
        return jsonify({"error": "Subscription not found"}), 404
    fx_row = query_one("SELECT rate_to_bdt FROM fx_rates WHERE currency = %s ORDER BY effective_date DESC LIMIT 1", (sub["currency"],))
    fx_rate = d4(fx_row["rate_to_bdt"]) if fx_row else Decimal("1.0000")
    amt_bdt = d2(d2(sub["cost"]) * fx_rate)

    exp_acc = query_one("SELECT id FROM accounts WHERE code = '5100'")
    pay_acc_id = sub["payment_account_id"] or query_one("SELECT id FROM accounts WHERE code = '1020'")["id"]
    delta_days = 365 if sub["billing_cycle"] == "yearly" else 30

    with db_cursor(commit=True) as cur:
        je_id = post_balanced_journal(
            cur,
            date.today(),
            "subscription",
            sub_id,
            f"Subscription renewal: {sub['vendor_name']}",
            [
                {"account_id": exp_acc["id"], "debit_bdt": amt_bdt, "credit_bdt": 0, "currency": sub["currency"], "amount_fx": sub["cost"], "fx_rate": fx_rate, "memo": sub["vendor_name"]},
                {"account_id": pay_acc_id, "debit_bdt": 0, "credit_bdt": amt_bdt, "currency": sub["currency"], "amount_fx": sub["cost"], "fx_rate": fx_rate, "memo": sub["vendor_name"]},
            ],
            g.current_user["id"],
        )
        cur.execute(
            "UPDATE subscriptions SET last_paid_at = (NOW() AT TIME ZONE 'UTC'), renewal_date = renewal_date + (%s || ' days')::interval WHERE id = %s",
            (delta_days, sub_id),
        )
    log_audit("subscription_paid", "subscription", sub_id, new_data={"amount_bdt": str(amt_bdt), "je_id": je_id})
    return jsonify({"ok": True, "journal_entry_id": je_id})


@accounting_bp.route("/accounting/api/periods", methods=["GET", "POST"])
@require_module("accounting", "approve")
def api_accounting_periods():
    if request.method == "GET":
        return jsonify({"ok": True, "periods": query_all("SELECT * FROM accounting_periods ORDER BY start_date DESC")})
    data = request.get_json(silent=True) or {}
    period_key = (data.get("period_key") or "").strip()
    start_date = (data.get("start_date") or "").strip()
    end_date = (data.get("end_date") or "").strip()
    status = (data.get("status") or "open").strip()
    if status not in ("open", "closed") or not period_key or not start_date or not end_date:
        return jsonify({"error": "period_key, start_date, end_date, and valid status required"}), 400
    with db_cursor(commit=True) as cur:
        cur.execute(
            """
            INSERT INTO accounting_periods (period_key, fiscal_year, start_date, end_date, status, closed_by, closed_at)
            VALUES (%s, %s, %s, %s, %s, %s, CASE WHEN %s = 'closed' THEN (NOW() AT TIME ZONE 'UTC') ELSE NULL END)
            ON CONFLICT (period_key) DO UPDATE SET
                status = EXCLUDED.status,
                closed_by = CASE WHEN EXCLUDED.status = 'closed' THEN EXCLUDED.closed_by ELSE NULL END,
                closed_at = CASE WHEN EXCLUDED.status = 'closed' THEN (NOW() AT TIME ZONE 'UTC') ELSE NULL END
            RETURNING *
            """,
            (period_key, (data.get("fiscal_year") or "FY2026-27").strip(), start_date, end_date, status, g.current_user["id"], status),
        )
        row = cur.fetchone()
    log_audit("accounting_period_updated", "accounting_period", row["id"], new_data={"period_key": period_key, "status": status})
    return jsonify({"ok": True, "period": row}), 201


@accounting_bp.route("/accounting/api/credit-notes", methods=["POST"])
@require_module("accounting", "approve")
def api_create_credit_note():
    """Issue a Credit Note or Client Refund with balanced DR Revenue / CR AR (or Cash) journal."""
    data = request.get_json(silent=True) or {}
    invoice_id = data.get("invoice_id")
    reason = (data.get("reason") or "").strip()
    amount_fx = d2(data.get("amount_fx", 0))
    refund_channel = (data.get("refund_channel") or "ar_credit").strip()
    if not invoice_id or not reason or amount_fx <= Decimal("0.00"):
        return jsonify({"error": "invoice_id, positive amount_fx, and reason are required"}), 400

    rev_acc = query_one("SELECT id FROM accounts WHERE code = '4010'") or query_one("SELECT id FROM accounts WHERE code = '4000'")
    ar_acc = query_one("SELECT id FROM accounts WHERE code = '1100'")
    cr_acc = ar_acc if refund_channel == "ar_credit" else query_one("SELECT id FROM accounts WHERE code = %s", (CHANNEL_ACCOUNT_CODE.get(refund_channel, "1010"),))

    with db_cursor(commit=True) as cur:
        cur.execute("SELECT * FROM invoices WHERE id = %s FOR UPDATE", (invoice_id,))
        inv = cur.fetchone()
        if not inv:
            return jsonify({"error": "Invoice not found"}), 404
        if amount_fx > d2(inv["total_amount"]):
            return jsonify({"error": "Credit note amount cannot exceed invoice total"}), 400
        fx = d4(inv["fx_rate_to_bdt"])
        amt_bdt = d2(amount_fx * fx)
        cn_num = f"CN-{date.today().strftime('%Y%m%d')}-{uuid.uuid4().hex[:5].upper()}"
        try:
            je_id = post_balanced_journal(
                cur,
                date.today(),
                "credit_note",
                invoice_id,
                f"Credit Note {cn_num} for {inv['invoice_number']}: {reason}",
                [
                    {"account_id": rev_acc["id"], "debit_bdt": amt_bdt, "credit_bdt": 0, "currency": inv["currency"], "amount_fx": amount_fx, "fx_rate": fx, "memo": f"Revenue reversal {cn_num}"},
                    {"account_id": cr_acc["id"], "debit_bdt": 0, "credit_bdt": amt_bdt, "currency": inv["currency"], "amount_fx": amount_fx, "fx_rate": fx, "memo": f"Credit {cn_num} ({refund_channel})"},
                ],
                g.current_user["id"],
            )
        except ValueError as exc:
            return jsonify({"error": str(exc)}), 409
        cur.execute(
            """
            INSERT INTO credit_notes (credit_note_number, invoice_id, client_id, currency, amount_fx, fx_rate_to_bdt, amount_bdt, refund_channel, reason, journal_entry_id, created_by)
            VALUES (%s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s)
            RETURNING *
            """,
            (cn_num, invoice_id, inv["client_id"], inv["currency"], amount_fx, fx, amt_bdt, refund_channel, reason, je_id, g.current_user["id"]),
        )
        cn = cur.fetchone()
    log_audit("credit_note_issued", "credit_note", cn["id"], new_data={"credit_note_number": cn_num, "amount_bdt": str(amt_bdt)})
    return jsonify({"ok": True, "credit_note": cn}), 201


@accounting_bp.route("/accounting/api/payments/<int:payment_id>/reconcile", methods=["POST"])
@require_module("accounting", "edit")
def api_reconcile_payment(payment_id: int):
    """Reconcile Bank/Wise/Payoneer/bKash settlement with statement_ref & optional BD PRC / C-Form."""
    data = request.get_json(silent=True) or {}
    stmt_ref = (data.get("statement_ref") or "").strip()
    if not stmt_ref:
        return jsonify({"error": "statement_ref is required"}), 400
    with db_cursor(commit=True) as cur:
        cur.execute(
            """
            UPDATE payments
            SET statement_ref = %s,
                prc_reference = COALESCE(NULLIF(%s, ''), prc_reference),
                c_form_reference = COALESCE(NULLIF(%s, ''), c_form_reference),
                reconciled_at = (NOW() AT TIME ZONE 'UTC'),
                reconciled_by = %s
            WHERE id = %s
            RETURNING *
            """,
            (stmt_ref[:120], (data.get("prc_reference") or "").strip()[:120], (data.get("c_form_reference") or "").strip()[:120], g.current_user["id"], payment_id),
        )
        row = cur.fetchone()
    if not row:
        return jsonify({"error": "Payment not found"}), 404
    log_audit("payment_reconciled", "payment", payment_id, new_data={"statement_ref": stmt_ref})
    return jsonify({"ok": True, "payment": row})
