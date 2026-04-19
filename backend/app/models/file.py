from __future__ import annotations

import json
from datetime import datetime, timezone
from typing import Any

from pydantic import BaseModel, Field
from sqlalchemy import DateTime, ForeignKey, Integer, String, Text
from sqlalchemy.orm import Mapped, mapped_column, relationship

from app.database import Base


class StoredFile(Base):
    __tablename__ = "files"

    id: Mapped[str] = mapped_column(String(64), primary_key=True)
    user_id: Mapped[str] = mapped_column(ForeignKey("users.id"), index=True)
    filename: Mapped[str] = mapped_column(String(255))
    stored_path: Mapped[str] = mapped_column(String(500))
    output_filename: Mapped[str | None] = mapped_column(String(255), nullable=True)
    content_type: Mapped[str | None] = mapped_column(String(255), nullable=True)
    size_bytes: Mapped[int] = mapped_column(Integer, default=0)
    upload_timestamp: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=lambda: datetime.now(timezone.utc))
    storage_backend: Mapped[str] = mapped_column(String(64), default="local")
    storage_ref: Mapped[str | None] = mapped_column(String(500), nullable=True)
    cid: Mapped[str | None] = mapped_column(String(255), nullable=True)
    ciphertext_version: Mapped[str] = mapped_column(String(32), default="cpabe-hybrid-v1")
    policy_string: Mapped[str | None] = mapped_column(Text, nullable=True)
    policy_hash: Mapped[str | None] = mapped_column(String(128), nullable=True)
    policy_version: Mapped[int] = mapped_column(Integer, default=1)
    file_hash: Mapped[str] = mapped_column(String(128))
    integrity_hash_alg: Mapped[str] = mapped_column(String(32), default="sha256")
    encryption_mode: Mapped[str] = mapped_column(String(64), default="hybrid-policy-wrap")
    key_version: Mapped[int] = mapped_column(Integer, default=1)
    encrypted_metadata_json: Mapped[str] = mapped_column(Text, default="{}")

    user = relationship("User", back_populates="files")
    encryption_jobs = relationship("EncryptionJob", back_populates="stored_file")
    search_entries = relationship("SearchIndexEntry", back_populates="file", cascade="all, delete-orphan")

    @property
    def encrypted_metadata(self) -> dict[str, Any]:
        return json.loads(self.encrypted_metadata_json or "{}")


class EncryptResponse(BaseModel):
    status: str = "success"
    file_id: str
    ciphertext: str
    file_name: str
    policy: str
    keywords: list[str] = Field(default_factory=list)
    file_hash: str
    storage_backend: str
    storage_ref: str | None = None
    cid: str | None = None
    message: str


class DecryptPartialRequest(BaseModel):
    file_id: str


class DecryptPartialResponse(BaseModel):
    status: str = "success"
    partial_ciphertext: dict[str, Any]
    message: str


class DecryptFinalRequest(BaseModel):
    file_id: str
    user_secret_key: dict[str, Any] = Field(default_factory=dict)
    partial_ciphertext: dict[str, Any] = Field(default_factory=dict)


class DecryptFinalResponse(BaseModel):
    status: str = "success"
    file_id: str
    success: bool = True
    plaintext: str
    integrity_verified: bool = True
    file_hash: str
    message: str


class FileMetadataResponse(BaseModel):
    file_id: str
    owner: str
    policy: str
    stored: bool
    filename: str
    content_type: str | None = None
    output_filename: str | None = None
    upload_timestamp: datetime
    file_hash: str
    ciphertext_version: str
    key_version: int
    storage_backend: str
    storage_ref: str | None = None
    cid: str | None = None
    message: str
