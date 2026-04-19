"""
Request-scoped context for correlation IDs.
"""

from contextvars import ContextVar
from typing import Optional

_correlation_id: ContextVar[Optional[str]] = ContextVar("correlation_id", default=None)


def set_correlation_id(value: str):
    return _correlation_id.set(value)


def get_correlation_id() -> Optional[str]:
    return _correlation_id.get()


def reset_correlation_id(token) -> None:
    _correlation_id.reset(token)
