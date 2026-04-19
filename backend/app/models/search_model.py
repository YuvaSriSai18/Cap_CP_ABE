from __future__ import annotations

from datetime import datetime, timezone
from typing import Any

from pydantic import BaseModel, Field
from sqlalchemy import Boolean, DateTime, ForeignKey, Integer, String, Text
from sqlalchemy.orm import Mapped, mapped_column, relationship

from app.database import Base


class SearchIndexEntry(Base):
    __tablename__ = "search_index_entries"

    id: Mapped[str] = mapped_column(String(64), primary_key=True)
    file_id: Mapped[str] = mapped_column(ForeignKey("files.id"), index=True)
    owner_id: Mapped[str] = mapped_column(String(64), index=True)
    keyword_normalized: Mapped[str] = mapped_column(String(255))
    keyword_digest: Mapped[str] = mapped_column(String(128), index=True)
    keyword_slot: Mapped[int] = mapped_column(Integer, default=0)
    policy_snapshot: Mapped[str] = mapped_column(Text)
    key_version: Mapped[int] = mapped_column(Integer, default=1)
    blockchain_anchor: Mapped[str | None] = mapped_column(String(255), nullable=True)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=lambda: datetime.now(timezone.utc))

    file = relationship("StoredFile", back_populates="search_entries")


class SearchAudit(Base):
    __tablename__ = "search_audits"

    id: Mapped[str] = mapped_column(String(64), primary_key=True)
    user_id: Mapped[str] = mapped_column(ForeignKey("users.id"), index=True)
    keyword_digest: Mapped[str] = mapped_column(String(128), index=True)
    nonce: Mapped[str] = mapped_column(String(128), index=True)
    timestamp_iso: Mapped[str] = mapped_column(String(64))
    trapdoor_hash: Mapped[str] = mapped_column(String(128))
    result_count: Mapped[int] = mapped_column(Integer, default=0)
    replay_detected: Mapped[bool] = mapped_column(Boolean, default=False)
    revocation_checked: Mapped[bool] = mapped_column(Boolean, default=True)
    blockchain_checked: Mapped[bool] = mapped_column(Boolean, default=False)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=lambda: datetime.now(timezone.utc))

    user = relationship("User", back_populates="search_audits")


class RevocationRecord(Base):
    __tablename__ = "revocation_records"

    id: Mapped[str] = mapped_column(String(64), primary_key=True)
    user_id: Mapped[str] = mapped_column(ForeignKey("users.id"), index=True)
    reason: Mapped[str] = mapped_column(Text)
    revoked_by: Mapped[str] = mapped_column(String(64))
    old_key_version: Mapped[int] = mapped_column(Integer)
    new_key_version: Mapped[int] = mapped_column(Integer)
    blockchain_anchor: Mapped[str | None] = mapped_column(String(255), nullable=True)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=lambda: datetime.now(timezone.utc))

    user = relationship("User", back_populates="revocation_records")


class SearchTrapdoorRequest(BaseModel):
    keyword: str = Field(..., min_length=1, max_length=128)
    user_secret_key: dict[str, Any] = Field(..., description="User-side DKs payload")
    nonce: str | None = Field(None, max_length=128)
    timestamp: str | None = Field(None, max_length=64)


class SearchTrapdoorResponse(BaseModel):
    trapdoor: str
    trapdoor_payload: dict[str, Any]
    message: str = "Trapdoor generated successfully"


class SearchRequest(BaseModel):
    trapdoor: str = Field(..., description="Base64 encoded trapdoor payload")


class SearchResultFile(BaseModel):
    file_id: str
    owner_id: str
    file_name: str | None = None
    policy: str
    file_hash: str
    storage_path: str
    is_decoy: bool = False
    cid: str | None = None
    storage_backend: str | None = None
    integrity_hash_alg: str = "sha256"
    ciphertext_version: str = "cpabe-hybrid-v1"


class SearchResponse(BaseModel):
    total_matches: int
    files: list[SearchResultFile]
    results: list[SearchResultFile]
    trapdoor_verified: bool = True
    message: str = "Search completed successfully"
    padded_to: int = 0
