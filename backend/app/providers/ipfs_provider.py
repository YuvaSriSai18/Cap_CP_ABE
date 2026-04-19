from __future__ import annotations

import io
import json
from typing import Any

import httpx

from app.config import settings
from app.providers.storage_provider import StorageProvider


class IPFSStorageProvider(StorageProvider):
    provider_name = "ipfs"

    def put_object(self, *, object_id: str, payload: dict[str, Any]) -> dict[str, Any]:
        content = json.dumps(payload, indent=2).encode("utf-8")
        response = httpx.post(
            f"{settings.IPFS_API_URL.rstrip('/')}/api/v0/add",
            files={"file": (f"{object_id}.json", io.BytesIO(content), "application/json")},
            timeout=settings.REQUEST_TIMEOUT_SECONDS,
        )
        response.raise_for_status()
        result = response.json()
        return {
            "storage_backend": self.provider_name,
            "storage_ref": result.get("Hash"),
            "cid": result.get("Hash"),
        }

    def get_object(self, *, storage_ref: str) -> dict[str, Any]:
        response = httpx.post(
            f"{settings.IPFS_API_URL.rstrip('/')}/api/v0/cat",
            params={"arg": storage_ref},
            timeout=settings.REQUEST_TIMEOUT_SECONDS,
        )
        response.raise_for_status()
        return json.loads(response.text)
