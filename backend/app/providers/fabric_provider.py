from __future__ import annotations

from typing import Any

import httpx

from app.config import settings
from app.providers.blockchain_provider import BlockchainProvider


class FabricBlockchainProvider(BlockchainProvider):
    provider_name = "fabric"

    @property
    def enabled(self) -> bool:
        return settings.ENABLE_FABRIC and bool(settings.FABRIC_GATEWAY_URL)

    def _headers(self) -> dict[str, str]:
        headers = {"Content-Type": "application/json"}
        if settings.FABRIC_GATEWAY_TOKEN:
            headers["Authorization"] = f"Bearer {settings.FABRIC_GATEWAY_TOKEN}"
        return headers

    def _post(self, path: str, payload: dict[str, Any]) -> dict[str, Any]:
        if not self.enabled:
            return {"status": "disabled", "provider": self.provider_name}
        response = httpx.post(
            f"{settings.FABRIC_GATEWAY_URL.rstrip('/')}{path}",
            json=payload,
            headers=self._headers(),
            timeout=settings.REQUEST_TIMEOUT_SECONDS,
            verify=settings.FABRIC_VERIFY_TLS,
        )
        response.raise_for_status()
        return response.json()

    def _get(self, path: str) -> dict[str, Any]:
        if not self.enabled:
            return {"status": "disabled", "provider": self.provider_name}
        response = httpx.get(
            f"{settings.FABRIC_GATEWAY_URL.rstrip('/')}{path}",
            headers=self._headers(),
            timeout=settings.REQUEST_TIMEOUT_SECONDS,
            verify=settings.FABRIC_VERIFY_TLS,
        )
        response.raise_for_status()
        return response.json()

    def health(self) -> dict[str, Any]:
        return self._get("/health")

    def register_user(self, payload: dict[str, Any]) -> dict[str, Any]:
        return self._post("/users", payload)

    def register_key(self, payload: dict[str, Any]) -> dict[str, Any]:
        return self._post("/keys", payload)

    def register_file(self, payload: dict[str, Any]) -> dict[str, Any]:
        return self._post("/files", payload)

    def store_search_index(self, payload: dict[str, Any]) -> dict[str, Any]:
        return self._post("/search-index", payload)

    def register_search_nonce(self, payload: dict[str, Any]) -> dict[str, Any]:
        return self._post("/search-nonce", payload)

    def search(self, payload: dict[str, Any]) -> dict[str, Any]:
        return self._post("/search-chain", payload)

    def revoke_user(self, user_id: str) -> dict[str, Any]:
        return self._post(f"/users/{user_id}/revoke", {})

    def get_user(self, user_id: str) -> dict[str, Any]:
        return self._get(f"/users/{user_id}")

    def get_file(self, file_id: str) -> dict[str, Any]:
        return self._get(f"/files/{file_id}")
