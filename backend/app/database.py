from __future__ import annotations

from datetime import datetime, timezone
from pathlib import Path

from sqlalchemy import create_engine, inspect
from sqlalchemy.orm import DeclarativeBase, sessionmaker

from app.config import settings


class Base(DeclarativeBase):
    pass


connect_args = {"check_same_thread": False} if settings.DATABASE_URL.startswith("sqlite") else {}
engine = create_engine(settings.DATABASE_URL, connect_args=connect_args)
SessionLocal = sessionmaker(bind=engine, autoflush=False, autocommit=False)


def get_db():
    db = SessionLocal()
    try:
        yield db
    finally:
        db.close()


def _sqlite_db_path() -> Path | None:
    prefix = "sqlite:///"
    if not settings.DATABASE_URL.startswith(prefix):
        return None
    return Path(settings.DATABASE_URL.replace(prefix, "", 1))


def _expected_schema() -> dict[str, set[str]]:
    return {
        "users": {
            "id", "name", "email", "password_hash", "organization", "msp_id",
            "attributes_json", "certificate_pem", "token_subject", "token_issuer",
            "token_metadata_json", "is_revoked", "current_key_version",
            "last_revoked_at", "last_synced_blockchain_at", "created_at", "updated_at",
        },
        "user_attributes": {
            "id", "user_id", "attribute_name", "attribute_normalized",
            "attribute_hash", "key_version", "bound_to_identity", "created_at",
        },
        "files": {
            "id", "user_id", "filename", "stored_path", "output_filename", "content_type",
            "size_bytes", "upload_timestamp", "storage_backend", "storage_ref", "cid",
            "ciphertext_version", "policy_string", "policy_hash", "policy_version",
            "file_hash", "integrity_hash_alg", "encryption_mode", "key_version",
            "encrypted_metadata_json",
        },
        "encryption_jobs": {
            "id", "user_id", "stored_file_id", "original_filename", "content_type",
            "encryption_status", "access_policy", "keywords_json", "file_hash",
            "ciphertext_preview", "ciphertext_version", "provider_name",
            "storage_backend", "storage_ref", "artifact_metadata_json", "created_at",
        },
        "key_metadata": {
            "id", "user_id", "policy_string", "key_type", "key_scope", "key_version",
            "derived_key_metadata_json", "public_key_json", "transform_key_json",
            "blockchain_anchor", "created_at",
        },
        "search_index_entries": {
            "id", "file_id", "owner_id", "keyword_normalized", "keyword_digest",
            "keyword_slot", "policy_snapshot", "key_version", "blockchain_anchor",
            "created_at",
        },
        "search_audits": {
            "id", "user_id", "keyword_digest", "nonce", "timestamp_iso", "trapdoor_hash",
            "result_count", "replay_detected", "revocation_checked", "blockchain_checked",
            "created_at",
        },
        "revocation_records": {
            "id", "user_id", "reason", "revoked_by", "old_key_version", "new_key_version",
            "blockchain_anchor", "created_at",
        },
        "system_state": {
            "id", "service_status", "last_initialized_at", "current_mode",
            "details_json", "public_params_json", "provider_matrix_json",
        },
    }


def _needs_schema_reset() -> bool:
    inspector = inspect(engine)
    table_names = set(inspector.get_table_names())
    if not table_names:
        return False
    expected = _expected_schema()
    for table_name, required_columns in expected.items():
        if table_name not in table_names:
            return True
        actual_columns = {column["name"] for column in inspector.get_columns(table_name)}
        if not required_columns.issubset(actual_columns):
            return True
    return False


def _reset_sqlite_schema() -> None:
    db_path = _sqlite_db_path()
    if db_path is None or not db_path.exists():
        return
    engine.dispose()
    backup_name = db_path.with_name(
        f"{db_path.stem}.pre_upgrade_{datetime.now(timezone.utc).strftime('%Y%m%d%H%M%S')}{db_path.suffix}"
    )
    db_path.replace(backup_name)


def init_db() -> None:
    from app.models import (
        EncryptionJob,
        KeyMetadata,
        RevocationRecord,
        SearchAudit,
        SearchIndexEntry,
        StoredFile,
        SystemState,
        User,
        UserAttribute,
    )

    settings.ensure_directories()
    if _needs_schema_reset():
        _reset_sqlite_schema()
    Base.metadata.create_all(bind=engine)
