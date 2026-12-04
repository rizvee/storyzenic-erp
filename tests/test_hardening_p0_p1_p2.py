"""Regression tests for the industrial-grade hardening sprints (P0 / P1 / P2)."""
from __future__ import annotations

import hashlib
import hmac
import json
import os
import time

from app.db import query_one
from tests.conftest import login_as


def test_worker_run_once_inside_app_context(app):
    import worker

    with app.app_context():
        worker.run_once()  # must not raise "Working outside of application context"


def test_worker_heartbeat_written(tmp_path, monkeypatch):
    import worker

    hb = tmp_path / "hb"
    monkeypatch.setattr(worker, "HEARTBEAT_FILE", str(hb))
    worker.write_heartbeat()
    assert hb.exists()


def test_webhooks_fail_closed_without_secrets(app, client, monkeypatch):
    monkeypatch.delenv("SLACK_SIGNING_SECRET", raising=False)
    monkeypatch.delenv("FRAMEIO_WEBHOOK_SECRET", raising=False)
    with app.app_context():
        from app.db import db_cursor
        with db_cursor(commit=True) as cur:
            cur.execute("UPDATE integration_connections SET credentials_encrypted = '' WHERE provider IN ('slack','frameio')")
    assert client.post("/api/v1/webhooks/slack/actions", json={"action": "sla_status"}).status_code == 503
    assert client.post("/api/v1/webhooks/review", json={"deliverable_id": 1}).status_code == 503


def test_slack_replay_and_unlinked_user_rejected(client, monkeypatch):
    monkeypatch.setenv("SLACK_SIGNING_SECRET", "s3cret")
    raw = json.dumps({"action": "sla_status", "slack_user_id": "U_UNLINKED"}).encode()

    def post(ts):
        sig = "v0=" + hmac.new(b"s3cret", f"v0:{ts}:".encode() + raw, hashlib.sha256).hexdigest()
        return client.post("/api/v1/webhooks/slack/actions", data=raw, content_type="application/json",
                           headers={"X-Slack-Request-Timestamp": ts, "X-Slack-Signature": sig})

    assert post(str(int(time.time()) - 3600)).status_code == 401  # replay window
    assert post(str(int(time.time()))).status_code == 403  # valid signature, unlinked identity


def test_non_owner_cannot_mint_mcp_token_or_bind_telegram_for_others(app, client):
    csrf = login_as(client, "pm@storyzenic.com", "PM!2026")
    with app.app_context():
        owner = query_one("SELECT id FROM users WHERE email = 'owner@storyzenic.com'")
        pm = query_one("SELECT id FROM users WHERE email = 'pm@storyzenic.com'")
    r = client.post("/integrations/api/mcp-tokens", headers={"X-CSRF-Token": csrf}, json={"label": "x", "user_id": owner["id"]})
    if r.status_code == 201:  # PM may hold integrations.edit in this seed; identity must still be forced
        assert r.get_json()["record"]["user_id"] == pm["id"]
    r2 = client.post("/integrations/api/telegram-links", headers={"X-CSRF-Token": csrf}, json={"user_id": owner["id"], "telegram_user_id": "tg-esc-1"})
    if r2.status_code == 201:
        assert r2.get_json()["link"]["user_id"] == pm["id"]




def test_login_open_redirect_blocked_and_uniform_errors(app, client):
    from tests.conftest import get_csrf_from_html

    def attempt(email, pw, nxt):
        page = client.get("/login")
        csrf = get_csrf_from_html(page.get_data(as_text=True))
        return client.post(f"/login?next={nxt}", data={"email": email, "password": pw, "csrf_token": csrf})

    client.get("/logout")
    r = attempt("owner@storyzenic.com", "StoryZenic!2026", "//evil.example")
    assert r.status_code == 302 and r.headers["Location"] == "/"
    client.get("/logout")
    r = attempt("owner@storyzenic.com", "StoryZenic!2026", "/bi")
    assert r.headers["Location"] == "/bi"
    client.get("/logout")
    unknown = attempt("nobody@example.com", "x", "/")
    wrong = attempt("owner@storyzenic.com", "wrong", "/")
    assert unknown.status_code == wrong.status_code == 401
    assert b"Invalid email or password." in unknown.data and b"Invalid email or password." in wrong.data


def test_login_rate_limit_is_postgres_backed_and_uniform(app, client):
    from app.db import db_cursor
    from tests.conftest import get_csrf_from_html

    app.config["DISABLE_IP_RATE_LIMIT"] = False
    ctx = app.app_context()
    ctx.push()
    try:
        with db_cursor(commit=True) as cur:
            cur.execute("DELETE FROM login_attempts")
        client.get("/logout")
        statuses = set()
        for _ in range(17):
            csrf = get_csrf_from_html(client.get("/login").get_data(as_text=True))
            r = client.post("/login", data={"email": "nobody@example.com", "password": "x", "csrf_token": csrf})
            statuses.add(r.status_code)
        assert statuses == {401}  # throttled responses are indistinguishable from bad-credential ones
        assert query_one("SELECT COUNT(*) AS c FROM login_attempts")["c"] >= 15
    finally:
        app.config["DISABLE_IP_RATE_LIMIT"] = True
        with db_cursor(commit=True) as cur:
            cur.execute("DELETE FROM login_attempts")
        ctx.pop()


def test_proxyfix_wraps_wsgi_app(app):
    from werkzeug.middleware.proxy_fix import ProxyFix

    assert isinstance(app.wsgi_app, ProxyFix)
    assert app.wsgi_app.x_for == 1 and app.wsgi_app.x_proto == 1 and app.wsgi_app.x_host == 1
