from __future__ import annotations

from abc import ABC, abstractmethod
from typing import Any


class CryptoProvider(ABC):
    provider_name: str = "abstract"
    ciphertext_version: str = "unknown"
    trust_model: str = "unspecified"

    @abstractmethod
    def setup(self) -> dict[str, Any]:
        raise NotImplementedError

    @abstractmethod
    def keygen(self, *, user_id: str, attributes: list[str], key_version: int) -> dict[str, Any]:
        raise NotImplementedError

    @abstractmethod
    def encrypt(
        self,
        *,
        owner_id: str,
        policy: str,
        keywords: list[str],
        plaintext: bytes,
        key_version: int,
    ) -> dict[str, Any]:
        raise NotImplementedError

    @abstractmethod
    def generate_trapdoor(
        self,
        *,
        secret_key: dict[str, Any],
        keyword: str,
        nonce: str,
        timestamp_iso: str,
    ) -> dict[str, Any]:
        raise NotImplementedError

    @abstractmethod
    def partial_decrypt(
        self,
        *,
        encrypted_payload: dict[str, Any],
        user_attributes: list[str],
        public_key: dict[str, Any],
        transform_key: dict[str, Any] | None,
        user_id: str,
    ) -> dict[str, Any]:
        raise NotImplementedError

    @abstractmethod
    def final_decrypt(
        self,
        *,
        secret_key: dict[str, Any],
        encrypted_payload: dict[str, Any],
        partial_ciphertext: dict[str, Any],
    ) -> bytes:
        raise NotImplementedError
