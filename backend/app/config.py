from __future__ import annotations

import os
from pathlib import Path


def _load_env_file() -> None:
    base_dir = Path(__file__).resolve().parent.parent
    env_file = base_dir / ".env"
    if not env_file.exists():
        return
    for raw_line in env_file.read_text(encoding="utf-8").splitlines():
        line = raw_line.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        key, value = line.split("=", 1)
        key = key.strip()
        value = value.strip()
        if key and key not in os.environ:
            os.environ[key] = value


_load_env_file()


def _bool_env(name: str, default: bool) -> bool:
    value = os.getenv(name)
    if value is None:
        return default
    return value.strip().lower() in {"1", "true", "yes", "on"}


class Settings:
    BASE_DIR = Path(__file__).resolve().parent.parent
    DATA_DIR = Path(os.getenv("DATA_DIR", str(BASE_DIR / "data")))
    UPLOAD_DIR = Path(os.getenv("UPLOAD_DIR", str(DATA_DIR / "uploads")))
    OBJECT_STORE_DIR = Path(os.getenv("OBJECT_STORE_DIR", str(DATA_DIR / "objects")))
    KEY_CACHE_DIR = Path(os.getenv("KEY_CACHE_DIR", str(DATA_DIR / "keys")))
    DATABASE_URL = os.getenv("DATABASE_URL", f"sqlite:///{(DATA_DIR / 'app.db').as_posix()}")

    APP_NAME = os.getenv("APP_NAME", "Blockchain-Assisted Searchable CP-ABE API")
    APP_VERSION = os.getenv("APP_VERSION", "3.0.0")
    CURRENT_MODE = os.getenv("CURRENT_MODE", "hybrid-abe")
    API_HOST = os.getenv("API_HOST", "127.0.0.1")
    API_PORT = int(os.getenv("API_PORT", "8000"))

    ALLOW_ORIGINS = [origin.strip() for origin in os.getenv(
        "ALLOW_ORIGINS",
        "http://localhost:3000,http://127.0.0.1:3000",
    ).split(",") if origin.strip()]

    CRYPTO_PROVIDER = os.getenv("CRYPTO_PROVIDER", "fallback")
    BLOCKCHAIN_PROVIDER = os.getenv("BLOCKCHAIN_PROVIDER", "local")
    STORAGE_PROVIDER = os.getenv("STORAGE_PROVIDER", "local")

    ENABLE_PLACEHOLDER_FALLBACK = _bool_env("ENABLE_PLACEHOLDER_FALLBACK", True)
    ENABLE_FABRIC = _bool_env("ENABLE_FABRIC", False)
    ENABLE_IPFS = _bool_env("ENABLE_IPFS", False)

    SYSTEM_KEY_VERSION = int(os.getenv("SYSTEM_KEY_VERSION", "1"))
    SEARCH_PAD_TARGET = int(os.getenv("SEARCH_PAD_TARGET", "3"))
    SEARCH_NONCE_TTL_SECONDS = int(os.getenv("SEARCH_NONCE_TTL_SECONDS", "300"))
    REQUEST_TIMEOUT_SECONDS = float(os.getenv("REQUEST_TIMEOUT_SECONDS", "10"))

    SYSTEM_SECRET = os.getenv("SYSTEM_SECRET", "dev-only-change-me")
    JWT_DECODE_ONLY = _bool_env("JWT_DECODE_ONLY", True)

    FABRIC_GATEWAY_URL = os.getenv("FABRIC_GATEWAY_URL", "http://127.0.0.1:9090")
    FABRIC_GATEWAY_TOKEN = os.getenv("FABRIC_GATEWAY_TOKEN", "")
    FABRIC_VERIFY_TLS = _bool_env("FABRIC_VERIFY_TLS", False)

    IPFS_API_URL = os.getenv("IPFS_API_URL", "http://127.0.0.1:5001")
    IPFS_GATEWAY_URL = os.getenv("IPFS_GATEWAY_URL", "http://127.0.0.1:8080")

    @classmethod
    def ensure_directories(cls) -> None:
        cls.DATA_DIR.mkdir(parents=True, exist_ok=True)
        cls.UPLOAD_DIR.mkdir(parents=True, exist_ok=True)
        cls.OBJECT_STORE_DIR.mkdir(parents=True, exist_ok=True)
        cls.KEY_CACHE_DIR.mkdir(parents=True, exist_ok=True)


settings = Settings()
