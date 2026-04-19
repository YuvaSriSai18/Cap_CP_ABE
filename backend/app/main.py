from __future__ import annotations

import json
from datetime import datetime, timezone

from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware
from sqlalchemy.orm import Session

from app.config import settings
from app.database import SessionLocal, init_db
from app.dependencies import get_blockchain_provider, get_crypto_provider, get_storage_provider
from app.models.system_state import SystemState
from app.routers import blockchain_routes, decryption_routes, encryption_routes, search_routes, user_routes

app = FastAPI(
    title=settings.APP_NAME,
    description="Blockchain-assisted searchable CP-ABE backend with pluggable crypto, storage, and blockchain providers",
    version=settings.APP_VERSION,
)

app.add_middleware(
    CORSMiddleware,
    allow_origins=settings.ALLOW_ORIGINS,
    allow_credentials=False,
    allow_methods=["*"],
    allow_headers=["*"],
)

app.include_router(user_routes.router)
app.include_router(encryption_routes.router)
app.include_router(decryption_routes.router)
app.include_router(search_routes.router)
app.include_router(blockchain_routes.router)


def _upsert_system_state() -> None:
    db: Session = SessionLocal()
    try:
        crypto_provider = get_crypto_provider()
        blockchain_provider = get_blockchain_provider()
        storage_provider = get_storage_provider()
        state = db.get(SystemState, 1)
        now = datetime.now(timezone.utc)
        public_params = crypto_provider.setup()
        provider_matrix = {
            "crypto": crypto_provider.provider_name,
            "blockchain": blockchain_provider.provider_name,
            "storage": storage_provider.provider_name,
            "fabric_enabled": blockchain_provider.enabled,
        }
        details = {
            "backend": "fastapi",
            "mode": settings.CURRENT_MODE,
            "crypto_trust_model": crypto_provider.trust_model,
        }
        if state is None:
            state = SystemState(
                id=1,
                service_status="healthy",
                last_initialized_at=now,
                current_mode=settings.CURRENT_MODE,
                details_json=json.dumps(details),
                public_params_json=json.dumps(public_params),
                provider_matrix_json=json.dumps(provider_matrix),
            )
            db.add(state)
        else:
            state.service_status = "healthy"
            state.last_initialized_at = now
            state.current_mode = settings.CURRENT_MODE
            state.details_json = json.dumps(details)
            state.public_params_json = json.dumps(public_params)
            state.provider_matrix_json = json.dumps(provider_matrix)
        db.commit()
    finally:
        db.close()


@app.on_event("startup")
async def startup_event():
    init_db()
    _upsert_system_state()


init_db()
_upsert_system_state()


@app.get("/")
async def root():
    return {
        "message": "Blockchain-Assisted Searchable CP-ABE Backend",
        "status": "operational",
        "version": settings.APP_VERSION,
        "mode": settings.CURRENT_MODE,
    }


@app.get("/health")
async def health():
    return {
        "status": "healthy",
        "timestamp": datetime.now(timezone.utc).isoformat(),
        "mode": settings.CURRENT_MODE,
        "providers": db_state().get("provider_matrix", {}),
    }


def db_state() -> dict:
    db: Session = SessionLocal()
    try:
        state = db.get(SystemState, 1)
        if not state:
            return {}
        return {
            "details": state.details,
            "public_params": state.public_params,
            "provider_matrix": state.provider_matrix,
            "last_initialized_at": state.last_initialized_at.isoformat(),
        }
    finally:
        db.close()


@app.get("/setup/status")
async def setup_status():
    state = db_state()
    return {
        "status": "complete",
        "initialized": True,
        "system_params_loaded": bool(state.get("public_params")),
        "blockchain_connected": bool(state.get("provider_matrix", {}).get("fabric_enabled")),
        "fabric_cas_running": 0,
        "fabric_orderer_ca_port": 7054,
        "current_mode": settings.CURRENT_MODE,
        "last_initialized_at": state.get("last_initialized_at"),
        "public_parameters": state.get("public_params"),
        "providers": state.get("provider_matrix"),
        "note": "Hybrid CP-ABE fallback provider is active unless the Charm provider is configured",
    }
