from __future__ import annotations

from abc import ABC, abstractmethod
from typing import Any


class BlockchainProvider(ABC):
    provider_name: str = "abstract"

    @property
    @abstractmethod
    def enabled(self) -> bool:
        raise NotImplementedError

    @abstractmethod
    def health(self) -> dict[str, Any]:
        raise NotImplementedError

    @abstractmethod
    def register_user(self, payload: dict[str, Any]) -> dict[str, Any]:
        raise NotImplementedError

    @abstractmethod
    def register_key(self, payload: dict[str, Any]) -> dict[str, Any]:
        raise NotImplementedError

    @abstractmethod
    def register_file(self, payload: dict[str, Any]) -> dict[str, Any]:
        raise NotImplementedError

    @abstractmethod
    def store_search_index(self, payload: dict[str, Any]) -> dict[str, Any]:
        raise NotImplementedError

    @abstractmethod
    def register_search_nonce(self, payload: dict[str, Any]) -> dict[str, Any]:
        raise NotImplementedError

    @abstractmethod
    def search(self, payload: dict[str, Any]) -> dict[str, Any]:
        raise NotImplementedError

    @abstractmethod
    def revoke_user(self, user_id: str) -> dict[str, Any]:
        raise NotImplementedError

    @abstractmethod
    def get_user(self, user_id: str) -> dict[str, Any]:
        raise NotImplementedError

    @abstractmethod
    def get_file(self, file_id: str) -> dict[str, Any]:
        raise NotImplementedError
