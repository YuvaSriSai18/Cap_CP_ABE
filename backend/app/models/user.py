from __future__ import annotations

import json
from datetime import datetime, timezone
from typing import Any

from pydantic import BaseModel, ConfigDict, Field
from sqlalchemy import Boolean, DateTime, ForeignKey, Integer, String, Text
from sqlalchemy.orm import Mapped, mapped_column, relationship

from app.database import Base


class User(Base):
    __tablename__ = "users"

    id: Mapped[str] = mapped_column(String(64), primary_key=True)
    name: Mapped[str | None] = mapped_column(String(255), nullable=True)
    email: Mapped[str] = mapped_column(String(255), unique=True, index=True)
    password_hash: Mapped[str | None] = mapped_column(String(255), nullable=True)
    organization: Mapped[str | None] = mapped_column(String(255), nullable=True)
    msp_id: Mapped[str | None] = mapped_column(String(64), nullable=True)
    attributes_json: Mapped[str] = mapped_column(Text, default="[]")
    certificate_pem: Mapped[str | None] = mapped_column(Text, nullable=True)
    token_subject: Mapped[str | None] = mapped_column(String(255), nullable=True)
    token_issuer: Mapped[str | None] = mapped_column(String(255), nullable=True)
    token_metadata_json: Mapped[str] = mapped_column(Text, default="{}")
    is_revoked: Mapped[bool] = mapped_column(Boolean, default=False)
    current_key_version: Mapped[int] = mapped_column(Integer, default=1)
    last_revoked_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
    last_synced_blockchain_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=lambda: datetime.now(timezone.utc))
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        default=lambda: datetime.now(timezone.utc),
        onupdate=lambda: datetime.now(timezone.utc),
    )

    files = relationship("StoredFile", back_populates="user", cascade="all, delete-orphan")
    encryption_jobs = relationship("EncryptionJob", back_populates="user", cascade="all, delete-orphan")
    key_metadata = relationship("KeyMetadata", back_populates="user", cascade="all, delete-orphan")
    attribute_rows = relationship("UserAttribute", back_populates="user", cascade="all, delete-orphan")
    search_audits = relationship("SearchAudit", back_populates="user", cascade="all, delete-orphan")
    revocation_records = relationship("RevocationRecord", back_populates="user", cascade="all, delete-orphan")

    @property
    def attributes(self) -> list[str]:
        return json.loads(self.attributes_json or "[]")

    @property
    def token_metadata(self) -> dict[str, Any]:
        return json.loads(self.token_metadata_json or "{}")


class UserAttribute(Base):
    __tablename__ = "user_attributes"

    id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True)
    user_id: Mapped[str] = mapped_column(ForeignKey("users.id"), index=True)
    attribute_name: Mapped[str] = mapped_column(String(255))
    attribute_normalized: Mapped[str] = mapped_column(String(255), index=True)
    attribute_hash: Mapped[str] = mapped_column(String(128))
    key_version: Mapped[int] = mapped_column(Integer, default=1)
    bound_to_identity: Mapped[bool] = mapped_column(Boolean, default=True)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=lambda: datetime.now(timezone.utc))

    user = relationship("User", back_populates="attribute_rows")


class UserRegisterRequest(BaseModel):
    email: str = Field(..., description="User email address")
    name: str | None = Field(default=None, description="Display name")
    password: str | None = Field(default=None, description="Optional password for local auth metadata")
    organization: str | None = Field(default=None, description="User organization")
    attributes: list[str] = Field(default_factory=list)
    certificate: str | None = Field(default=None)
    private_key_pem: str | None = Field(default=None)
    msp_id: str | None = Field(default=None)


class UserRecordResponse(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    user_id: str
    email: str
    name: str | None = None
    organization: str | None = None
    attributes: list[str] = Field(default_factory=list)
    is_revoked: bool = False
    key_version: int = 1
    created_at: datetime


class UserRegistrationResponse(BaseModel):
    user_id: str
    status: str = "success"
    message: str
    secret_key: dict[str, Any]
    public_key: dict[str, Any] | None = None
    transform_key: dict[str, Any] | None = None
    created_at: datetime
    attributes: list[str] = Field(default_factory=list)
