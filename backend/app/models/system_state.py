from __future__ import annotations

import json
from datetime import datetime, timezone
from typing import Any

from sqlalchemy import DateTime, Integer, String, Text
from sqlalchemy.orm import Mapped, mapped_column

from app.database import Base


class SystemState(Base):
    __tablename__ = "system_state"

    id: Mapped[int] = mapped_column(Integer, primary_key=True, default=1)
    service_status: Mapped[str] = mapped_column(String(64), default="healthy")
    last_initialized_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=lambda: datetime.now(timezone.utc))
    current_mode: Mapped[str] = mapped_column(String(64), default="hybrid-abe")
    details_json: Mapped[str] = mapped_column(Text, default="{}")
    public_params_json: Mapped[str] = mapped_column(Text, default="{}")
    provider_matrix_json: Mapped[str] = mapped_column(Text, default="{}")

    @property
    def details(self) -> dict[str, Any]:
        return json.loads(self.details_json or "{}")

    @property
    def public_params(self) -> dict[str, Any]:
        return json.loads(self.public_params_json or "{}")

    @property
    def provider_matrix(self) -> dict[str, Any]:
        return json.loads(self.provider_matrix_json or "{}")
