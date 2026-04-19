from __future__ import annotations

import base64
import json
from functools import lru_cache
from typing import Any

from fastapi import Depends, Header
from sqlalchemy.orm import Session

from app.config import settings
from app.database import get_db
from app.providers.blockchain_provider import BlockchainProvider
from app.providers.charm_provider import CharmCryptoProvider
from app.providers.crypto_provider import CryptoProvider
from app.providers.fabric_provider import FabricBlockchainProvider
from app.providers.fallback_provider import FallbackHybridCryptoProvider
from app.providers.ipfs_provider import IPFSStorageProvider
from app.providers.storage_provider import LocalStorageProvider, StorageProvider
from app.services.blockchain_service import BlockchainService
from app.services.decryption_service import DecryptionService
from app.services.encryption_service import EncryptionService
from app.services.search_service import SearchService
from app.services.user_service import UserService


class LocalBlockchainProvider(BlockchainProvider):
    provider_name = "local"

    @property
    def enabled(self) -> bool:
        return False

    def health(self) -> dict[str, Any]:
        return {"status": "disabled", "provider": self.provider_name}

    def register_user(self, payload: dict[str, Any]) -> dict[str, Any]:
        return {"status": "disabled", "provider": self.provider_name, "payload": payload}

    def register_key(self, payload: dict[str, Any]) -> dict[str, Any]:
        return {"status": "disabled", "provider": self.provider_name, "payload": payload}

    def register_file(self, payload: dict[str, Any]) -> dict[str, Any]:
        return {"status": "disabled", "provider": self.provider_name, "payload": payload}

    def store_search_index(self, payload: dict[str, Any]) -> dict[str, Any]:
        return {"status": "disabled", "provider": self.provider_name, "payload": payload}

    def register_search_nonce(self, payload: dict[str, Any]) -> dict[str, Any]:
        return {"status": "disabled", "provider": self.provider_name, "payload": payload}

    def search(self, payload: dict[str, Any]) -> dict[str, Any]:
        return {"status": "disabled", "provider": self.provider_name, "payload": payload}

    def revoke_user(self, user_id: str) -> dict[str, Any]:
        return {"status": "disabled", "provider": self.provider_name, "user_id": user_id}

    def get_user(self, user_id: str) -> dict[str, Any]:
        return {"status": "disabled", "provider": self.provider_name, "user_id": user_id}

    def get_file(self, file_id: str) -> dict[str, Any]:
        return {"status": "disabled", "provider": self.provider_name, "file_id": file_id}


def _decode_token_payload(token: str) -> dict[str, Any]:
    parts = token.split(".")
    if len(parts) < 2:
        return {}
    payload = parts[1]
    padding = "=" * (-len(payload) % 4)
    try:
        decoded = base64.urlsafe_b64decode(payload + padding).decode("utf-8")
        data = json.loads(decoded)
        return data if isinstance(data, dict) else {}
    except Exception:
        return {}


def get_token_payload(authorization: str | None = Header(default=None, alias="Authorization")) -> dict[str, Any]:
    if not authorization or not authorization.startswith("Bearer "):
        return {"sub": "demo-user", "mode": "local"}
    token = authorization.replace("Bearer ", "", 1).strip()
    payload = _decode_token_payload(token)
    if not payload.get("sub"):
        payload["sub"] = "demo-user"
    return payload


def get_current_user_id(
    token_payload: dict[str, Any] = Depends(get_token_payload),
    x_user_id: str | None = Header(default=None, alias="X-User-Id"),
) -> str:
    # In local/demo mode and decode-only JWT mode, allow explicit identity override from trusted local UI.
    if x_user_id and (settings.BLOCKCHAIN_PROVIDER != "fabric" or settings.JWT_DECODE_ONLY):
        return x_user_id.strip().lower()
    return str(token_payload.get("sub") or "demo-user")


@lru_cache(maxsize=1)
def get_crypto_provider() -> CryptoProvider:
    if settings.CRYPTO_PROVIDER == "charm":
        return CharmCryptoProvider()
    return FallbackHybridCryptoProvider()


@lru_cache(maxsize=1)
def get_blockchain_provider() -> BlockchainProvider:
    if settings.BLOCKCHAIN_PROVIDER == "fabric":
        return FabricBlockchainProvider()
    return LocalBlockchainProvider()


@lru_cache(maxsize=1)
def get_storage_provider() -> StorageProvider:
    if settings.STORAGE_PROVIDER == "ipfs":
        return IPFSStorageProvider()
    return LocalStorageProvider()


def get_user_service(db: Session = Depends(get_db)) -> UserService:
    return UserService(db, get_crypto_provider(), get_blockchain_provider())


def get_encryption_service(db: Session = Depends(get_db)) -> EncryptionService:
    return EncryptionService(db, get_crypto_provider(), get_blockchain_provider(), get_storage_provider())


def get_decryption_service(db: Session = Depends(get_db)) -> DecryptionService:
    return DecryptionService(db, get_crypto_provider(), get_blockchain_provider(), get_storage_provider())


def get_search_service(db: Session = Depends(get_db)) -> SearchService:
    return SearchService(db, get_crypto_provider(), get_blockchain_provider())


def get_blockchain_service(db: Session = Depends(get_db)) -> BlockchainService:
    return BlockchainService(db, get_blockchain_provider())
