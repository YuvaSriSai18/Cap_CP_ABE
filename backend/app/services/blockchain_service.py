from __future__ import annotations

from sqlalchemy.orm import Session

from app.config import settings
from app.models.file import StoredFile
from app.models.search_model import RevocationRecord, SearchAudit
from app.models.system_state import SystemState
from app.models.user import User
from app.providers.blockchain_provider import BlockchainProvider


class BlockchainService:
    def __init__(self, db: Session, blockchain_provider: BlockchainProvider):
        self.db = db
        self.blockchain_provider = blockchain_provider

    def get_stats(self) -> dict:
        return {
            "total_users": self.db.query(User).count(),
            "total_files": self.db.query(StoredFile).count(),
            "total_searches": self.db.query(SearchAudit).count(),
            "total_revocations": self.db.query(RevocationRecord).count(),
            "system_mode": settings.CURRENT_MODE,
            "blockchain_status": "enabled" if self.blockchain_provider.enabled else "local-only",
            "message": "System statistics available",
        }

    def get_system_status(self) -> dict:
        state = self.db.get(SystemState, 1)
        external = self.blockchain_provider.health() if self.blockchain_provider.enabled else {"status": "disabled"}
        return {
            "status": "connected" if self.blockchain_provider.enabled else "disconnected",
            "provider": self.blockchain_provider.provider_name,
            "infrastructure_ready": True,
            "current_mode": state.current_mode if state else settings.CURRENT_MODE,
            "public_params_loaded": bool(state.public_params if state else {}),
            "provider_matrix": state.provider_matrix if state else {},
            "external": external,
            "message": "Hybrid blockchain metadata service status",
        }

    def get_user(self, user_id: str) -> dict:
        user = self.db.get(User, user_id)
        if user is None:
            raise ValueError(f"User {user_id} not found")
        payload = {
            "user_id": user.id,
            "attributes": user.attributes,
            "registered": True,
            "revoked": user.is_revoked,
            "key_version": user.current_key_version,
            "message": "User data retrieved",
        }
        if self.blockchain_provider.enabled:
            try:
                payload["blockchain"] = self.blockchain_provider.get_user(user_id)
            except Exception as exc:
                payload["blockchain"] = {"status": "error", "detail": str(exc)}
        return payload

    def get_file_metadata(self, file_id: str) -> dict:
        stored_file = self.db.get(StoredFile, file_id)
        if stored_file is None:
            raise ValueError(f"File {file_id} not found")
        payload = {
            "file_id": file_id,
            "owner": stored_file.user_id,
            "policy": stored_file.policy_string or "",
            "stored": True,
            "filename": stored_file.filename,
            "content_type": stored_file.content_type,
            "output_filename": stored_file.output_filename,
            "upload_timestamp": stored_file.upload_timestamp,
            "file_hash": stored_file.file_hash,
            "ciphertext_version": stored_file.ciphertext_version,
            "key_version": stored_file.key_version,
            "storage_backend": stored_file.storage_backend,
            "storage_ref": stored_file.storage_ref,
            "cid": stored_file.cid,
            "message": "File metadata retrieved",
        }
        if self.blockchain_provider.enabled:
            try:
                payload["blockchain"] = self.blockchain_provider.get_file(file_id)
            except Exception as exc:
                payload["blockchain"] = {"status": "error", "detail": str(exc)}
        return payload

    def verify_file_integrity(self, file_id: str, file_hash: str) -> dict:
        stored_file = self.db.get(StoredFile, file_id)
        if stored_file is None:
            raise ValueError(f"File {file_id} not found")
        verified = stored_file.file_hash == file_hash
        return {
            "file_id": file_id,
            "expected_hash": file_hash,
            "stored_hash": stored_file.file_hash,
            "verified": verified,
            "message": "File integrity verified" if verified else "File integrity mismatch",
        }
