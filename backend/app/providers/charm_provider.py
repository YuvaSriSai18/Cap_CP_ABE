from __future__ import annotations

from typing import Any

from app.providers.crypto_provider import CryptoProvider


class CharmCryptoProvider(CryptoProvider):
    provider_name = "charm"
    ciphertext_version = "cpabe-charm-v1"
    trust_model = "Future real pairing-based provider. This stub exists to preserve the pluggable interface."

    def __init__(self) -> None:
        self._import_error = "Charm-Crypto runtime is not available in the active environment"

    def setup(self) -> dict[str, Any]:
        raise RuntimeError(self._import_error)

    def keygen(self, *, user_id: str, attributes: list[str], key_version: int) -> dict[str, Any]:
        raise RuntimeError(self._import_error)

    def encrypt(
        self,
        *,
        owner_id: str,
        policy: str,
        keywords: list[str],
        plaintext: bytes,
        key_version: int,
    ) -> dict[str, Any]:
        raise RuntimeError(self._import_error)

    def generate_trapdoor(self, *, secret_key: dict[str, Any], keyword: str, nonce: str, timestamp_iso: str) -> dict[str, Any]:
        raise RuntimeError(self._import_error)

    def partial_decrypt(
        self,
        *,
        encrypted_payload: dict[str, Any],
        user_attributes: list[str],
        public_key: dict[str, Any],
        transform_key: dict[str, Any] | None,
        user_id: str,
    ) -> dict[str, Any]:
        raise RuntimeError(self._import_error)

    def final_decrypt(
        self,
        *,
        secret_key: dict[str, Any],
        encrypted_payload: dict[str, Any],
        partial_ciphertext: dict[str, Any],
    ) -> bytes:
        raise RuntimeError(self._import_error)
