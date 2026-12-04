"""Stage 4 Exit Gate Tests: White-Labeled Client Portal Isolation, Executive BI & Integration Adapters."""
from __future__ import annotations

from app.adapters import AIGatewayAdapter, NotificationAdapter
from app.db import query_one
from tests.conftest import login_as


def test_client_portal_isolation_and_hidden_editor_names(app, client):
    csrf_cl = login_as(client, "client@creatorhub.example", "Client!2026")

    # Portal loads and hides internal editor name ("Rafiqul Islam") by default
    r_portal = client.get("/portal")
    assert r_portal.status_code == 200
    html = r_portal.get_data(as_text=True)
    assert "Financially Powerful Media" in html
    assert "StoryZenic Studio Team" in html
    assert "Rafiqul Islam" not in html

    # Client cannot access internal ERP routes
    for path in ("/crm", "/accounting", "/payroll", "/attendance", "/bi", "/admin", "/audit"):
        assert client.get(path).status_code == 403

    # Client submits new brief via portal -> creates deliverable & decrements retainer credit
    with app.app_context():
        proj = query_one("SELECT id FROM projects ORDER BY id LIMIT 1")
    r_brief = client.post(
        "/portal/api/briefs",
        headers={"X-CSRF-Token": csrf_cl},
        json={
            "project_id": proj["id"],
            "title": "Portal Brief: Q4 Macro Outlook",
            "raw_footage_url": "https://drive.google.com/drive/folders/portal-q4",
            "brief_notes": "Keep intro under 25 seconds",
        },
    )
    assert r_brief.status_code == 201
    did = r_brief.get_json()["deliverable_id"]

    # Client approves cut on EP14 (which is in client_review)
    with app.app_context():
        ep14 = query_one("SELECT id FROM deliverables WHERE title LIKE 'EP14%' LIMIT 1")
    if ep14:
        r_dec = client.post(
            f"/portal/api/deliverables/{ep14['id']}/decision",
            headers={"X-CSRF-Token": csrf_cl},
            json={"decision": "approve"},
        )
        assert r_dec.status_code == 200
        assert r_dec.get_json()["stage"] == "final_delivery"
    assert did > 0


def test_executive_bi_dashboard_and_optional_adapters(app, client):
    login_as(client, "owner@storyzenic.com", "StoryZenic!2026")
    r_bi = client.get("/bi")
    assert r_bi.status_code == 200
    body = r_bi.get_data(as_text=True)
    assert "Active Retainer MRR" in body
    assert "On-Time Delivery Rate" in body

    # Verify optional adapters stay disabled by default without API keys
    with app.app_context():
        tg = NotificationAdapter.send_telegram("12345", "Test alert", idempotency_key="test-tg-1")
        assert tg["status"] == "disabled"
        ai = AIGatewayAdapter.summarize_or_draft("gemini", "summary", "Hello")
        assert ai["ok"] is False and ai["status"] == "disabled"


def test_all_owner_ui_pages_render_cleanly(client):
    login_as(client, "owner@storyzenic.com", "StoryZenic!2026")
    for route in (
        "/",
        "/crm",
        "/clients",
        "/production",
        "/capacity",
        "/accounting",
        "/accounting/subscriptions",
        "/payroll",
        "/attendance",
        "/assets",
        "/bi",
        "/wiki",
        "/helpdesk",
        "/vendors",
        "/integrations",
        "/website",
        "/automations",
        "/leave-calendar",
        "/admin",
        "/admin/access",
        "/audit",
    ):
        resp = client.get(route)
        assert resp.status_code == 200, f"Route {route} returned {resp.status_code}"
        html = resp.get_data(as_text=True)
        assert "StoryZenic" in html
        assert "Loftique" not in html
