from __future__ import annotations

import base64
import json
from abc import ABC, abstractmethod
from pathlib import Path
from typing import Any

from app.config import settings


class StorageProvider(ABC):
    provider_name: str = "abstract"

    @abstractmethod
    def put_object(self, *, object_id: str, payload: dict[str, Any]) -> dict[str, Any]:
        raise NotImplementedError

    @abstractmethod
    def get_object(self, *, storage_ref: str) -> dict[str, Any]:
        raise NotImplementedError


class LocalStorageProvider(StorageProvider):
    provider_name = "local"

    def put_object(self, *, object_id: str, payload: dict[str, Any]) -> dict[str, Any]:
        settings.ensure_directories()
        target = Path(settings.OBJECT_STORE_DIR) / f"{object_id}.json"
        target.write_text(json.dumps(payload, indent=2), encoding="utf-8")
        return {
            "storage_backend": self.provider_name,
            "storage_ref": str(target),
            "cid": None,
        }

    def get_object(self, *, storage_ref: str) -> dict[str, Any]:
        return json.loads(Path(storage_ref).read_text(encoding="utf-8"))


def bytes_to_b64(data: bytes) -> str:
    return base64.b64encode(data).decode("utf-8")


def b64_to_bytes(value: str) -> bytes:
    return base64.b64decode(value.encode("utf-8"))
