"""Reusable ZKTeco K40 pyzk pull module (read-only; never clears device logs automatically)."""
from __future__ import annotations

from datetime import datetime
from typing import Any
from zoneinfo import ZoneInfo

from zk import ZK


def pull_punches_from_k40(
    ip: str,
    port: int = 4370,
    comm_key: int = 0,
    transport: str = "tcp",
    since_utc: datetime | None = None,
    device_timezone: str = "Asia/Dhaka",
) -> dict[str, Any]:
    """Connect to a ZKTeco K40 over TCP or UDP, read clock drift and punches newer than since_utc."""
    dev_tz = ZoneInfo(device_timezone)
    zk = ZK(ip, port=port, timeout=10, password=comm_key, force_udp=(transport.lower() == "udp"), ommit_ping=False)
    conn = zk.connect()
    try:
        conn.disable_device()
        dev_time_local = conn.get_time()
        now_local = datetime.now(dev_tz).replace(tzinfo=None)
        clock_drift_seconds = int((dev_time_local - now_local).total_seconds())

        logs = conn.get_attendance() or []
        total_records = len(logs)
        punches = []
        for att in logs:
            ts_local = att.timestamp.replace(tzinfo=dev_tz)
            ts_utc = ts_local.astimezone(ZoneInfo("UTC"))
            if since_utc and ts_utc <= since_utc:
                continue
            punches.append(
                {
                    "device_user_id": str(att.user_id),
                    "punch_time_local": att.timestamp.isoformat(),
                    "raw_status": int(getattr(att, "status", 0) or 0),
                    "source": "zk_k40",
                }
            )
        return {
            "punches": punches,
            "record_count": total_records,
            "clock_drift_seconds": clock_drift_seconds,
        }
    finally:
        try:
            conn.enable_device()
        except Exception:
            pass
        conn.disconnect()
