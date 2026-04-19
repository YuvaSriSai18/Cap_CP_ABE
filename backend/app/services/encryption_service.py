from __future__ import annotations

import hashlib
import json
import re
import uuid
from pathlib import Path
from typing import Any

from sqlalchemy.orm import Session

from app.config import settings
from app.models.encryption_job import EncryptionJob
from app.models.file import StoredFile
from app.models.key_metadata import KeyMetadata
from app.models.search_model import SearchIndexEntry
from app.providers.blockchain_provider import BlockchainProvider
from app.providers.crypto_provider import CryptoProvider
from app.providers.storage_provider import StorageProvider
from app.services.user_service import UserService


def _safe_name(filename: str) -> str:
    cleaned = re.sub(r"[^A-Za-z0-9._-]", "_", filename or "upload.bin")
    return cleaned[:120] or "upload.bin"


class EncryptionService:
    def __init__(
        self,
        db: Session,
        crypto_provider: CryptoProvider,
        blockchain_provider: BlockchainProvider,
        storage_provider: StorageProvider,
    ):
        self.db = db
        self.crypto_provider = crypto_provider
        self.blockchain_provider = blockchain_provider
        self.storage_provider = storage_provider
        self.user_service = UserService(db, crypto_provider, blockchain_provider)

    def encrypt_file(
        self,
        *,
        user_id: str,
        file_name: str,
        content_type: str | None,
        file_bytes: bytes,
        access_policy: str,
        keywords: str | None,
        token_payload: dict[str, Any],
    ) -> dict[str, Any]:
        user = self.user_service.ensure_user(user_id, token_payload)
        if user.is_revoked:
            raise ValueError("Revoked users cannot encrypt new files")

        file_id = f"file-{uuid.uuid4().hex[:12]}"
        safe_name = _safe_name(file_name)
        stored_name = f"{file_id}__{safe_name}"
        stored_path = Path(settings.UPLOAD_DIR) / stored_name
        stored_path.write_bytes(file_bytes)

        keyword_list = [item.strip() for item in (keywords or "").split(",") if item.strip()]
        encrypted = self.crypto_provider.encrypt(
            owner_id=user.id,
            policy=access_policy,
            keywords=keyword_list,
            plaintext=file_bytes,
            key_version=user.current_key_version,
        )
        storage_info = self.storage_provider.put_object(
            object_id=file_id,
            payload=encrypted["encrypted_package"],
        )

        stored_file = StoredFile(
            id=file_id,
            user_id=user.id,
            filename=file_name or safe_name,
            stored_path=str(stored_path),
            output_filename=f"{safe_name}.enc.json",
            content_type=content_type,
            size_bytes=len(file_bytes),
            storage_backend=storage_info["storage_backend"],
            storage_ref=storage_info["storage_ref"],
            cid=storage_info.get("cid"),
            ciphertext_version=self.crypto_provider.ciphertext_version,
            policy_string=access_policy,
            policy_hash=encrypted["encrypted_package"]["policy_hash"],
            policy_version=1,
            file_hash=encrypted["file_hash"],
            integrity_hash_alg=encrypted["encrypted_package"]["integrity_hash_alg"],
            encryption_mode="hybrid-policy-wrap",
            key_version=user.current_key_version,
            encrypted_metadata_json=json.dumps(
                {
                    "keyword_digests": encrypted["keyword_digests"],
                    "trust_model": self.crypto_provider.trust_model,
                    "owner_id": user.id,
                }
            ),
        )
        job = EncryptionJob(
            id=f"job-{uuid.uuid4().hex[:12]}",
            user_id=user.id,
            stored_file_id=file_id,
            original_filename=file_name or safe_name,
            content_type=content_type,
            encryption_status="completed",
            access_policy=access_policy,
            keywords_json=json.dumps(encrypted["keywords"]),
            file_hash=encrypted["file_hash"],
            ciphertext_preview=encrypted["ciphertext_preview"],
            ciphertext_version=self.crypto_provider.ciphertext_version,
            provider_name=self.crypto_provider.provider_name,
            storage_backend=storage_info["storage_backend"],
            storage_ref=storage_info["storage_ref"],
            artifact_metadata_json=json.dumps(
                {
                    "cid": storage_info.get("cid"),
                    "keyword_count": len(encrypted["keywords"]),
                }
            ),
        )
        key_metadata = KeyMetadata(
            id=f"key-{uuid.uuid4().hex[:12]}",
            user_id=user.id,
            policy_string=access_policy,
            key_type="encryption-policy",
            key_scope="CT",
            key_version=user.current_key_version,
            derived_key_metadata_json=json.dumps(
                {
                    "file_id": file_id,
                    "keywords": encrypted["keywords"],
                    "content_type": content_type,
                    "ciphertext_version": self.crypto_provider.ciphertext_version,
                }
            ),
        )
        self.db.add(stored_file)
        self.db.add(job)
        self.db.add(key_metadata)

        for index, (keyword, digest) in enumerate(zip(encrypted["keywords"], encrypted["keyword_digests"], strict=False)):
            self.db.add(SearchIndexEntry(
                id=f"idx-{uuid.uuid4().hex[:12]}",
                file_id=file_id,
                owner_id=user.id,
                keyword_normalized=keyword,
                keyword_digest=digest,
                keyword_slot=index,
                policy_snapshot=access_policy,
                key_version=user.current_key_version,
            ))
        self.db.commit()

        chain_file = {"status": "disabled"}
        if self.blockchain_provider.enabled:
            try:
                file_payload = {
                    "fileId": file_id,
                    "ownerId": user.id,
                    "policy": access_policy,
                    "fileHash": encrypted["file_hash"],
                    "storagePath": storage_info["storage_ref"],
                    "fileName": file_name or safe_name,
                    "storageBackend": storage_info["storage_backend"],
                }
                if storage_info.get("cid"):
                    file_payload["cid"] = storage_info["cid"]
                chain_file = self.blockchain_provider.register_file(file_payload)
                for digest in encrypted["keyword_digests"]:
                    self.blockchain_provider.store_search_index({
                        "fileId": file_id,
                        "policy": access_policy,
                        "keywordDigest": digest,
                    })
            except Exception as exc:
                chain_file = {"status": "error", "detail": str(exc)}

        return {
            "status": "success",
            "file_id": file_id,
            "ciphertext": encrypted["ciphertext_preview"],
            "file_name": file_name or safe_name,
            "policy": access_policy,
            "keywords": encrypted["keywords"],
            "file_hash": encrypted["file_hash"],
            "storage_backend": storage_info["storage_backend"],
            "storage_ref": storage_info["storage_ref"],
            "cid": storage_info.get("cid"),
            "message": "File encrypted, indexed, and stored off-chain",
            "blockchain": chain_file,
        }

    def get_job_by_file_id(self, file_id: str) -> EncryptionJob | None:
        return self.db.query(EncryptionJob).filter(EncryptionJob.stored_file_id == file_id).order_by(EncryptionJob.created_at.desc()).first()
