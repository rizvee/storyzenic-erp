"""Dedicated Unified Settings Hub (/settings) covering Org, Modules, Custom Fields, Security & Backup Export."""
from __future__ import annotations

import json

from flask import Blueprint, Response, abort, g, jsonify, render_template, request
from psycopg.types.json import Jsonb

from app.audit import log_audit
from app.db import db_cursor, query_all, query_one
from app.rbac import ROLE_OWNER, require_login
from app.settings_engine import MODULE_DEFAULTS, get_module_settings
from app.utils import utc_now

settings_hub_bp = Blueprint("settings_hub", __name__)

SETTINGS_ROLES = (ROLE_OWNER, "accounts", "pm")


def _require_settings_access():
    user = getattr(g, "current_user", None)
    if not user or user.get("designation_code") not in SETTINGS_ROLES:
        abort(403, description="Settings Hub restricted to Owner, Accounts, and Project Managers.")
    return user


@settings_hub_bp.route("/settings")
@require_login
def settings_home():
    user = _require_settings_access()
    tab = (request.args.get("tab") or "org").strip().lower()
    module_focus = (request.args.get("module") or "").strip().lower()
    if tab in MODULE_DEFAULTS:
        module_focus = tab
        tab = "modules"

    sys_rows = query_all("SELECT key, value_json, description, updated_at FROM system_settings ORDER BY key")
    sys_map = {r["key"]: r["value_json"] for r in sys_rows}

    org_profile = sys_map.get("organization_profile") or {
        "company_name": "StoryZenic Digital",
        "legal_address": "Dhaka, Bangladesh",
        "primary_domain": "storyzenic.com",
        "app_domain": "app.storyzenic.com",
        "timezone": "Asia/Dhaka",
        "functional_currency": "BDT",
        "reporting_currency": "USD",
        "invoice_footer": "Thank you for creating with StoryZenic Digital · Wise / Payoneer / Bank",
    }

    module_configs = {mk: get_module_settings(mk) for mk in MODULE_DEFAULTS.keys()}
    custom_fields = query_all(
        "SELECT * FROM custom_field_definitions ORDER BY entity_type, sort_order, id"
    )
    devices = query_all("SELECT name, status, last_sync_at FROM devices ORDER BY id")
    recent_audit = query_all(
        "SELECT id, actor_email, action, entity_type, source, created_at FROM audit_log ORDER BY id DESC LIMIT 20"
    )
    approvals_pending = (query_one("SELECT COUNT(*) AS c FROM approvals WHERE status = 'pending'") or {}).get("c", 0)
    db_ok = bool((query_one("SELECT 1 AS ok") or {}).get("ok") == 1)

    return render_template(
        "settings.html",
        active_tab=tab,
        module_focus=module_focus,
        org_profile=org_profile,
        sys_map=sys_map,
        module_configs=module_configs,
        custom_fields=custom_fields,
        devices=devices,
        recent_audit=recent_audit,
        approvals_pending=approvals_pending,
        db_ok=db_ok,
        is_owner=(user["designation_code"] == ROLE_OWNER),
    )


@settings_hub_bp.route("/settings/api/organization", methods=["POST"])
@require_login
def api_save_organization():
    user = _require_settings_access()
    if user["designation_code"] not in (ROLE_OWNER, "accounts"):
        return jsonify({"error": "Owner or Accounts role required"}), 403
    data = request.get_json(silent=True) or {}
    payload = {
        "company_name": (data.get("company_name") or "StoryZenic Digital").strip(),
        "legal_address": (data.get("legal_address") or "Dhaka, Bangladesh").strip(),
        "primary_domain": (data.get("primary_domain") or "storyzenic.com").strip(),
        "app_domain": (data.get("app_domain") or "app.storyzenic.com").strip(),
        "timezone": (data.get("timezone") or "Asia/Dhaka").strip(),
        "functional_currency": (data.get("functional_currency") or "BDT").strip(),
        "reporting_currency": (data.get("reporting_currency") or "USD").strip(),
        "invoice_footer": (data.get("invoice_footer") or "").strip(),
    }
    with db_cursor(commit=True) as cur:
        cur.execute(
            """
            INSERT INTO system_settings (key, value_json, description, updated_by, updated_at)
            VALUES ('organization_profile', %s, 'Organization branding & legal details', %s, %s)
            ON CONFLICT (key) DO UPDATE SET
                value_json = EXCLUDED.value_json,
                updated_by = EXCLUDED.updated_by,
                updated_at = EXCLUDED.updated_at
            """,
            (Jsonb(payload), user["id"], utc_now()),
        )
    log_audit("organization_settings_updated", "system_setting", "organization_profile", new_data=payload)
    return jsonify({"ok": True, "organization_profile": payload})


@settings_hub_bp.route("/settings/export.json")
@require_login
def settings_export_json():
    user = _require_settings_access()
    if user["designation_code"] != ROLE_OWNER:
        abort(403, description="Only Owner can export workspace configuration snapshots.")
    snapshot = {
        "exported_at_utc": utc_now().isoformat(),
        "system_settings": [dict(r) for r in query_all("SELECT key, value_json, description FROM system_settings ORDER BY key")],
        "module_settings": [dict(r) for r in query_all("SELECT module_key, setting_key, value_json FROM module_settings ORDER BY module_key, setting_key")],
        "custom_field_definitions": [dict(r) for r in query_all("SELECT entity_type, field_key, label, field_type, options_json, is_required, is_active FROM custom_field_definitions ORDER BY id")],
        "counts": {
            "clients": (query_one("SELECT COUNT(*) AS c FROM clients") or {}).get("c", 0),
            "contracts": (query_one("SELECT COUNT(*) AS c FROM contracts") or {}).get("c", 0),
            "deliverables": (query_one("SELECT COUNT(*) AS c FROM deliverables") or {}).get("c", 0),
            "invoices": (query_one("SELECT COUNT(*) AS c FROM invoices") or {}).get("c", 0),
            "calendar_events": (query_one("SELECT COUNT(*) AS c FROM calendar_events") or {}).get("c", 0),
        },
    }
    log_audit("settings_snapshot_exported", "system", 0)
    return Response(
        json.dumps(snapshot, indent=2, default=str),
        mimetype="application/json",
        headers={"Content-Disposition": "attachment; filename=storyzenic-config-snapshot.json"},
    )
