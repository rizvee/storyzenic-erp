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


