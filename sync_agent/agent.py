"""Standalone LAN Sync Agent for ZKTeco K40 with local offline queue and HTTPS push."""
from __future__ import annotations

import argparse
import json
import os
from pathlib import Path
import time
import urllib.error
import urllib.request

from sync_agent.mock_k40 import generate_mock_punches
from sync_agent.zk_pull import pull_punches_from_k40

QUEUE_FILE = Path(__file__).resolve().parent / "queue.json"


def load_queue() -> list[dict]:
    if not QUEUE_FILE.exists():
        return []
    try:
        return json.loads(QUEUE_FILE.read_text(encoding="utf-8"))
    except Exception:
        return []


def save_queue(items: list[dict]) -> None:
    QUEUE_FILE.write_text(json.dumps(items, indent=2), encoding="utf-8")


def push_to_erp(erp_url: str, device_token: str, payload: dict) -> dict:
    endpoint = erp_url.rstrip("/") + "/api/v1/attendance/push"
    req = urllib.request.Request(
        endpoint,
        data=json.dumps(payload).encode("utf-8"),
        headers={
            "Content-Type": "application/json",
            "X-Device-Token": device_token,
        },
        method="POST",
    )
    with urllib.request.urlopen(req, timeout=15) as resp:
        return json.loads(resp.read().decode("utf-8"))


def run_sync_cycle(
    erp_url: str,
    device_token: str,
    device_ip: str = "192.168.1.201",
    port: int = 4370,
    transport: str = "tcp",
    mock: bool = False,
) -> dict:
    if mock:
        pulled = {"punches": generate_mock_punches(), "clock_drift_seconds": 0, "record_count": 6}
    else:
        pulled = pull_punches_from_k40(device_ip, port=port, transport=transport)

    queue = load_queue()
    combined = queue + pulled["punches"]
    if not combined:
        return {"ok": True, "pushed": 0, "queued": 0}

    payload = {
        "punches": combined,
        "clock_drift_seconds": pulled.get("clock_drift_seconds", 0),
        "record_count": pulled.get("record_count"),
    }
    try:
        res = push_to_erp(erp_url, device_token, payload)
        save_queue([])
        return res
    except (urllib.error.URLError, TimeoutError, OSError) as exc:
        save_queue(combined)
        return {"ok": False, "queued": len(combined), "error": str(exc)}


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="StoryZenic Digital ZKTeco K40 LAN Sync Agent")
    parser.add_argument("--erp-url", default=os.environ.get("APP_BASE_URL", "http://localhost:5050"))
    parser.add_argument("--token", default=os.environ.get("DEVICE_TOKEN", "dev-k40-token-2026"))
    parser.add_argument("--ip", default="192.168.1.201")
    parser.add_argument("--port", type=int, default=4370)
    parser.add_argument("--transport", default="tcp", choices=["tcp", "udp"])
    parser.add_argument("--mock", action="store_true")
    parser.add_argument("--once", action="store_true")
    parser.add_argument("--interval", type=int, default=300)
    args = parser.parse_args()

    while True:
        result = run_sync_cycle(args.erp_url, args.token, args.ip, args.port, args.transport, args.mock)
        print(json.dumps(result))
        if args.once:
            break
        time.sleep(args.interval)
