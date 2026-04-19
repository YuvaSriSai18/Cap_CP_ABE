from __future__ import annotations

from pathlib import Path

from app.config import settings


def build_storage_path(file_id: str, filename: str) -> Path:
    safe_name = Path(filename or "upload.bin").name
    settings.ensure_directories()
    return settings.UPLOAD_DIR / f"{file_id}__{safe_name}"
