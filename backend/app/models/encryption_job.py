from __future__ import annotations

import json
from datetime import datetime, timezone
from typing import Any

from sqlalchemy import DateTime, ForeignKey, String, Text
from sqlalchemy.orm import Mapped, mapped_column, relationship

from app.database import Base


class EncryptionJob(Base):
    __tablename__ = "encryption_jobs"

    id: Mapped[str] = mapped_column(String(64), primary_key=True)
    user_id: Mapped[str] = mapped_column(ForeignKey("users.id"), index=True)
    stored_file_id: Mapped[str] = mapped_column(ForeignKey("files.id"), index=True)
    original_filename: Mapped[str] = mapped_column(String(255))
    content_type: Mapped[str | None] = mapped_column(String(255), nullable=True)
    encryption_status: Mapped[str] = mapped_column(String(64), default="completed")
    access_policy: Mapped[str | None] = mapped_column(Text, nullable=True)
    keywords_json: Mapped[str] = mapped_column(Text, default="[]")
    file_hash: Mapped[str] = mapped_column(String(128))
    ciphertext_preview: Mapped[str] = mapped_column(Text)
    ciphertext_version: Mapped[str] = mapped_column(String(32), default="cpabe-hybrid-v1")
    provider_name: Mapped[str] = mapped_column(String(64), default="fallback")
    storage_backend: Mapped[str] = mapped_column(String(64), default="local")
    storage_ref: Mapped[str | None] = mapped_column(String(500), nullable=True)
    artifact_metadata_json: Mapped[str] = mapped_column(Text, default="{}")
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=lambda: datetime.now(timezone.utc))

    user = relationship("User", back_populates="encryption_jobs")
    stored_file = relationship("StoredFile", back_populates="encryption_jobs")

    @property
    def keywords(self) -> list[str]:
        return json.loads(self.keywords_json or "[]")

    @property
    def artifact_metadata(self) -> dict[str, Any]:
        return json.loads(self.artifact_metadata_json or "{}")
