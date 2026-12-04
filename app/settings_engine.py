"""Zero-Hardcode Dynamic Module Settings & Custom Fields Engine."""
from __future__ import annotations

import copy
from typing import Any

from psycopg.types.json import Jsonb

from app.audit import log_audit
from app.db import db_cursor, query_all, query_one
from app.utils import utc_now

MODULE_DEFAULTS: dict[str, dict[str, Any]] = {
    "crm": {
        "pipeline_stages": [
            {"key": "new", "label": "New", "color": "#94a3b8"},
            {"key": "discovery", "label": "Discovery", "color": "#38bdf8"},
            {"key": "proposal", "label": "Proposal", "color": "#a78bfa"},
            {"key": "negotiation", "label": "Negotiation", "color": "#f59e0b"},
            {"key": "deposit_paid", "label": "Deposit Paid", "color": "#34d399"},
            {"key": "won", "label": "Won", "color": "#4ade80"},
            {"key": "lost", "label": "Lost", "color": "#f87171"},
        ],
        "lead_sources": ["Website Contact", "Framer Form", "YouTube Inbound", "Referral", "Outbound LinkedIn", "Manual"],
        "followup_sla_days": 2,
        "auto_assign_mode": "round_robin",
    },
    "production": {
        "deliverable_stages": [
            {"key": "footage_received", "label": "Footage Received"},
            {"key": "rough_cut", "label": "Rough Cut"},
            {"key": "sound_color", "label": "Sound & Color"},
            {"key": "internal_qc", "label": "Internal QC"},
            {"key": "client_review", "label": "Client Review"},
            {"key": "revisions", "label": "Revisions"},
            {"key": "final_delivery", "label": "Final Delivery"},
        ],
        "sla_warning_percent": 80,
        "sla_overdue_percent": 100,
        "default_turnaround_hours": {"YouTube Video": 48, "Shorts Pack": 24, "VSL": 72, "Thumbnail": 12},
        "revision_overage_lock": True,
        "sla_pause_on_client_review": True,
        "allowed_link_domains": ["drive.google.com", "dropbox.com", "frame.io", "youtube.com", "vimeo.com"],
    },
    "clients": {
        "default_payment_terms_days": 7,
        "default_rollover_rule": "none",
        "default_extra_revision_fee": 150,
        "burn_over_servicing_percent": 85,
    },
    "accounting": {
        "invoice_prefix": "INV",
        "quote_prefix": "PROP",
        "default_currency": "USD",
        "fx_rate_source": "manual",
        "tax_vat_percent": 0,
        "payment_channels": [
            {"name": "Wise", "fee_percent": 1.2},
            {"name": "Payoneer", "fee_percent": 2.0},
            {"name": "Stripe", "fee_percent": 2.9},
            {"name": "Bank", "fee_percent": 0.0},
            {"name": "bKash", "fee_percent": 1.85},
        ],
        "dunning_reminder_days": [3, 7, 14],
    },
    "payroll": {
        "tax_slabs_bdt": [
            {"up_to": 350000, "percent": 0},
            {"up_to": 450000, "percent": 5},
            {"up_to": 750000, "percent": 10},
        ],
        "festival_bonus_percent": 50,
        "payout_budget_ceiling_percent": 35.0,
        "pay_cycle_cutoff_day": 25,
    },
    "attendance": {
        "weekly_holiday": "Friday",
        "grace_minutes": 15,
        "half_day_hours": 4.5,
        "ot_threshold_hours": 9.0,
        "ot_rounding_minutes": 15,
        "duplicate_punch_merge_minutes": 2,
    },
    "helpdesk": {
        "priority_slas_hours": {"urgent": 4, "high": 12, "normal": 24, "low": 48},
    },
    "assets": {
        "categories": ["Workstation", "Camera", "Audio", "Lighting", "Storage NAS", "Display", "Software Seat"],
    },
    "portal": {
        "hide_editor_names_default": True,
        "allow_brief_submissions": True,
        "welcome_message": "Welcome to your StoryZenic Client Studio Portal.",
    },
    "automations": {
        "max_retries": 3,
        "retry_backoff_minutes": 5,
    },
}


def seed_default_module_settings() -> None:
    with db_cursor(commit=True) as cur:
        for mod, kv in MODULE_DEFAULTS.items():
            for skey, val in kv.items():
                cur.execute(
                    """
                    INSERT INTO module_settings (module_key, setting_key, value_json, description)
                    VALUES (%s, %s, %s, %s)
                    ON CONFLICT (module_key, setting_key) DO NOTHING
                    """,
                    (mod, skey, Jsonb({"value": val}), f"Default {mod}.{skey}"),
                )


def get_module_settings(module_key: str) -> dict[str, Any]:
    merged = copy.deepcopy(MODULE_DEFAULTS.get(module_key, {}))
    try:
        rows = query_all("SELECT setting_key, value_json FROM module_settings WHERE module_key = %s", (module_key,))
        for r in rows:
            raw = r["value_json"]
            if isinstance(raw, dict) and "value" in raw and len(raw) == 1:
                merged[r["setting_key"]] = raw["value"]
            else:
                merged[r["setting_key"]] = raw
    except Exception:
        pass
    return merged


def get_setting(module_key: str, setting_key: str, fallback: Any = None) -> Any:
    cfg = get_module_settings(module_key)
    if setting_key in cfg:
        return cfg[setting_key]
    return fallback


def save_module_settings(module_key: str, updates: dict[str, Any], user_id: int | None) -> dict[str, Any]:
    old = get_module_settings(module_key)
    now = utc_now()
    with db_cursor(commit=True) as cur:
        for skey, val in updates.items():
            cur.execute(
                """
                INSERT INTO module_settings (module_key, setting_key, value_json, updated_by, updated_at)
                VALUES (%s, %s, %s, %s, %s)
                ON CONFLICT (module_key, setting_key) DO UPDATE SET
                    value_json = EXCLUDED.value_json,
                    updated_by = EXCLUDED.updated_by,
                    updated_at = EXCLUDED.updated_at
                """,
                (module_key, skey, Jsonb({"value": val}), user_id, now),
            )
    new_cfg = get_module_settings(module_key)
    log_audit(
        "module_settings_updated",
        "module_settings",
        module_key,
        old_data={k: old.get(k) for k in updates},
        new_data=updates,
        actor_id=user_id,
    )
    return new_cfg


def get_custom_fields(entity_type: str) -> list[dict[str, Any]]:
    try:
        return query_all(
            "SELECT * FROM custom_field_definitions WHERE entity_type = %s AND is_active = TRUE ORDER BY sort_order ASC, id ASC",
            (entity_type,),
        )
    except Exception:
        return []


def upsert_custom_field(
    entity_type: str,
    field_key: str,
    label: str,
    field_type: str = "text",
    options_json: list[str] | None = None,
    is_required: bool = False,
) -> dict[str, Any]:
    with db_cursor(commit=True) as cur:
        cur.execute(
            """
            INSERT INTO custom_field_definitions (entity_type, field_key, label, field_type, options_json, is_required)
            VALUES (%s, %s, %s, %s, %s, %s)
            ON CONFLICT (entity_type, field_key) DO UPDATE SET
                label = EXCLUDED.label,
                field_type = EXCLUDED.field_type,
                options_json = EXCLUDED.options_json,
                is_required = EXCLUDED.is_required,
                is_active = TRUE
            RETURNING *
            """,
            (entity_type, field_key, label, field_type, Jsonb(options_json or []), bool(is_required)),
        )
        return cur.fetchone()


def get_custom_values(entity_type: str, entity_id: int) -> dict[str, str]:
    rows = query_all(
        "SELECT field_key, value_text FROM custom_field_values WHERE entity_type = %s AND entity_id = %s",
        (entity_type, entity_id),
    )
    return {r["field_key"]: r["value_text"] for r in rows}


def save_custom_values(entity_type: str, entity_id: int, values: dict[str, Any]) -> dict[str, str]:
    now = utc_now()
    with db_cursor(commit=True) as cur:
        for k, v in (values or {}).items():
            cur.execute(
                """
                INSERT INTO custom_field_values (entity_type, entity_id, field_key, value_text, updated_at)
                VALUES (%s, %s, %s, %s, %s)
                ON CONFLICT (entity_type, entity_id, field_key) DO UPDATE SET
                    value_text = EXCLUDED.value_text,
                    updated_at = EXCLUDED.updated_at
                """,
                (entity_type, entity_id, str(k), "" if v is None else str(v), now),
            )
    return get_custom_values(entity_type, entity_id)
