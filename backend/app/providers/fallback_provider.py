from __future__ import annotations

import base64
import hashlib
import hmac
import json
import os
import secrets
from dataclasses import dataclass
from datetime import datetime, timezone
from typing import Any

from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import x25519
from cryptography.hazmat.primitives.ciphers.aead import AESGCM
from cryptography.hazmat.primitives.kdf.hkdf import HKDF

from app.config import settings
from app.providers.crypto_provider import CryptoProvider


def _b64(data: bytes) -> str:
    return base64.b64encode(data).decode("utf-8")


def _b64d(value: str) -> bytes:
    return base64.b64decode(value.encode("utf-8"))


def _sha256_hex(value: str) -> str:
    return hashlib.sha256(value.encode("utf-8")).hexdigest()


def _normalize_attribute(value: str) -> str:
    return value.strip().lower()


def _normalize_keyword(value: str) -> str:
    return value.strip().lower()


def _xor_bytes(parts: list[bytes]) -> bytes:
    result = bytearray(parts[0])
    for part in parts[1:]:
        for index, byte in enumerate(part):
            result[index] ^= byte
    return bytes(result)


@dataclass
class LeafNode:
    attribute: str


@dataclass
class GateNode:
    op: str
    children: list[Any]


class PolicySyntaxError(ValueError):
    pass


class FallbackHybridCryptoProvider(CryptoProvider):
    provider_name = "fallback"
    ciphertext_version = "cpabe-hybrid-v1"
    trust_model = (
        "Partial implementation. Policy wrapping, searchable trapdoors, and X25519 final unwrapping are real; "
        "pairing-based CP-ABE math and ideal keyword privacy remain pluggable future work."
    )

    def __init__(self) -> None:
        self._root_secret = hashlib.sha256(settings.SYSTEM_SECRET.encode("utf-8")).digest()
        self._attr_master = self._derive_root(b"attr-master")
        self._search_public_salt = _sha256_hex(f"{settings.SYSTEM_SECRET}:search-public")
        self._system_params = {
            "curve": "X25519+AESGCM",
            "pairing_mode": "pluggable-fallback",
            "g": _sha256_hex(f"{settings.SYSTEM_SECRET}:g"),
            "g1": _sha256_hex(f"{settings.SYSTEM_SECRET}:g1"),
            "g2": _sha256_hex(f"{settings.SYSTEM_SECRET}:g2"),
            "H1": "sha256-to-bytes",
            "H2": "sha256-to-zp-simulated",
            "search_public_salt": self._search_public_salt,
            "authority_shares": [
                _sha256_hex(f"{settings.SYSTEM_SECRET}:authority:{index}") for index in range(1, 4)
            ],
        }

    def _derive_root(self, label: bytes) -> bytes:
        return hmac.new(self._root_secret, label, hashlib.sha256).digest()

    def _derive_attr_key(self, normalized_attribute: str, key_version: int) -> bytes:
        return hmac.new(
            self._attr_master,
            f"{key_version}:{normalized_attribute}".encode("utf-8"),
            hashlib.sha256,
        ).digest()

    def _keyword_digest(self, keyword: str) -> str:
        normalized = _normalize_keyword(keyword)
        return hashlib.sha256(f"{self._search_public_salt}:{normalized}".encode("utf-8")).hexdigest()

    def setup(self) -> dict[str, Any]:
        return {
            "provider": self.provider_name,
            "ciphertext_version": self.ciphertext_version,
            "trust_model": self.trust_model,
            "public_parameters": self._system_params,
        }

    def keygen(self, *, user_id: str, attributes: list[str], key_version: int) -> dict[str, Any]:
        private_key = x25519.X25519PrivateKey.generate()
        public_key = private_key.public_key()

        search_secret = hmac.new(
            self._derive_root(b"search-secret"),
            f"{user_id}:{key_version}".encode("utf-8"),
            hashlib.sha256,
        ).digest()
        transform_secret = hmac.new(
            self._derive_root(b"transform-secret"),
            f"{user_id}:{key_version}".encode("utf-8"),
            hashlib.sha256,
        ).digest()

        normalized_attributes = [_normalize_attribute(attribute) for attribute in attributes]
        bound_attributes = {
            attribute: _sha256_hex(f"{user_id}:{key_version}:{attribute}") for attribute in normalized_attributes
        }

        secret_key = {
            "scheme": self.ciphertext_version,
            "user_id": user_id,
            "key_version": key_version,
            "attributes": normalized_attributes,
            "search_secret": _b64(search_secret),
            "private_key": _b64(
                private_key.private_bytes(
                    encoding=serialization.Encoding.Raw,
                    format=serialization.PrivateFormat.Raw,
                    encryption_algorithm=serialization.NoEncryption(),
                )
            ),
            "identity_binding": _sha256_hex(f"{user_id}:{key_version}:binding"),
            "attribute_bindings": bound_attributes,
        }
        public_key_payload = {
            "scheme": self.ciphertext_version,
            "user_id": user_id,
            "key_version": key_version,
            "public_key": _b64(
                public_key.public_bytes(
                    encoding=serialization.Encoding.Raw,
                    format=serialization.PublicFormat.Raw,
                )
            ),
            "transform_digest": _sha256_hex(f"{user_id}:{key_version}:{_b64(transform_secret)}"),
        }
        transform_key = {
            "scheme": self.ciphertext_version,
            "user_id": user_id,
            "key_version": key_version,
            "transform_hint": _b64(transform_secret),
        }
        return {
            "secret_key": secret_key,
            "public_key": public_key_payload,
            "transform_key": transform_key,
            "metadata": {
                "normalized_attributes": normalized_attributes,
                "bound_attributes": bound_attributes,
                "trust_model": self.trust_model,
            },
        }

    def encrypt(
        self,
        *,
        owner_id: str,
        policy: str,
        keywords: list[str],
        plaintext: bytes,
        key_version: int,
    ) -> dict[str, Any]:
        ast = self._parse_policy(policy)
        normalized_keywords = [_normalize_keyword(keyword) for keyword in keywords if keyword.strip()]

        file_key = AESGCM.generate_key(bit_length=256)
        file_nonce = os.urandom(12)
        file_hash = hashlib.sha256(plaintext).hexdigest()
        file_ciphertext = AESGCM(file_key).encrypt(file_nonce, plaintext, file_hash.encode("utf-8"))

        policy_secret = os.urandom(32)
        wrapped_file_key_nonce = os.urandom(12)
        wrapped_file_key = AESGCM(policy_secret).encrypt(
            wrapped_file_key_nonce,
            file_key,
            policy.encode("utf-8"),
        )

        leaf_shares = self._assign_leaf_shares(ast, policy_secret)
        encrypted_leaves: dict[str, dict[str, str]] = {}
        for attribute, share in leaf_shares.items():
            attr_key = self._derive_attr_key(attribute, key_version)
            nonce = os.urandom(12)
            ciphertext = AESGCM(attr_key).encrypt(nonce, share, policy.encode("utf-8"))
            encrypted_leaves[attribute] = {
                "nonce": _b64(nonce),
                "ciphertext": _b64(ciphertext),
            }

        package = {
            "scheme": self.ciphertext_version,
            "owner_id": owner_id,
            "key_version": key_version,
            "policy": policy,
            "policy_hash": hashlib.sha256(policy.encode("utf-8")).hexdigest(),
            "file_hash": file_hash,
            "integrity_hash_alg": "sha256",
            "file_ciphertext": _b64(file_ciphertext),
            "file_nonce": _b64(file_nonce),
            "wrapped_file_key": _b64(wrapped_file_key),
            "wrapped_file_key_nonce": _b64(wrapped_file_key_nonce),
            "leaf_shares": encrypted_leaves,
            "keywords": normalized_keywords,
            "keyword_digests": [self._keyword_digest(keyword) for keyword in normalized_keywords],
            "created_at": datetime.now(timezone.utc).isoformat(),
            "fallback_notice": self.trust_model,
        }
        return {
            "ciphertext_preview": _b64(json.dumps({
                "scheme": package["scheme"],
                "policy_hash": package["policy_hash"],
                "file_hash": file_hash,
                "keyword_count": len(normalized_keywords),
            }).encode("utf-8")),
            "encrypted_package": package,
            "file_hash": file_hash,
            "keywords": normalized_keywords,
            "keyword_digests": package["keyword_digests"],
        }

    def generate_trapdoor(
        self,
        *,
        secret_key: dict[str, Any],
        keyword: str,
        nonce: str,
        timestamp_iso: str,
    ) -> dict[str, Any]:
        digest = self._keyword_digest(keyword)
        search_secret = _b64d(secret_key["search_secret"])
        proof = hmac.new(
            search_secret,
            f"{digest}:{nonce}:{timestamp_iso}".encode("utf-8"),
            hashlib.sha256,
        ).hexdigest()
        payload = {
            "scheme": self.ciphertext_version,
            "user_id": secret_key["user_id"],
            "key_version": int(secret_key["key_version"]),
            "keyword_digest": digest,
            "nonce": nonce,
            "timestamp": timestamp_iso,
            "proof": proof,
        }
        trapdoor = _b64(json.dumps(payload).encode("utf-8"))
        return {"trapdoor": trapdoor, "trapdoor_payload": payload}

    def partial_decrypt(
        self,
        *,
        encrypted_payload: dict[str, Any],
        user_attributes: list[str],
        public_key: dict[str, Any],
        transform_key: dict[str, Any] | None,
        user_id: str,
    ) -> dict[str, Any]:
        ast = self._parse_policy(encrypted_payload["policy"])
        normalized_user_attributes = {_normalize_attribute(attribute) for attribute in user_attributes}
        policy_secret = self._recover_policy_secret(
            ast=ast,
            encrypted_payload=encrypted_payload,
            attributes=normalized_user_attributes,
            key_version=int(encrypted_payload["key_version"]),
        )
        if policy_secret is None:
            raise ValueError("User attributes do not satisfy access policy")

        file_key = AESGCM(policy_secret).decrypt(
            _b64d(encrypted_payload["wrapped_file_key_nonce"]),
            _b64d(encrypted_payload["wrapped_file_key"]),
            encrypted_payload["policy"].encode("utf-8"),
        )
        recipient_public = x25519.X25519PublicKey.from_public_bytes(_b64d(public_key["public_key"]))
        ephemeral_private = x25519.X25519PrivateKey.generate()
        shared_key = ephemeral_private.exchange(recipient_public)
        wrapping_key = HKDF(
            algorithm=hashes.SHA256(),
            length=32,
            salt=None,
            info=b"cpabe-final-wrap",
        ).derive(shared_key)
        nonce = os.urandom(12)
        encrypted_file_key = AESGCM(wrapping_key).encrypt(nonce, file_key, user_id.encode("utf-8"))

        return {
            "scheme": self.ciphertext_version,
            "user_id": user_id,
            "policy_hash": encrypted_payload["policy_hash"],
            "ephemeral_public_key": _b64(
                ephemeral_private.public_key().public_bytes(
                    encoding=serialization.Encoding.Raw,
                    format=serialization.PublicFormat.Raw,
                )
            ),
            "wrapped_file_key": _b64(encrypted_file_key),
            "wrapped_file_key_nonce": _b64(nonce),
            "transform_digest": transform_key["transform_hint"] if transform_key else None,
        }

    def final_decrypt(
        self,
        *,
        secret_key: dict[str, Any],
        encrypted_payload: dict[str, Any],
        partial_ciphertext: dict[str, Any],
    ) -> bytes:
        private_key = x25519.X25519PrivateKey.from_private_bytes(_b64d(secret_key["private_key"]))
        ephemeral_public = x25519.X25519PublicKey.from_public_bytes(_b64d(partial_ciphertext["ephemeral_public_key"]))
        shared_key = private_key.exchange(ephemeral_public)
        wrapping_key = HKDF(
            algorithm=hashes.SHA256(),
            length=32,
            salt=None,
            info=b"cpabe-final-wrap",
        ).derive(shared_key)
        file_key = AESGCM(wrapping_key).decrypt(
            _b64d(partial_ciphertext["wrapped_file_key_nonce"]),
            _b64d(partial_ciphertext["wrapped_file_key"]),
            secret_key["user_id"].encode("utf-8"),
        )
        plaintext = AESGCM(file_key).decrypt(
            _b64d(encrypted_payload["file_nonce"]),
            _b64d(encrypted_payload["file_ciphertext"]),
            encrypted_payload["file_hash"].encode("utf-8"),
        )
        return plaintext

    def _tokenize(self, policy: str) -> list[str]:
        tokens: list[str] = []
        current = []
        for char in policy:
            if char in "()":
                if current:
                    tokens.append("".join(current).strip())
                    current = []
                tokens.append(char)
            elif char.isspace():
                if current:
                    tokens.append("".join(current).strip())
                    current = []
            else:
                current.append(char)
        if current:
            tokens.append("".join(current).strip())
        return [token for token in tokens if token]

    def _parse_policy(self, policy: str) -> Any:
        tokens = self._tokenize(policy)
        position = 0

        def parse_expression() -> Any:
            nonlocal position
            node = parse_term()
            while position < len(tokens) and tokens[position].upper() == "OR":
                position += 1
                right = parse_term()
                if isinstance(node, GateNode) and node.op == "OR":
                    node.children.append(right)
                else:
                    node = GateNode("OR", [node, right])
            return node

        def parse_term() -> Any:
            nonlocal position
            node = parse_factor()
            while position < len(tokens) and tokens[position].upper() == "AND":
                position += 1
                right = parse_factor()
                if isinstance(node, GateNode) and node.op == "AND":
                    node.children.append(right)
                else:
                    node = GateNode("AND", [node, right])
            return node

        def parse_factor() -> Any:
            nonlocal position
            if position >= len(tokens):
                raise PolicySyntaxError("Unexpected end of policy")
            token = tokens[position]
            if token == "(":
                position += 1
                node = parse_expression()
                if position >= len(tokens) or tokens[position] != ")":
                    raise PolicySyntaxError("Unbalanced parentheses in policy")
                position += 1
                return node
            if token.upper() in {"AND", "OR", ")"}:
                raise PolicySyntaxError(f"Unexpected token {token}")
            position += 1
            return LeafNode(_normalize_attribute(token))

        ast = parse_expression()
        if position != len(tokens):
            raise PolicySyntaxError(f"Unexpected trailing token {tokens[position]}")
        return ast

    def _assign_leaf_shares(self, node: Any, secret: bytes) -> dict[str, bytes]:
        if isinstance(node, LeafNode):
            return {node.attribute: secret}
        if node.op == "OR":
            result: dict[str, bytes] = {}
            for child in node.children:
                result.update(self._assign_leaf_shares(child, secret))
            return result
        if node.op == "AND":
            shares = [secrets.token_bytes(len(secret)) for _ in range(len(node.children) - 1)]
            final_share = _xor_bytes(shares + [secret]) if shares else secret
            child_secrets = shares + [final_share]
            result: dict[str, bytes] = {}
            for child, child_secret in zip(node.children, child_secrets, strict=False):
                result.update(self._assign_leaf_shares(child, child_secret))
            return result
        raise PolicySyntaxError(f"Unsupported gate {node.op}")

    def _decrypt_leaf_share(
        self,
        *,
        attribute: str,
        encrypted_payload: dict[str, Any],
        key_version: int,
    ) -> bytes | None:
        leaf = encrypted_payload["leaf_shares"].get(attribute)
        if not leaf:
            return None
        attr_key = self._derive_attr_key(attribute, key_version)
        return AESGCM(attr_key).decrypt(
            _b64d(leaf["nonce"]),
            _b64d(leaf["ciphertext"]),
            encrypted_payload["policy"].encode("utf-8"),
        )

    def _recover_policy_secret(
        self,
        *,
        ast: Any,
        encrypted_payload: dict[str, Any],
        attributes: set[str],
        key_version: int,
    ) -> bytes | None:
        if isinstance(ast, LeafNode):
            if ast.attribute not in attributes:
                return None
            return self._decrypt_leaf_share(
                attribute=ast.attribute,
                encrypted_payload=encrypted_payload,
                key_version=key_version,
            )
        if ast.op == "OR":
            for child in ast.children:
                share = self._recover_policy_secret(
                    ast=child,
                    encrypted_payload=encrypted_payload,
                    attributes=attributes,
                    key_version=key_version,
                )
                if share is not None:
                    return share
            return None
        if ast.op == "AND":
            parts: list[bytes] = []
            for child in ast.children:
                share = self._recover_policy_secret(
                    ast=child,
                    encrypted_payload=encrypted_payload,
                    attributes=attributes,
                    key_version=key_version,
                )
                if share is None:
                    return None
                parts.append(share)
            return _xor_bytes(parts)
        return None
