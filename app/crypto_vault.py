"""Encrypted credential vault for Integration Hub secrets (Fernet AES-128-CBC + HMAC)."""
from __future__ import annotations

import base64
import hashlib
import json
import os
from typing import Any

from cryptography.fernet import Fernet, InvalidToken


def _derive_fernet() -> Fernet:
    raw = (
        os.environ.get("INTEGRATION_ENCRYPTION_KEY")
        or os.environ.get("SECRET_KEY")
        or "dev-insecure-change-me"
    )
    digest = hashlib.sha256(f"storyzenic-vault-v1:{raw}".encode("utf-8")).digest()
    return Fernet(base64.urlsafe_b64encode(digest))


def encrypt_credentials(secrets_dict: dict[str, Any]) -> str:
    clean = {k: str(v) for k, v in (secrets_dict or {}).items() if v is not None and str(v).strip() != ""}
    payload = json.dumps(clean, separators=(",", ":"), sort_keys=True).encode("utf-8")
    return _derive_fernet().encrypt(payload).decode("utf-8")


def decrypt_credentials(token_str: str) -> dict[str, str]:
    if not token_str:
        return {}
    try:
        raw = _derive_fernet().decrypt(token_str.encode("utf-8"))
        data = json.loads(raw.decode("utf-8"))
        return {str(k): str(v) for k, v in data.items()} if isinstance(data, dict) else {}
    except (InvalidToken, ValueError, TypeError):
        return {}


def mask_secret(value: str) -> str:
    v = (value or "").strip()
    if not v:
        return ""
    if len(v) <= 4:
        return "••••"
    return "••••••••" + v[-4:]


def summarize_masked_credentials(secrets_dict: dict[str, str]) -> str:
    if not secrets_dict:
        return ""
    parts = [f"{k}={mask_secret(v)}" for k, v in sorted(secrets_dict.items()) if v]
    return ", ".join(parts[:3])
