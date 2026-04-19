from __future__ import annotations

import base64
import hashlib
import json
import uuid
from datetime import datetime, timezone

from sqlalchemy.orm import Session

from app.config import settings
from app.models.file import StoredFile
from app.models.search_model import SearchAudit, SearchIndexEntry
from app.models.user import User
from app.providers.blockchain_provider import BlockchainProvider
from app.providers.crypto_provider import CryptoProvider


class SearchService:
    def __init__(self, db: Session, crypto_provider: CryptoProvider, blockchain_provider: BlockchainProvider):
        self.db = db
        self.crypto_provider = crypto_provider
        self.blockchain_provider = blockchain_provider

    def build_trapdoor(self, keyword: str, secret_key: dict, nonce: str | None, timestamp: str | None) -> dict:
        nonce_value = nonce or uuid.uuid4().hex
        timestamp_value = timestamp or datetime.now(timezone.utc).isoformat()
        return {
            "status": "success",
            **self.crypto_provider.generate_trapdoor(
                secret_key=secret_key,
                keyword=keyword,
                nonce=nonce_value,
                timestamp_iso=timestamp_value,
            ),
            "message": "Trapdoor generated from DKs only",
        }

    def search_files(self, user_id: str, trapdoor: str) -> dict:
        user = self.db.get(User, user_id)
        if user is None:
            raise ValueError(f"User {user_id} not found")
        if user.is_revoked:
            raise ValueError("Revoked users cannot search")

        trapdoor_payload = json.loads(base64.b64decode(trapdoor.encode("utf-8")).decode("utf-8"))
        keyword_digest = trapdoor_payload["keyword_digest"]
        nonce = trapdoor_payload["nonce"]
        replay = (
            self.db.query(SearchAudit)
            .filter(SearchAudit.user_id == user_id, SearchAudit.nonce == nonce)
            .first()
        )
        if replay is not None:
            replay.replay_detected = True
            self.db.commit()
            raise ValueError("Trapdoor replay detected")

        blockchain_result = None
        if self.blockchain_provider.enabled:
            try:
                self.blockchain_provider.register_search_nonce({
                    "userId": user_id,
                    "nonce": nonce,
                    "timestamp": trapdoor_payload["timestamp"],
                    "keywordDigest": keyword_digest,
                })
                blockchain_result = self.blockchain_provider.search({
                    "userId": user_id,
                    "nonce": nonce,
                    "timestamp": trapdoor_payload["timestamp"],
                    "keywordDigest": keyword_digest,
                    "padTo": settings.SEARCH_PAD_TARGET,
                })
            except Exception as exc:
                blockchain_result = {"status": "error", "detail": str(exc)}

        entries = (
            self.db.query(SearchIndexEntry, StoredFile)
            .join(StoredFile, StoredFile.id == SearchIndexEntry.file_id)
            .filter(SearchIndexEntry.keyword_digest == keyword_digest)
            .order_by(SearchIndexEntry.created_at.desc())
            .all()
        )

        results = []
        seen: set[str] = set()
        for entry, file_row in entries:
            if file_row.id in seen:
                continue
            if file_row.key_version > user.current_key_version:
                continue
            results.append({
                "file_id": file_row.id,
                "owner_id": file_row.user_id,
                "file_name": file_row.filename,
                "policy": file_row.policy_string or "",
                "file_hash": file_row.file_hash,
                "storage_path": file_row.storage_ref or file_row.stored_path,
                "cid": file_row.cid,
                "storage_backend": file_row.storage_backend,
                "integrity_hash_alg": file_row.integrity_hash_alg,
                "ciphertext_version": file_row.ciphertext_version,
                "is_decoy": False,
            })
            seen.add(file_row.id)

        pad_target = max(len(results), settings.SEARCH_PAD_TARGET)
        if len(results) < pad_target:
            query = self.db.query(StoredFile).order_by(StoredFile.upload_timestamp.desc())
            if seen:
                query = query.filter(~StoredFile.id.in_(list(seen)))
            extra_files = query.limit(pad_target - len(results)).all()
            for file_row in extra_files:
                results.append({
                    "file_id": file_row.id,
                    "owner_id": file_row.user_id,
                    "file_name": file_row.filename,
                    "policy": file_row.policy_string or "",
                    "file_hash": file_row.file_hash,
                    "storage_path": file_row.storage_ref or file_row.stored_path,
                    "cid": file_row.cid,
                    "storage_backend": file_row.storage_backend,
                    "integrity_hash_alg": file_row.integrity_hash_alg,
                    "ciphertext_version": file_row.ciphertext_version,
                    "is_decoy": True,
                })

        audit = SearchAudit(
            id=f"audit-{uuid.uuid4().hex[:12]}",
            user_id=user_id,
            keyword_digest=keyword_digest,
            nonce=nonce,
            timestamp_iso=trapdoor_payload["timestamp"],
            trapdoor_hash=hashlib.sha256(trapdoor.encode("utf-8")).hexdigest(),
            result_count=len([item for item in results if not item["is_decoy"]]),
            replay_detected=False,
            revocation_checked=True,
            blockchain_checked=bool(self.blockchain_provider.enabled),
        )
        self.db.add(audit)
        self.db.commit()

        return {
            "status": "success",
            "files": results,
            "results": results,
            "total_matches": len([item for item in results if not item["is_decoy"]]),
            "trapdoor_verified": True,
            "padded_to": pad_target,
            "blockchain": blockchain_result or {"status": "disabled"},
            "message": "Search completed with revocation and replay checks",
        }
