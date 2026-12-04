"""Authentication, CSRF protection, login rate limiting, and shell API endpoints."""
from __future__ import annotations

import secrets
import time
from datetime import timedelta

from flask import Blueprint, current_app, jsonify, make_response, redirect, render_template, request, session, url_for, g
from werkzeug.security import check_password_hash, generate_password_hash

from app.audit import log_audit
from app.db import db_cursor, query_all, query_one
from app.rbac import get_user_nav_items, require_login
from app.utils import utc_now

auth_bp = Blueprint("auth", __name__)

def hash_password(password: str) -> str:
    return generate_password_hash(password, method="scrypt")


def verify_password(password_hash: str, password: str) -> bool:
    return check_password_hash(password_hash, password)


def ensure_csrf_token() -> str:
    tok = session.get("csrf_token")
    if not tok:
        tok = secrets.token_urlsafe(32)
        session["csrf_token"] = tok
    return tok


IP_WINDOW_SEC = 300
IP_MAX_ATTEMPTS = 15
UNIFORM_LOGIN_ERROR = "Invalid email or password."


def _is_ip_rate_limited(ip: str) -> bool:
    """PostgreSQL-backed sliding window shared by every gunicorn worker/replica."""
    if current_app.config.get("DISABLE_IP_RATE_LIMIT"):
        return False
    row = query_one(
        "SELECT COUNT(*) AS c FROM login_attempts WHERE ip = %s AND attempted_at > (NOW() AT TIME ZONE 'UTC') - make_interval(secs => %s)",
        (ip, IP_WINDOW_SEC),
    )
    return int(row["c"]) >= IP_MAX_ATTEMPTS


def _record_ip_attempt(ip: str) -> None:
    with db_cursor(commit=True) as cur:
        cur.execute("INSERT INTO login_attempts (ip) VALUES (%s)", (ip,))
        cur.execute("DELETE FROM login_attempts WHERE attempted_at < (NOW() AT TIME ZONE 'UTC') - INTERVAL '1 day'")


def _safe_next_url(raw: str | None, default: str) -> str:
    """Allow only same-site relative paths (blocks //evil.com, /\\evil.com, absolute URLs)."""
    if not raw or not raw.startswith("/") or raw.startswith("//") or "\\" in raw:
        return default
    if any(ord(c) < 32 for c in raw):
        return default
    return raw


@auth_bp.route("/login", methods=["GET", "POST"])
def login():
    if getattr(g, "current_user", None):
        return redirect(url_for("core.dashboard"))

    error = None
    if request.method == "POST":
        ip = request.remote_addr or "unknown"
        if _is_ip_rate_limited(ip):
            return render_template("login.html", error=UNIFORM_LOGIN_ERROR), 401

        email = (request.form.get("email") or "").strip().lower()
        password = request.form.get("password") or ""
        _record_ip_attempt(ip)

        user = query_one(
            """
            SELECT u.*, d.code AS designation_code, d.name AS designation_name
            FROM users u
            JOIN designations d ON d.id = u.designation_id
            WHERE LOWER(u.email) = %s
            """,
            (email,),
        )

        if user and user["locked_until"] and user["locked_until"] > utc_now():
            log_audit("login_blocked_locked", "user", user["id"], actor_id=user["id"], actor_email=email)
            return render_template("login.html", error=UNIFORM_LOGIN_ERROR), 401

        if not user or user["status"] != "active" or not verify_password(user["password_hash"], password):
            if user:
                fails = (user["failed_login_attempts"] or 0) + 1
                lock_until = utc_now() + timedelta(minutes=5) if fails >= 5 else None
                with db_cursor(commit=True) as cur:
                    cur.execute(
                        "UPDATE users SET failed_login_attempts = %s, locked_until = %s WHERE id = %s",
                        (fails, lock_until, user["id"]),
                    )
            log_audit("login_failed", "user", user["id"] if user else email, actor_email=email)
            error = UNIFORM_LOGIN_ERROR
            return render_template("login.html", error=error), 401

        with db_cursor(commit=True) as cur:
            cur.execute(
                """
                UPDATE users
                SET failed_login_attempts = 0, locked_until = NULL, last_login_at = (NOW() AT TIME ZONE 'UTC')
                WHERE id = %s
                """,
                (user["id"],),
            )
        session.clear()
        session["user_id"] = user["id"]
        session["session_version"] = int(user.get("session_version") or 1)
        session["csrf_token"] = secrets.token_urlsafe(32)
        session.permanent = True

        log_audit("login_success", "user", user["id"], actor_id=user["id"], actor_email=user["email"])
        default_url = "/portal" if user["designation_code"] == "client" else "/"
        return redirect(_safe_next_url(request.args.get("next"), default_url))

    return render_template("login.html", error=error)


@auth_bp.route("/logout", methods=["GET", "POST"])
def logout():
    user = getattr(g, "current_user", None)
    if user:
        log_audit("logout", "user", user["id"], actor_id=user["id"], actor_email=user["email"])
    session.clear()
    return redirect(url_for("auth.login"))


@auth_bp.route("/api/theme", methods=["POST"])
def toggle_theme():
    current = request.cookies.get("theme", "dark")
    nxt = "light" if current == "dark" else "dark"
    resp = make_response(jsonify({"theme": nxt}))
    resp.set_cookie("theme", nxt, max_age=31536000, httponly=False, samesite="Lax")
    return resp


@auth_bp.route("/api/nav", methods=["GET"])
@require_login
def api_nav():
    user = g.current_user
    items = get_user_nav_items(user)
    unread = query_one(
        """
        SELECT COUNT(*) AS c FROM notifications
        WHERE is_read = FALSE AND (user_id = %s OR role_code = %s)
        """,
        (user["id"], user["designation_code"]),
    )
    pending_appr = 0
    if user["designation_code"] in ("owner", "accounts", "pm"):
        pa = query_one("SELECT COUNT(*) AS c FROM approvals WHERE status = 'pending'")
        pending_appr = int(pa["c"] or 0) if pa else 0
    sla_cnt = 0
    if user["designation_code"] in ("owner", "pm", "editor"):
        sc = query_one("SELECT COUNT(*) AS c FROM deliverables WHERE sla_status IN ('at_risk','overdue') AND stage <> 'final_delivery'")
        sla_cnt = int(sc["c"] or 0) if sc else 0
    notif_cnt = int(unread["c"] or 0) if unread else 0
    return jsonify(
        {
            "user": f"{user['full_name']} ({user['designation_name']})",
            "full_name": user["full_name"],
            "role_name": user["designation_name"],
            "designation": user["designation_code"],
            "can_settings": user["designation_code"] in ("owner", "accounts", "pm"),
            "unread_notifications": notif_cnt + pending_appr + sla_cnt,
            "items": [
                {
                    "key": it["module_key"],
                    "title": it["module_title"],
                    "group": it["module_group"],
                    "link": it["route_path"],
                    "icon": it["icon_key"],
                }
                for it in items
            ],
        }
    )


@auth_bp.route("/api/notifications", methods=["GET"])
@require_login
def api_notifications():
    user = g.current_user
    rows = query_all(
        """
        SELECT id, title, body, link, severity, is_read, created_at
        FROM notifications
        WHERE user_id = %s OR role_code = %s
        ORDER BY created_at DESC
        LIMIT 20
        """,
        (user["id"], user["designation_code"]),
    )
    approvals = []
    if user["designation_code"] in ("owner", "accounts", "pm"):
        approvals = query_all(
            "SELECT id, action_type, entity_type, reason, created_at FROM approvals WHERE status = 'pending' ORDER BY id DESC LIMIT 6"
        )
    sla_alerts = []
    if user["designation_code"] in ("owner", "pm", "editor"):
        sla_alerts = query_all(
            "SELECT id, title, stage, sla_status, due_at FROM deliverables WHERE sla_status IN ('at_risk', 'overdue') AND stage <> 'final_delivery' ORDER BY due_at ASC LIMIT 6"
        )
    return jsonify({"notifications": rows, "pending_approvals": approvals, "sla_alerts": sla_alerts})


@auth_bp.route("/api/notifications/<int:nid>/read", methods=["POST"])
@require_login
def api_notifications_read(nid: int):
    user = g.current_user
    with db_cursor(commit=True) as cur:
        cur.execute(
            "UPDATE notifications SET is_read = TRUE WHERE id = %s AND (user_id = %s OR role_code = %s)",
            (nid, user["id"], user["designation_code"]),
        )
    return jsonify({"ok": True})


@auth_bp.route("/api/auth/change-password", methods=["POST"])
@require_login
def api_change_password():
    data = request.get_json(silent=True) or {}
    cur_pw = data.get("current_password") or ""
    new_pw = data.get("new_password") or ""
    if len(new_pw) < 10:
        return jsonify({"error": "New password must be at least 10 characters."}), 400
    user = g.current_user
    if not verify_password(user["password_hash"], cur_pw):
        return jsonify({"error": "Current password is incorrect."}), 401
    new_hash = hash_password(new_pw)
    with db_cursor(commit=True) as cur:
        cur.execute(
            "UPDATE users SET password_hash = %s, force_pw_change = FALSE, session_version = session_version + 1 WHERE id = %s RETURNING session_version",
            (new_hash, user["id"]),
        )
        sv = cur.fetchone()["session_version"]
    session["session_version"] = int(sv)
    log_audit("password_changed", "user", user["id"])
    return jsonify({"ok": True})
