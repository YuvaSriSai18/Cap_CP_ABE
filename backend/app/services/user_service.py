from __future__ import annotations

import hashlib
import json
import secrets
import uuid
from datetime import datetime, timezone
from typing import Any

from sqlalchemy.orm import Session

from app.models.key_metadata import KeyMetadata
from app.models.user import User, UserAttribute, UserRegisterRequest
from app.providers.blockchain_provider import BlockchainProvider
from app.providers.crypto_provider import CryptoProvider


def _hash_password(password: str | None) -> str | None:
    if not password:
        return None
    salt = secrets.token_hex(16)
    digest = hashlib.pbkdf2_hmac("sha256", password.encode("utf-8"), salt.encode("utf-8"), 120000)
    return f"pbkdf2_sha256${salt}${digest.hex()}"


def normalize_attribute(value: str) -> str:
    return value.strip().lower()


class UserService:
    def __init__(self, db: Session, crypto_provider: CryptoProvider, blockchain_provider: BlockchainProvider):
        self.db = db
        self.crypto_provider = crypto_provider
        self.blockchain_provider = blockchain_provider

    def ensure_user(self, user_id: str, token_payload: dict[str, Any] | None = None) -> User:
        user = self.db.get(User, user_id)
        if user:
            return user
        payload = token_payload or {}
        user = User(
            id=user_id,
            name=payload.get("name"),
            email=f"{user_id}@local.dev",
            password_hash=None,
            organization=payload.get("organization"),
            attributes_json="[]",
            msp_id=payload.get("msp_id"),
            token_subject=payload.get("sub", user_id),
            token_issuer=payload.get("iss"),
            token_metadata_json=json.dumps(payload),
        )
        self.db.add(user)
        self.db.commit()
        self.db.refresh(user)
        return user

    def _replace_attributes(self, user: User, attributes: list[str]) -> None:
        normalized = [normalize_attribute(attribute) for attribute in attributes if attribute.strip()]
        user.attributes_json = json.dumps(normalized)
        self.db.query(UserAttribute).filter(UserAttribute.user_id == user.id).delete()
        for attribute in normalized:
            self.db.add(UserAttribute(
                user_id=user.id,
                attribute_name=attribute,
                attribute_normalized=attribute,
                attribute_hash=hashlib.sha256(f"{user.id}:{user.current_key_version}:{attribute}".encode("utf-8")).hexdigest(),
                key_version=user.current_key_version,
                bound_to_identity=True,
            ))

    @staticmethod
    def _fabric_certificate(certificate: str | None, user_id: str) -> str:
        cert = (certificate or "").strip()
        if len(cert) >= 64:
            return cert
        # Fabric gateway schema requires a non-trivial certificate string; use a deterministic dev placeholder.
        return f"DEV-CERT-{user_id}-" + ("X" * 96)

    def register_user(self, user_id: str, payload: UserRegisterRequest, token_payload: dict[str, Any]) -> dict[str, Any]:
        user = self.db.get(User, user_id)
        created_at = datetime.now(timezone.utc)

        if user is None:
            user = User(
                id=user_id,
                name=payload.name,
                email=payload.email,
                password_hash=_hash_password(payload.password),
                organization=payload.organization,
                msp_id=payload.msp_id,
                certificate_pem=payload.certificate,
                token_subject=token_payload.get("sub", user_id),
                token_issuer=token_payload.get("iss"),
                token_metadata_json=json.dumps(token_payload),
                created_at=created_at,
                updated_at=created_at,
                current_key_version=1,
            )
            self.db.add(user)
            self.db.flush()
        else:
            user.name = payload.name
            user.email = payload.email
            user.password_hash = _hash_password(payload.password) if payload.password else user.password_hash
            user.organization = payload.organization
            user.msp_id = payload.msp_id
            user.certificate_pem = payload.certificate
            user.token_subject = token_payload.get("sub", user_id)
            user.token_issuer = token_payload.get("iss")
            user.token_metadata_json = json.dumps(token_payload)
            user.updated_at = created_at

        self._replace_attributes(user, payload.attributes)

        key_bundle = self.crypto_provider.keygen(
            user_id=user.id,
            attributes=user.attributes,
            key_version=user.current_key_version,
        )
        key_metadata = KeyMetadata(
            id=f"key-{uuid.uuid4().hex[:12]}",
            user_id=user.id,
            policy_string=None,
            key_type="user-registration",
            key_scope="DKs",
            key_version=user.current_key_version,
            derived_key_metadata_json=json.dumps(
                {
                    "certificate_present": bool(payload.certificate),
                    "private_key_present": bool(payload.private_key_pem),
                    "msp_id": payload.msp_id,
                    "provider": self.crypto_provider.provider_name,
                    "trust_model": self.crypto_provider.trust_model,
                }
            ),
            public_key_json=json.dumps(key_bundle["public_key"]),
            transform_key_json=json.dumps(key_bundle["transform_key"]),
        )
        self.db.add(key_metadata)
        self.db.commit()
        self.db.refresh(user)

        blockchain_status = {"status": "disabled"}
        if self.blockchain_provider.enabled:
            try:
                register_payload = {
                    "userId": user.id,
                    "attributes": user.attributes,
                    "certificate": self._fabric_certificate(payload.certificate, user.id),
                    "email": payload.email,
                }
                if payload.organization:
                    register_payload["organization"] = payload.organization
                blockchain_status = self.blockchain_provider.register_user(register_payload)
                key_register = self.blockchain_provider.register_key({
                    "userId": user.id,
                    "AK": key_bundle["public_key"]["transform_digest"],
                    "K": key_bundle["public_key"]["public_key"],
                    "L": key_bundle["transform_key"]["transform_hint"],
                    "attributes": {
                        attribute: hashlib.sha256(f"{user.current_key_version}:{attribute}".encode("utf-8")).hexdigest()
                        for attribute in user.attributes
                    },
                })
                if key_register.get("txId"):
                    key_metadata.blockchain_anchor = key_register["txId"]
                    self.db.commit()
            except Exception as exc:
                blockchain_status = {"status": "error", "detail": str(exc)}

        return {
            "status": "success",
            "user_id": user.id,
            "message": "User registration recorded with key generation",
            "secret_key": key_bundle["secret_key"],
            "public_key": key_bundle["public_key"],
            "transform_key": key_bundle["transform_key"],
            "created_at": user.created_at,
            "attributes": user.attributes,
            "key_version": user.current_key_version,
            "blockchain": blockchain_status,
        }

    def revoke_user(self, user_id: str, revoked_by: str, reason: str) -> dict[str, Any]:
        from app.models.search_model import RevocationRecord

        user = self.db.get(User, user_id)
        if user is None:
            raise ValueError(f"User {user_id} not found")
        old_key_version = user.current_key_version
        user.is_revoked = True
        user.last_revoked_at = datetime.now(timezone.utc)
        user.current_key_version = old_key_version + 1
        record = RevocationRecord(
            id=f"rev-{uuid.uuid4().hex[:12]}",
            user_id=user_id,
            reason=reason,
            revoked_by=revoked_by,
            old_key_version=old_key_version,
            new_key_version=user.current_key_version,
        )
        self.db.add(record)
        self.db.commit()

        blockchain = {"status": "disabled"}
        if self.blockchain_provider.enabled:
            try:
                blockchain = self.blockchain_provider.revoke_user(user_id)
                if blockchain.get("txId"):
                    record.blockchain_anchor = blockchain["txId"]
                    self.db.commit()
            except Exception as exc:
                blockchain = {"status": "error", "detail": str(exc)}

        return {
            "status": "success",
            "user_id": user_id,
            "revoked": True,
            "old_key_version": old_key_version,
            "new_key_version": user.current_key_version,
            "blockchain": blockchain,
        }

    def get_user_record(self, user_id: str) -> dict[str, Any]:
        user = self.db.get(User, user_id)
        if user is None:
            raise ValueError(f"User {user_id} not found")
        return {
            "user_id": user.id,
            "email": user.email,
            "name": user.name,
            "organization": user.organization,
            "attributes": user.attributes,
            "is_revoked": user.is_revoked,
            "key_version": user.current_key_version,
            "created_at": user.created_at,
        }
