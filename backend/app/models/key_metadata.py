from __future__ import annotations

import json
from datetime import datetime, timezone
from typing import Any

from pydantic import BaseModel, Field
from sqlalchemy import DateTime, ForeignKey, Integer, String, Text
from sqlalchemy.orm import Mapped, mapped_column, relationship

from app.database import Base


class KeyMetadata(Base):
    __tablename__ = "key_metadata"

    id: Mapped[str] = mapped_column(String(64), primary_key=True)
    user_id: Mapped[str] = mapped_column(ForeignKey("users.id"), index=True)
    policy_string: Mapped[str | None] = mapped_column(Text, nullable=True)
    key_type: Mapped[str] = mapped_column(String(64), default="secret-key")
    key_scope: Mapped[str] = mapped_column(String(32), default="DKs")
    key_version: Mapped[int] = mapped_column(Integer, default=1)
    derived_key_metadata_json: Mapped[str] = mapped_column(Text, default="{}")
    public_key_json: Mapped[str | None] = mapped_column(Text, nullable=True)
    transform_key_json: Mapped[str | None] = mapped_column(Text, nullable=True)
    blockchain_anchor: Mapped[str | None] = mapped_column(String(255), nullable=True)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=lambda: datetime.now(timezone.utc))

    user = relationship("User", back_populates="key_metadata")

    @property
    def derived_key_metadata(self) -> dict[str, Any]:
        return json.loads(self.derived_key_metadata_json or "{}")

    @property
    def public_key(self) -> dict[str, Any]:
        return json.loads(self.public_key_json or "{}")

    @property
    def transform_key(self) -> dict[str, Any]:
        return json.loads(self.transform_key_json or "{}")


class KeyGenerationResponse(BaseModel):
    user_id: str
    status: str = "success"
    message: str
    secret_key: dict[str, Any]
    public_key: dict[str, Any] | None = None
    transform_key: dict[str, Any] | None = None
    attributes: list[str] = Field(default_factory=list)
