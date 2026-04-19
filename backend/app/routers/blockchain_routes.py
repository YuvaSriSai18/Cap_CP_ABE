from __future__ import annotations

from fastapi import APIRouter, Depends, HTTPException, Query, status

from app.dependencies import get_blockchain_service
from app.services.blockchain_service import BlockchainService

router = APIRouter(tags=["records"])


@router.get("/stats")
@router.get("/blockchain/stats")
async def stats(service: BlockchainService = Depends(get_blockchain_service)):
    return service.get_stats()


@router.get("/blockchain/status")
async def blockchain_status(service: BlockchainService = Depends(get_blockchain_service)):
    return service.get_system_status()


@router.get("/ledger/user/{user_id}")
@router.get("/blockchain/user/{user_id}")
async def get_user(user_id: str, service: BlockchainService = Depends(get_blockchain_service)):
    try:
        return service.get_user(user_id)
    except ValueError as exc:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail=str(exc)) from exc


@router.get("/ledger/file/{file_id}")
@router.get("/blockchain/file/{file_id}")
async def get_file(file_id: str, service: BlockchainService = Depends(get_blockchain_service)):
    try:
        return service.get_file_metadata(file_id)
    except ValueError as exc:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail=str(exc)) from exc


@router.post("/blockchain/verify-file/{file_id}")
async def verify_file(
    file_id: str,
    file_hash: str = Query(default=""),
    service: BlockchainService = Depends(get_blockchain_service),
):
    try:
        return service.verify_file_integrity(file_id, file_hash)
    except ValueError as exc:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail=str(exc)) from exc
