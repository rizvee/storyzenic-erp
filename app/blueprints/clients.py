"""Clients & Versioned Contracts blueprint."""
from __future__ import annotations

import uuid

from flask import Blueprint, g, jsonify, render_template, request

from app.approvals import create_approval_request
from app.audit import log_audit
from app.db import db_cursor, query_all, query_one
from app.rbac import require_module
from app.utils import d2

clients_bp = Blueprint("clients", __name__)


@clients_bp.route("/clients")
@require_module("clients", "view")
def clients_home():
    clients = query_all("SELECT * FROM clients ORDER BY company_name")
    contracts = query_all(
        """
        SELECT c.*, cl.company_name,
               cv.id AS version_id, cv.version_number, cv.billing_type, cv.monthly_fee, cv.currency,
               cv.monthly_deliverables, cv.included_revisions, cv.extra_revision_fee,
               cv.sla_turnaround_hours, cv.rollover_rule, cv.retainer_credits_remaining
        FROM contracts c
        JOIN clients cl ON cl.id = c.client_id
        JOIN contract_versions cv ON cv.contract_id = c.id AND cv.version_number = c.current_version
        ORDER BY c.id DESC
        """
    )
    versions_history = query_all(
        """
        SELECT cv.*, c.contract_code
        FROM contract_versions cv
        JOIN contracts c ON c.id = cv.contract_id
        ORDER BY cv.contract_id, cv.version_number DESC
        """
    )
    from app.analytics_service import compute_bi_analytics
    analytics = compute_bi_analytics("90d", "BDT")
    retainer_burn = {r["contract_code"]: r for r in analytics["retainer_health"]}
    style_memory = query_all(
        """
        SELECT csm.*, cl.company_name, u.full_name AS author_name
        FROM client_style_memory csm
        JOIN clients cl ON cl.id = csm.client_id
        LEFT JOIN users u ON u.id = csm.created_by
        WHERE csm.is_active = TRUE
        ORDER BY cl.company_name, csm.id DESC
        """
    )
    client_comms = query_all(
        """
        SELECT cm.*, u.full_name AS author_name
        FROM chatter_messages cm
        LEFT JOIN users u ON u.id = cm.author_id
        WHERE cm.entity_type IN ('client', 'contract')
        ORDER BY cm.created_at DESC
        LIMIT 30
        """
    )
    return render_template(
        "clients.html",
        clients=clients,
        contracts=contracts,
        versions_history=versions_history,
        retainer_burn=retainer_burn,
        style_memory=style_memory,
        client_comms=client_comms,
    )


@clients_bp.route("/clients/api/clients", methods=["POST"])
@require_module("clients", "create")
def api_create_client():
    data = request.get_json(silent=True) or {}
    company = (data.get("company_name") or "").strip()
    if not company:
        return jsonify({"error": "company_name is required"}), 400
    with db_cursor(commit=True) as cur:
        cur.execute(
            """
            INSERT INTO clients (company_name, primary_contact_name, primary_email, primary_phone, billing_currency, payment_terms_days, hide_editor_names)
            VALUES (%s, %s, %s, %s, %s, %s, %s)
            RETURNING *
            """,
            (
                company,
                (data.get("primary_contact_name") or "").strip(),
                (data.get("primary_email") or "").strip(),
                (data.get("primary_phone") or "").strip(),
                data.get("billing_currency", "USD"),
                int(data.get("payment_terms_days", 7)),
                bool(data.get("hide_editor_names", True)),
            ),
        )
        client = cur.fetchone()
    log_audit("client_created", "client", client["id"], new_data={"company_name": company})
    return jsonify({"ok": True, "client": client}), 201


@clients_bp.route("/clients/api/contracts", methods=["POST"])
@require_module("clients", "create")
def api_create_contract():
    data = request.get_json(silent=True) or {}
    client_id = data.get("client_id")
    if not query_one("SELECT id FROM clients WHERE id = %s", (client_id,)):
        return jsonify({"error": "Client not found"}), 404

    code = (data.get("contract_code") or f"CTR-{client_id}-{uuid.uuid4().hex[:4].upper()}").strip()
    title = (data.get("title") or "Production Retainer").strip()
    with db_cursor(commit=True) as cur:
        cur.execute(
            "INSERT INTO contracts (client_id, contract_code, title, current_version, status) VALUES (%s, %s, %s, 1, 'active') RETURNING id",
            (client_id, code, title),
        )
        cid = cur.fetchone()["id"]
        cur.execute(
            """
            INSERT INTO contract_versions
                (contract_id, version_number, billing_type, monthly_fee, currency, monthly_deliverables,
                 included_revisions, extra_revision_fee, sla_turnaround_hours, rollover_rule, retainer_credits_remaining, terms_notes, created_by)
            VALUES (%s, 1, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s)
            RETURNING *
            """,
            (
                cid,
                data.get("billing_type", "retainer"),
                d2(data.get("monthly_fee", 2000)),
                data.get("currency", "USD"),
                int(data.get("monthly_deliverables", 4)),
                int(data.get("included_revisions", 2)),
                d2(data.get("extra_revision_fee", 150)),
                int(data.get("sla_turnaround_hours", 48)),
                data.get("rollover_rule", "none"),
                int(data.get("monthly_deliverables", 4)),
                (data.get("terms_notes") or "").strip(),
                g.current_user["id"],
            ),
        )
        ver = cur.fetchone()
    log_audit("contract_created", "contract", cid, new_data={"code": code, "version": 1})
    return jsonify({"ok": True, "contract_id": cid, "version": ver}), 201


@clients_bp.route("/clients/api/contracts/<int:contract_id>/versions", methods=["POST"])
@require_module("clients", "edit")
def api_add_contract_version(contract_id: int):
    """Add an immutable new contract version (never overwrites old versions)."""
    ctr = query_one("SELECT * FROM contracts WHERE id = %s", (contract_id,))
    if not ctr:
        return jsonify({"error": "Contract not found"}), 404
    prev = query_one(
        "SELECT * FROM contract_versions WHERE contract_id = %s AND version_number = %s",
        (contract_id, ctr["current_version"]),
    )
    data = request.get_json(silent=True) or {}
    next_ver = ctr["current_version"] + 1

    with db_cursor(commit=True) as cur:
        cur.execute(
            """
            INSERT INTO contract_versions
                (contract_id, version_number, billing_type, monthly_fee, currency, monthly_deliverables,
                 included_revisions, extra_revision_fee, sla_turnaround_hours, rollover_rule,
                 retainer_credits_remaining, terms_notes, created_by)
            VALUES (%s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s)
            RETURNING *
            """,
            (
                contract_id,
                next_ver,
                data.get("billing_type", prev["billing_type"] if prev else "retainer"),
                d2(data.get("monthly_fee", prev["monthly_fee"] if prev else 0)),
                data.get("currency", prev["currency"] if prev else "USD"),
                int(data.get("monthly_deliverables", prev["monthly_deliverables"] if prev else 4)),
                int(data.get("included_revisions", prev["included_revisions"] if prev else 2)),
                d2(data.get("extra_revision_fee", prev["extra_revision_fee"] if prev else 150)),
                int(data.get("sla_turnaround_hours", prev["sla_turnaround_hours"] if prev else 48)),
                data.get("rollover_rule", prev["rollover_rule"] if prev else "none"),
                int(data.get("retainer_credits_remaining", prev["retainer_credits_remaining"] if prev else 4)),
                (data.get("terms_notes") or "").strip(),
                g.current_user["id"],
            ),
        )
        ver = cur.fetchone()
        cur.execute("UPDATE contracts SET current_version = %s WHERE id = %s", (next_ver, contract_id))

    log_audit("contract_version_added", "contract", contract_id, old_data={"version": ctr["current_version"]}, new_data={"version": next_ver})
    return jsonify({"ok": True, "version": ver}), 201


@clients_bp.route("/clients/api/contract-versions/<int:version_id>/retainer-adjust", methods=["POST"])
@require_module("clients", "edit")
def api_request_retainer_adjustment(version_id: int):
    """Retainer credit adjustment requires Dual-Control approval."""
    data = request.get_json(silent=True) or {}
    delta = int(data.get("delta_credits", 0))
    reason = (data.get("reason") or "").strip()
    if delta == 0 or not reason:
        return jsonify({"error": "Non-zero delta_credits and reason are required"}), 400

    approval_id = create_approval_request(
        entity_type="retainer_adjustment",
        entity_id=version_id,
        action_type="retainer_credit_adjustment",
        payload={"delta_credits": delta},
        reason=reason,
        creator_id=g.current_user["id"],
    )
    return jsonify({"ok": True, "approval_id": approval_id, "status": "pending"}), 201


@clients_bp.route("/clients/api/<int:client_id>/style-memory", methods=["GET"])
@require_module("clients", "view")
def api_get_style_memory(client_id: int):
    rules = query_all(
        "SELECT id, category, rule_title, content, source, updated_at FROM client_style_memory WHERE client_id = %s AND is_active = TRUE ORDER BY id DESC",
        (client_id,),
    )
    return jsonify({"client_id": client_id, "rules": rules})


@clients_bp.route("/clients/api/<int:client_id>/style-memory", methods=["POST"])
@require_module("clients", "edit")
def api_add_style_memory(client_id: int):
    if not query_one("SELECT id FROM clients WHERE id = %s", (client_id,)):
        return jsonify({"error": "Client not found"}), 404
    data = request.get_json(silent=True) or {}
    title = (data.get("rule_title") or "").strip()
    content = (data.get("content") or "").strip()
    cat = (data.get("category") or "editing").strip().lower()
    if cat not in ("hook", "pacing", "fonts", "color", "audio", "brand_do_dont", "editing"):
        cat = "editing"
    if not title or not content:
        return jsonify({"error": "rule_title and content are required"}), 400
    with db_cursor(commit=True) as cur:
        cur.execute(
            """
            INSERT INTO client_style_memory (client_id, category, rule_title, content, source, created_by)
            VALUES (%s, %s, %s, %s, %s, %s)
            RETURNING *
            """,
            (client_id, cat, title, content, (data.get("source") or "manual").strip(), g.current_user["id"]),
        )
        rule = cur.fetchone()
    log_audit("style_memory_added", "client", client_id, new_data={"category": cat, "rule_title": title})
    return jsonify({"ok": True, "rule": rule}), 201


@clients_bp.route("/clients/api/style-memory/<int:rule_id>/delete", methods=["POST"])
@require_module("clients", "edit")
def api_archive_style_memory(rule_id: int):
    with db_cursor(commit=True) as cur:
        cur.execute("UPDATE client_style_memory SET is_active = FALSE, updated_at = (NOW() AT TIME ZONE 'UTC') WHERE id = %s RETURNING id", (rule_id,))
        row = cur.fetchone()
    if not row:
        return jsonify({"error": "Rule not found"}), 404
    log_audit("style_memory_archived", "style_memory", rule_id)
    return jsonify({"ok": True})
