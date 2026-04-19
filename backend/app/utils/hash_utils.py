from __future__ import annotations

import hashlib
import json
from typing import Any


def sha256_hash(data: str | bytes) -> str:
    payload = data.encode("utf-8") if isinstance(data, str) else data
    return hashlib.sha256(payload).hexdigest()


def sha256_file_hash(file_bytes: bytes) -> str:
    return hashlib.sha256(file_bytes).hexdigest()


def sha256_canonical_json(data: Any) -> str:
    serialized = json.dumps(data, sort_keys=True, separators=(",", ":"), ensure_ascii=True)
    return hashlib.sha256(serialized.encode("utf-8")).hexdigest()


def verify_hash(data: str | bytes, expected_hash: str) -> bool:
    return sha256_hash(data) == expected_hash
