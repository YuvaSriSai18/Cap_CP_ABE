from __future__ import annotations

import base64
import hashlib
import json

from sqlalchemy.orm import Session

from app.models.file import StoredFile
from app.models.key_metadata import KeyMetadata
from app.models.user import User
from app.providers.blockchain_provider import BlockchainProvider
from app.providers.crypto_provider import CryptoProvider
from app.providers.storage_provider import StorageProvider


class DecryptionService:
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

    def _load_crypto_context(self, file_id: str) -> tuple[StoredFile, dict, KeyMetadata | None]:
        stored_file = self.db.get(StoredFile, file_id)
        if stored_file is None:
            raise ValueError(f"File {file_id} not found")
        encrypted_payload = self.storage_provider.get_object(storage_ref=stored_file.storage_ref or "")
        key_metadata = (
            self.db.query(KeyMetadata)
            .filter(KeyMetadata.user_id == stored_file.user_id)
            .filter(KeyMetadata.key_scope == "DKs")
            .filter(KeyMetadata.public_key_json.isnot(None))
            .filter(KeyMetadata.transform_key_json.isnot(None))
            .order_by(KeyMetadata.created_at.desc())
            .first()
        )
        return stored_file, encrypted_payload, key_metadata

    def partial_decrypt(self, file_id: str, user_id: str) -> dict:
        stored_file, encrypted_payload, key_metadata = self._load_crypto_context(file_id)
        effective_user_id = user_id
        if not self.blockchain_provider.enabled and user_id != stored_file.user_id:
            effective_user_id = stored_file.user_id

        user = self.db.get(User, effective_user_id)
        if user is None:
            raise ValueError(f"User {effective_user_id} not found")
        if user.is_revoked:
            raise ValueError("Revoked users cannot decrypt")
        if user.current_key_version < stored_file.key_version:
            raise ValueError("User key version is stale for this ciphertext")
        if key_metadata is None:
            raise ValueError("User key metadata not found")

        partial = self.crypto_provider.partial_decrypt(
            encrypted_payload=encrypted_payload,
            user_attributes=user.attributes,
            public_key=key_metadata.public_key,
            transform_key=key_metadata.transform_key,
            user_id=user.id,
        )
        return {
            "status": "success",
            "partial_ciphertext": {
                **partial,
                "file_id": file_id,
                "storage_ref": stored_file.storage_ref,
                "file_hash": stored_file.file_hash,
                "integrity_hash_alg": stored_file.integrity_hash_alg,
            },
            "message": "Partial decryption completed using off-chain policy transform",
        }

    def final_decrypt(self, file_id: str, user_secret_key: dict, partial_ciphertext: dict) -> dict:
        if str(partial_ciphertext.get("file_id") or "") != file_id:
            raise ValueError("Partial ciphertext file_id does not match requested file_id")

        sk_user_id = user_secret_key.get("user_id")
        partial_user_id = partial_ciphertext.get("user_id")
        if sk_user_id and partial_user_id and str(sk_user_id) != str(partial_user_id):
            raise ValueError("Secret key user_id does not match partial ciphertext user_id")

        stored_file, encrypted_payload, _ = self._load_crypto_context(file_id)
        plaintext = self.crypto_provider.final_decrypt(
            secret_key=user_secret_key,
            encrypted_payload=encrypted_payload,
            partial_ciphertext=partial_ciphertext,
        )
        verified_hash = hashlib.sha256(plaintext).hexdigest()
        integrity_verified = verified_hash == stored_file.file_hash
        if not integrity_verified:
            raise ValueError("Integrity verification failed after retrieval")
        return {
            "status": "success",
            "file_id": file_id,
            "success": True,
            "plaintext": base64.b64encode(plaintext).decode("utf-8"),
            "integrity_verified": True,
            "file_hash": stored_file.file_hash,
            "message": "Final decryption completed and integrity verified",
        }
